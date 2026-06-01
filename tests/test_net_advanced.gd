# TestNetAdvanced — Phase 3 completion features of the lockstep layer:
# run-ahead adaptation, command rate limiting, chat relay, and late-join /
# reconnect catch-up (Part 13 §2.4).

class_name TestNetAdvanced
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_run_ahead_adaptation() and ok
    ok = _test_command_rate_limit() and ok
    ok = _test_chat_relay() and ok
    ok = _test_late_join_catchup() and ok
    if ok:
        print("[net_adv]      PASS")
    else:
        print("[net_adv]      FAIL")
    return ok


# Identical world on every peer.
static func _build_world(sim: SimulationServer) -> void:
    sim.register_player(1, 3000, "Host")
    sim.register_player(2, 3000, "Client")
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(40), Fx.from_int(40), 2)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(12), 1)
    sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(36), Fx.from_int(38), 2)


static func _new_session(transport: NetTransport, host: bool, remotes: Array) -> LockstepSession:
    var sim := SimulationServer.new(0x0DDBA11)
    _build_world(sim)
    return LockstepSession.new(sim, transport, host, remotes)


static func _pump_until(a: LockstepSession, b: LockstepSession, target: int) -> bool:
    var guard: int = 0
    while (a.sim.tick_count < target or b.sim.tick_count < target) and guard < target * 20:
        a.try_step()
        b.try_step()
        guard += 1
    return a.sim.tick_count >= target and b.sim.tick_count >= target


# ---- 1. Run-ahead adaptation ---------------------------------------------------------

static func _test_run_ahead_adaptation() -> bool:
    var ok: bool = true

    # The RTT -> delay mapping: low latency keeps the floor, high latency grows
    # the delay, and the value is clamped to the configured maximum.
    if LockstepSession.compute_run_ahead(0) != LockstepSession.MIN_RUN_AHEAD:
        push_error("[net_adv] zero RTT should produce the minimum run-ahead"); ok = false
    if LockstepSession.compute_run_ahead(200) <= LockstepSession.compute_run_ahead(30):
        push_error("[net_adv] higher RTT should produce a larger run-ahead"); ok = false
    if LockstepSession.compute_run_ahead(100000) != LockstepSession.MAX_RUN_AHEAD:
        push_error("[net_adv] extreme RTT should clamp to the maximum run-ahead"); ok = false

    # A slow pong makes the host raise its delay and broadcast it to the client.
    var hub: Dictionary = LoopbackTransport.create_network([1, 2])
    var host: LockstepSession = _new_session(hub[1], true, [2])
    var client: LockstepSession = _new_session(hub[2], false, [NetTransport.HOST_PEER_ID])
    if not _pump_until(host, client, 30):
        push_error("[net_adv] peers stalled before the adaptation check"); ok = false
    var before: int = host.run_ahead_ticks
    # Fabricate a pong that looks like a 300 ms round trip.
    hub[1]._inbox.append({"from": 2, "packet": {"t": "pong", "ts": Time.get_ticks_msec() - 300}})
    _pump_until(host, client, host.sim.tick_count + 10)
    if host.run_ahead_ticks <= before:
        push_error("[net_adv] a 300 ms RTT should raise the host's run-ahead"); ok = false
    if client.run_ahead_ticks != host.run_ahead_ticks:
        push_error("[net_adv] the client should adopt the host's adapted run-ahead"); ok = false
    if not _pump_until(host, client, host.sim.tick_count + 60):
        push_error("[net_adv] peers stalled after the run-ahead change"); ok = false
    if host.sim.state_crc32() != client.sim.state_crc32():
        push_error("[net_adv] peers diverged after the run-ahead change"); ok = false
    return ok


# ---- 2. Per-peer command rate limit ---------------------------------------------------

static func _test_command_rate_limit() -> bool:
    var ok: bool = true
    var hub: Dictionary = LoopbackTransport.create_network([1, 2])
    var host: LockstepSession = _new_session(hub[1], true, [2])
    var client: LockstepSession = _new_session(hub[2], false, [NetTransport.HOST_PEER_ID])
    _pump_until(host, client, 10)

    # A single client packet floods 100 commands; only MAX_CMDS_PER_PACKET may land.
    var flood: Array = []
    for i in 100:
        flood.append({"type": Commands.CMD_STOP, "sort_id": i, "entity_ids": [4]})
    var target_tick: int = host.sim.tick_count + 30
    hub[1]._inbox.append({"from": 2, "packet": {"t": "cmds", "tick": target_tick, "cmds": flood}})
    host.try_step()
    var accepted: int = 0
    for t in host._open_bundles.keys():
        accepted += (host._open_bundles[t] as Array).size()
    for t2 in host._bundles.keys():
        if int(t2) >= host.sim.tick_count:
            accepted += (host._bundles[t2] as Array).size()
    if accepted > LockstepSession.MAX_CMDS_PER_PACKET:
        push_error("[net_adv] a flooding client should be capped at %d commands per packet (got %d)"
            % [LockstepSession.MAX_CMDS_PER_PACKET, accepted])
        ok = false
    return ok


