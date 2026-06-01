# LockstepSession — deterministic lockstep multiplayer controller (Part 13).
#
# Model (host-relay, the SAGE command-delay scheme from Part 1 §C.6 / Part 2 §8):
#   * Player input never mutates the sim directly. queue_local_command() stamps
#     the command with execution_tick = current_tick + run_ahead_ticks.
#       - On the host, the command goes into the open bundle for that tick.
#       - On a client, the command is sent to the host, which folds it into the
#         next unclosed bundle (late commands are re-targeted, never dropped).
#   * The host closes and broadcasts the command bundle for tick N as soon as
#     its own simulation reaches N - run_ahead_ticks, so bundles arrive ahead
#     of when they are needed.
#   * THE LOCKSTEP GATE: a peer may only step tick N once it holds bundle N.
#     The bundle's commands are queued for exactly tick N and the sim advances.
#     Every peer therefore executes the identical command stream on the
#     identical tick — the precondition the deterministic sim was built for.
#   * Every CRC_INTERVAL ticks each peer reports its state CRC (which doubles
#     as a progress acknowledgement). The host compares all reports for the
#     same tick; any mismatch flags a desync and is broadcast to every peer.
#   * The host throttles itself if the slowest client falls more than
#     MAX_CLIENT_LAG_TICKS behind, so a slow peer stalls the match rather than
#     being left behind (classic lockstep behaviour).
#
# Phase 3 completion features:
#   * Run-ahead adaptation — the host pings clients, measures the worst
#     round-trip time and renegotiates the command delay (broadcast to clients
#     so their local stamping matches). In the host-relay topology the value
#     only affects pacing, never simulation state, so it can change freely.
#   * Per-peer command rate limiting — a single client packet can contribute at
#     most MAX_CMDS_PER_PACKET commands to a bundle.
#   * Stall / lost-peer reporting — waiting_for_network and missing_peers() let
#     the presentation show "waiting for player" / "connection lost" states.
#   * In-game chat — chat packets are relayed by the host and surfaced through
#     incoming_chat; chat never touches the simulation.
#   * Late join / reconnect — a joining peer receives a full StateSnapshot of
#     the host's current simulation state plus only the bundles from that tick
#     onward, restores it and then participates through the normal lockstep
#     gate. Joining late and reconnecting after a drop are the same flow, and
#     no re-simulation of the match history is required (Part 16).
#
# The session owns no game rules: it wraps an already-built SimulationServer
# and an abstract NetTransport, so the identical logic runs over the loopback
# transport in headless tests and over ENet in the demo.

class_name LockstepSession
extends RefCounted

const RUN_AHEAD_TICKS: int = 4        # default command delay (SAGE runAhead)
const MIN_RUN_AHEAD: int = 2
const MAX_RUN_AHEAD: int = 12
const TICK_MS: int = 33               # 30 Hz

const CRC_INTERVAL: int = 30          # state-CRC exchange cadence (1 s at 30 Hz)
const MAX_CLIENT_LAG_TICKS: int = 90  # host stalls if a client is this far behind
const PING_INTERVAL_TICKS: int = 90   # RTT measurement cadence (3 s)
const MAX_CMDS_PER_PACKET: int = 32   # per-peer command rate limit
const CATCHUP_BUNDLES_PER_PACKET: int = 120
const CRC_REPORT_RETENTION_TICKS: int = 600

var sim: SimulationServer = null
var transport: NetTransport = null
var is_host: bool = false
# Remote transport peer ids participating in the session (host: all clients;
# client: just the host).
var remote_peers: Array = []

# Current command delay in ticks (adapted by the host from measured latency).
var run_ahead_ticks: int = RUN_AHEAD_TICKS

# Host: bundles still open for additional commands, keyed by execution tick.
var _open_bundles: Dictionary = {}
# Both sides: closed bundles ready to be applied, keyed by execution tick.
var _bundles: Dictionary = {}
# Host: recently closed bundles (pruned periodically). Late joiners receive a
# state snapshot plus this recent tail, so the full history is not retained.
var _bundle_history: Dictionary = {}
# Host: the next bundle tick that has not been closed/broadcast yet.
var _next_bundle_tick: int = 0
# Host: per-peer CRC reports, keyed by tick -> { peer_id: crc }.
var _crc_reports: Dictionary = {}
# Host: last known sim tick per client (from CRC/progress reports).
var _client_progress: Dictionary = {}
# Host: last measured round-trip time per peer (peer_id -> ms).
var _peer_rtt_ms: Dictionary = {}
var _last_ping_tick: int = -1000