# ---- 3. Chat relay ----------------------------------------------------------------------

static func _test_chat_relay() -> bool:
    var ok: bool = true
    var hub: Dictionary = LoopbackTransport.create_network([1, 2, 3])
    var host: LockstepSession = _new_session(hub[1], true, [2, 3])
    var client_a: LockstepSession = _new_session(hub[2], false, [NetTransport.HOST_PEER_ID])
    var client_b: LockstepSession = _new_session(hub[3], false, [NetTransport.HOST_PEER_ID])

    client_a.send_chat("Player 2", "attack at dawn")
    # Pump everyone a few times so the host receives and relays the line.
    for _i in 5:
        host.try_step()
        client_a.try_step()
        client_b.try_step()

    var host_got: bool = false
    for line in host.incoming_chat:
        if String(line["text"]) == "attack at dawn":
            host_got = true
    var b_got: bool = false
    for line2 in client_b.incoming_chat:
        if String(line2["text"]) == "attack at dawn":
            b_got = true
    if not host_got:
        push_error("[net_adv] the host should receive the client's chat line"); ok = false
    if not b_got:
        push_error("[net_adv] the host should relay chat to the other client"); ok = false
    if not client_a.incoming_chat.is_empty():
        push_error("[net_adv] the sender should not receive its own chat line back"); ok = false
    return ok


# ---- 4. Late join / reconnect catch-up ---------------------------------------------------

static func _test_late_join_catchup() -> bool:
    var ok: bool = true
    # Only the host and the first client exist at match start; the third peer's
    # transport is attached to the hub when it joins, so it cannot have seen any
    # earlier bundle broadcasts and must rely on the host's retained history.
    var hub: Dictionary = LoopbackTransport.create_network([1, 2])
    var host: LockstepSession = _new_session(hub[1], true, [2])
    var client: LockstepSession = _new_session(hub[2], false, [NetTransport.HOST_PEER_ID])

    # Play for a while with real commands so the bundle history matters.
    host.queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [3], "target_x": Fx.from_int(20), "target_y": Fx.from_int(20),
    })
    if not _pump_until(host, client, 60):
        push_error("[net_adv] peers stalled before the late join"); ok = false
    client.queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [4], "target_x": Fx.from_int(30), "target_y": Fx.from_int(30),
    })
    if not _pump_until(host, client, 150):
        push_error("[net_adv] peers stalled before the late join"); ok = false

    # A third peer joins mid-game (same flow a reconnecting player would use):
    # its transport appears in the hub now, it builds the identical starting
    # world, requests catch-up and fast-forwards. The host answers with a state
    # snapshot of its current tick plus the remaining bundles (Part 16), so no
    # re-simulation of the match history is needed.
    var late_transport := LoopbackTransport.new()
    late_transport._id = 3
    late_transport._hub = hub
    hub[3] = late_transport
    var joiner: LockstepSession = _new_session(late_transport, false, [NetTransport.HOST_PEER_ID])
    joiner.request_catchup()
    # Let the host process the request and emit the snapshot + recent bundles.
    host.try_step()
    joiner.fast_forward(2000)

    if not joiner.snapshot_restored:
        push_error("[net_adv] the late joiner should have restored a host state snapshot")
        ok = false
    if joiner.sim.tick_count < 150:
        push_error("[net_adv] the late joiner should catch up past the join tick (reached %d)"
            % joiner.sim.tick_count)
        ok = false

    # From here on all three peers advance together and stay identical. Each
    # peer is stepped only until it reaches the shared target tick so the
    # final comparison happens on exactly the same tick for everyone.
    var target: int = host.sim.tick_count + 90
    var guard: int = 0
    while (host.sim.tick_count < target or client.sim.tick_count < target
            or joiner.sim.tick_count < target) and guard < 6000:
        if host.sim.tick_count < target:
            host.try_step()
        if client.sim.tick_count < target:
            client.try_step()
        if joiner.sim.tick_count < target:
            joiner.try_step()
        guard += 1
    if host.sim.tick_count < target or client.sim.tick_count < target or joiner.sim.tick_count < target:
        push_error("[net_adv] the three-peer session stalled after the late join"); ok = false
    elif host.sim.tick_count != joiner.sim.tick_count or host.sim.tick_count != client.sim.tick_count:
        push_error("[net_adv] peers ended on different ticks after the late join"); ok = false
    else:
        var crc_host: int = host.sim.state_crc32()
        if crc_host != client.sim.state_crc32() or crc_host != joiner.sim.state_crc32():
            push_error("[net_adv] a late joiner must end bit-identical with the original peers"); ok = false
    if host.desynced or client.desynced or joiner.desynced:
        push_error("[net_adv] no desync should be reported during a clean late join"); ok = false
    return ok