var desynced: bool = false
var desync_tick: int = -1

# True once this client has restored a host state snapshot (late join / reconnect).
var snapshot_restored: bool = false

# True while the last try_step() failed because the next bundle has not arrived.
var waiting_for_network: bool = false

# In-game chat received from other peers: [{ "peer": int, "name": String, "text": String }].
var incoming_chat: Array = []

# Packets the session does not handle itself (e.g. the demo's hello/ready
# handshake). Drained by the application layer.
var unhandled_packets: Array = []


func _init(sim_in: SimulationServer, transport_in: NetTransport, is_host_in: bool,
        remote_peers_in: Array) -> void:
    sim = sim_in
    transport = transport_in
    is_host = is_host_in
    remote_peers = remote_peers_in.duplicate()
    for p in remote_peers:
        _client_progress[int(p)] = 0


# ---- Player input -----------------------------------------------------------------

# Queue a command issued by the local player. It will execute run_ahead_ticks
# from now, on every peer, in the same tick.
func queue_local_command(cmd: Dictionary) -> void:
    var exec_tick: int = sim.tick_count + run_ahead_ticks
    var copy: Dictionary = cmd.duplicate(true)
    copy["execution_tick"] = exec_tick
    if is_host:
        _add_to_open_bundle(exec_tick, copy)
    else:
        transport.send(NetTransport.HOST_PEER_ID, {
            "t": "cmds", "tick": exec_tick, "cmds": [copy],
        })


# Send an in-game chat line (never touches the simulation). The host relays it
# to every other peer.
func send_chat(sender_name: String, text: String) -> void:
    if text.strip_edges().is_empty():
        return
    var packet: Dictionary = {"t": "chat", "name": sender_name, "text": text}
    if is_host:
        transport.broadcast(packet)
    else:
        transport.send(NetTransport.HOST_PEER_ID, packet)


# Ask the host for catch-up state (late join / reconnect). The host replies
# with a StateSnapshot of its current tick plus the bundles from that tick
# onward; once the snapshot is restored, ordinary try_step()/fast_forward()
# calls drain the remaining bundles through the normal lockstep gate.
func request_catchup() -> void:
    if is_host:
        return
    transport.send(NetTransport.HOST_PEER_ID, {"t": "join_request"})


# Step up to max_ticks at once (used by late joiners to catch up quickly).
# Returns the number of ticks actually stepped.
func fast_forward(max_ticks: int) -> int:
    var stepped: int = 0
    while stepped < max_ticks:
        if not try_step():
            break
        stepped += 1
    return stepped


# Remote peers that the transport no longer reports as connected (dropped).
func missing_peers() -> Array:
    var connected: Array = transport.peer_ids()
    var missing: Array = []
    for p in remote_peers:
        if not connected.has(int(p)):
            missing.append(int(p))
    return missing


# Number of closed bundles buffered ahead of the current tick (a large backlog
# means this peer is catching up after a late join).
func pending_bundle_count() -> int:
    return _bundles.size()


# Run-ahead value appropriate for a measured round-trip time.
static func compute_run_ahead(rtt_ms: int) -> int:
    var ticks: int = 2 + (rtt_ms + TICK_MS - 1) / TICK_MS
    return clampi(ticks, MIN_RUN_AHEAD, MAX_RUN_AHEAD)


# ---- The pump ----------------------------------------------------------------------

# Pump the network and, if the lockstep gate allows it, advance the simulation
# by exactly one tick. Returns true if a tick was stepped.
func try_step() -> bool:
    _pump_network()
    if desynced:
        return false

    if is_host:
        # Throttle: never run further ahead of the slowest client than allowed.
        var slowest: int = sim.tick_count
        for p in remote_peers:
            var prog: int = int(_client_progress.get(int(p), 0))
            if prog < slowest:
                slowest = prog
        if sim.tick_count - slowest > MAX_CLIENT_LAG_TICKS:
            waiting_for_network = true
            return false
        # Close and broadcast every bundle that is now due.
        while _next_bundle_tick < sim.tick_count + run_ahead_ticks:
            _close_bundle(_next_bundle_tick)
            _next_bundle_tick += 1
        # Periodic latency probe for run-ahead adaptation.
        if sim.tick_count - _last_ping_tick >= PING_INTERVAL_TICKS:
            _last_ping_tick = sim.tick_count
            var now_ms: int = Time.get_ticks_msec()
            for p2 in remote_peers:
                transport.send(int(p2), {"t": "ping", "ts": now_ms})

    var n: int = sim.tick_count
    if not _bundles.has(n):
        waiting_for_network = true
        return false   # lockstep gate: waiting for the bundle for tick n
    waiting_for_network = false

    for cmd in _bundles[n]:
        var c: Dictionary = cmd.duplicate(true)
        c["execution_tick"] = n
        sim.queue_command(c)
    _bundles.erase(n)
    sim.step()

    # Periodic CRC report (also serves as the progress acknowledgement).
    if sim.tick_count % CRC_INTERVAL == 0:
        var crc: int = sim.state_crc32()
        if is_host:
            _record_crc(NetTransport.HOST_PEER_ID, sim.tick_count, crc)
            _prune_crc_reports()
        else:
            transport.send(NetTransport.HOST_PEER_ID, {
                "t": "crc", "tick": sim.tick_count, "crc": crc,
            })
    return true


# ---- Internals ----------------------------------------------------------------------

func _pump_network() -> void:
    for msg in transport.poll():
        var packet: Dictionary = msg["packet"]
        var from_peer: int = int(msg["from"])
        match String(packet.get("t", "")):
            "cmds":
                if is_host:
                    var tick: int = int(packet.get("tick", 0))
                    if tick < _next_bundle_tick:
                        tick = _next_bundle_tick   # too late: re-target, never drop
                    var cmds = packet.get("cmds", [])
                    if cmds is Array:
                        var accepted: int = 0
                        for c in cmds:
                            if accepted >= MAX_CMDS_PER_PACKET:
                                break   # per-peer rate limit
                            if c is Dictionary:
                                _add_to_open_bundle(tick, Replay.sanitize_command(c))
                                accepted += 1
            "bundle":
                if not is_host:
                    _store_bundle(int(packet.get("tick", 0)), packet.get("cmds", []))
            "bundles":
                if not is_host:
                    var items = packet.get("items", [])
                    if items is Array:
                        for item in items:
                            if item is Dictionary:
                                _store_bundle(int(item.get("tick", 0)), item.get("cmds", []))
            "crc":
                if is_host:
                    var ctick: int = int(packet.get("tick", 0))
                    _client_progress[from_peer] = ctick
                    _record_crc(from_peer, ctick, int(packet.get("crc", 0)))
            "desync":
                desynced = true
                desync_tick = int(packet.get("tick", -1))
            "ping":
                # Reply immediately with the original timestamp.
                transport.send(from_peer, {"t": "pong", "ts": int(packet.get("ts", 0))})
            "pong":
                if is_host:
                    var rtt: int = Time.get_ticks_msec() - int(packet.get("ts", 0))
                    if rtt >= 0:
                        _peer_rtt_ms[from_peer] = rtt
                        _adapt_run_ahead()
            "runahead":
                if not is_host:
                    run_ahead_ticks = clampi(int(packet.get("value", RUN_AHEAD_TICKS)),
                        MIN_RUN_AHEAD, MAX_RUN_AHEAD)
            "chat":
                incoming_chat.append({
                    "peer": from_peer,
                    "name": String(packet.get("name", "Player")),
                    "text": String(packet.get("text", "")),
                })
                if is_host:
                    # Relay to every other peer.
                    for p in transport.peer_ids():
                        if int(p) != from_peer:
                            transport.send(int(p), packet)
            "snapshot":
                if not is_host:
                    StateSnapshot.restore_into(sim, packet.get("state", {}))
                    snapshot_restored = true
                    # Bundles for ticks before the snapshot are no longer needed.
                    var stale_bundles: Array = []
                    for bt in _bundles.keys():
                        if int(bt) < sim.tick_count:
                            stale_bundles.append(bt)
                    for bt2 in stale_bundles:
                        _bundles.erase(bt2)
            "join_request":
                if is_host:
                    _handle_join_request(from_peer)
            _:
                unhandled_packets.append({"from": from_peer, "packet": packet})


func _store_bundle(tick: int, raw) -> void:
    var list: Array = []
    if raw is Array:
        for c in raw:
            if c is Dictionary:
                list.append(Replay.sanitize_command(c))
    _bundles[tick] = list


func _add_to_open_bundle(tick: int, cmd: Dictionary) -> void:
    if tick < _next_bundle_tick:
        tick = _next_bundle_tick
    if not _open_bundles.has(tick):
        _open_bundles[tick] = []
    cmd["execution_tick"] = tick
    _open_bundles[tick].append(cmd)


func _close_bundle(tick: int) -> void:
    var cmds: Array = _open_bundles.get(tick, [])
    _open_bundles.erase(tick)
    _bundles[tick] = cmds
    _bundle_history[tick] = cmds
    transport.broadcast({"t": "bundle", "tick": tick, "cmds": cmds})
    # Snapshot-based catch-up only needs recent bundles; drop ancient history
    # so very long matches do not grow memory without bound.
    if (tick % 300) == 0:
        var cutoff: int = sim.tick_count - MAX_CLIENT_LAG_TICKS * 4
        var stale: Array = []
        for t in _bundle_history.keys():
            if int(t) < cutoff:
                stale.append(t)
        for t2 in stale:
            _bundle_history.erase(t2)


# Late join / reconnect: register the peer, send it a snapshot of the current
# simulation state, then only the bundles from that tick onward — the joiner
# restores the snapshot and falls into the normal lockstep gate without
# re-simulating the match history (Part 16).
func _handle_join_request(from_peer: int) -> void:
    if not remote_peers.has(from_peer):
        remote_peers.append(from_peer)
    _client_progress[from_peer] = sim.tick_count
    transport.send(from_peer, {"t": "snapshot", "state": StateSnapshot.capture(sim)})
    var ticks: Array = _bundle_history.keys()
    ticks.sort()
    var batch: Array = []
    for t in ticks:
        if int(t) < sim.tick_count:
            continue
        batch.append({"tick": int(t), "cmds": _bundle_history[t]})
        if batch.size() >= CATCHUP_BUNDLES_PER_PACKET:
            transport.send(from_peer, {"t": "bundles", "items": batch})
            batch = []
    if not batch.is_empty():
        transport.send(from_peer, {"t": "bundles", "items": batch})
    # Tell the joiner the current command delay as well.
    transport.send(from_peer, {"t": "runahead", "value": run_ahead_ticks})


# Recompute the command delay from the worst measured RTT; raise immediately,
# lower only when clearly safe (hysteresis), and tell the clients.
func _adapt_run_ahead() -> void:
    var worst: int = 0
    for p in _peer_rtt_ms.keys():
        if int(_peer_rtt_ms[p]) > worst:
            worst = int(_peer_rtt_ms[p])
    var desired: int = compute_run_ahead(worst)
    if desired > run_ahead_ticks or desired < run_ahead_ticks - 1:
        run_ahead_ticks = desired
        transport.broadcast({"t": "runahead", "value": run_ahead_ticks})


func _record_crc(peer_id: int, tick: int, crc: int) -> void:
    if not _crc_reports.has(tick):
        _crc_reports[tick] = {}
    _crc_reports[tick][peer_id] = crc
    var expected: int = remote_peers.size() + 1
    var report: Dictionary = _crc_reports[tick]
    if report.size() < expected:
        return
    # All reports in: compare against the host's value.
    var reference: int = int(report.get(NetTransport.HOST_PEER_ID, 0))
    var mismatch: bool = false
    for k in report.keys():
        if int(report[k]) != reference:
            mismatch = true
            break
    _crc_reports.erase(tick)
    if mismatch:
        desynced = true
        desync_tick = tick
        transport.broadcast({"t": "desync", "tick": tick})


# Drop stale CRC report entries (e.g. ticks a late joiner reported long after
# the original peers' reports were already resolved).
func _prune_crc_reports() -> void:
    var cutoff: int = sim.tick_count - CRC_REPORT_RETENTION_TICKS
    var stale: Array = []
    for t in _crc_reports.keys():
        if int(t) < cutoff:
            stale.append(t)
    for t2 in stale:
        _crc_reports.erase(t2)