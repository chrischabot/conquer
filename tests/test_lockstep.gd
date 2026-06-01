# TestLockstep — deterministic lockstep multiplayer over loopback and ENet
# transports (Part 13 / Phase 3).

class_name TestLockstep
extends RefCounted

const TARGET_TICKS: int = 300


static func run() -> bool:
    var ok: bool = true
    ok = _test_loopback_lockstep() and ok
    ok = _test_desync_detection() and ok
    ok = _test_enet_transport() and ok
    if ok:
        print("[lockstep]     PASS")
    else:
        print("[lockstep]     FAIL")
    return ok


# Identical world on both peers: two players, a few units each.
static func _build_world(sim: SimulationServer) -> void:
    sim.register_player(1, 3000, "Host")
    sim.register_player(2, 3000, "Client")
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(40), Fx.from_int(40), 2)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(12), 1)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(36), Fx.from_int(38), 2)
    sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(12), Fx.from_int(14), 1)
    sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(38), Fx.from_int(36), 2)


static func _make_pair(transport_host: NetTransport, transport_client: NetTransport,
        client_peer_id: int) -> Dictionary:
    var sim_host := SimulationServer.new(0x10C357E9)
    var sim_client := SimulationServer.new(0x10C357E9)
    _build_world(sim_host)
    _build_world(sim_client)
    return {
        "host": LockstepSession.new(sim_host, transport_host, true, [client_peer_id]),
        "client": LockstepSession.new(sim_client, transport_client, false, [NetTransport.HOST_PEER_ID]),
    }


# Pump both peers until each reaches the target tick (bounded iterations).
static func _pump_until(host: LockstepSession, client: LockstepSession, target: int) -> bool:
    var guard: int = 0
    while (host.sim.tick_count < target or client.sim.tick_count < target) and guard < target * 20:
        host.try_step()
        client.try_step()
        guard += 1
    return host.sim.tick_count >= target and client.sim.tick_count >= target


# ---- 1. Two peers stay in lockstep over loopback ------------------------------------

static func _test_loopback_lockstep() -> bool:
    var ok: bool = true
    var hub: Dictionary = LoopbackTransport.create_network([1, 2])
    var pair: Dictionary = _make_pair(hub[1], hub[2], 2)
    var host: LockstepSession = pair["host"]
    var client: LockstepSession = pair["client"]

    # The host moves a player-1 unit immediately; the client orders a player-2
    # unit a little later. Both commands must take effect on both peers.
    host.queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [3], "target_x": Fx.from_int(20), "target_y": Fx.from_int(20),
    })
    if not _pump_until(host, client, 60):
        push_error("[lockstep] peers stalled before tick 60"); ok = false
    client.queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [4], "target_x": Fx.from_int(30), "target_y": Fx.from_int(30),
    })
    if not _pump_until(host, client, TARGET_TICKS):
        push_error("[lockstep] peers stalled before tick %d" % TARGET_TICKS); ok = false

    if host.desynced or client.desynced:
        push_error("[lockstep] no desync should be reported for identical peers"); ok = false
    var crc_host: int = host.sim.state_crc32()
    var crc_client: int = client.sim.state_crc32()
    if host.sim.tick_count != client.sim.tick_count:
        push_error("[lockstep] peers ended on different ticks (%d vs %d)"
            % [host.sim.tick_count, client.sim.tick_count]); ok = false
    if crc_host != crc_client:
        push_error("[lockstep] peer state diverged: 0x%08X vs 0x%08X" % [crc_host, crc_client]); ok = false

    # Both commands took effect on both peers.
    for sim in [host.sim, client.sim]:
        var tank: Entity = sim.find_entity(3)
        var buggy: Entity = sim.find_entity(4)
        if tank == null or (tank.pos_x == Fx.from_int(14) and tank.pos_y == Fx.from_int(12)):
            push_error("[lockstep] the host's command did not move the unit on every peer"); ok = false
        if buggy == null or (buggy.pos_x == Fx.from_int(36) and buggy.pos_y == Fx.from_int(38)):
            push_error("[lockstep] the client's command did not move the unit on every peer"); ok = false
    return ok


# ---- 2. Desync detection --------------------------------------------------------------

static func _test_desync_detection() -> bool:
    var ok: bool = true
    var hub: Dictionary = LoopbackTransport.create_network([1, 2])
    var pair: Dictionary = _make_pair(hub[1], hub[2], 2)
    var host: LockstepSession = pair["host"]
    var client: LockstepSession = pair["client"]

    if not _pump_until(host, client, 30):
        push_error("[lockstep] peers stalled before the corruption point"); ok = false
    # Corrupt the client's state outside the command stream (the cardinal sin).
    var victim: Entity = client.sim.find_entity(4)
    if victim != null:
        victim.pos_x += Fx.from_int(3)
    _pump_until(host, client, 90)

    if not host.desynced:
        push_error("[lockstep] the host should flag the corrupted client as desynced"); ok = false
    if not client.desynced:
        push_error("[lockstep] the desync notice should reach the client"); ok = false
    if host.desync_tick < 30:
        push_error("[lockstep] the desync tick should be at or after the corruption"); ok = false
    return ok


# ---- 3. ENet transport in-process -------------------------------------------------------

static func _test_enet_transport() -> bool:
    var ok: bool = true
    var port: int = 38473
    var server := ENetTransport.new()
    if server.host(port, 2) != OK:
        push_error("[lockstep] could not open an ENet server on port %d" % port)
        return false
    var client := ENetTransport.new()
    if client.join("127.0.0.1", port) != OK:
        push_error("[lockstep] could not start an ENet client")
        server.close()
        return false

    # Pump both ends until the connection is established (bounded wait).
    var waited: int = 0
    while waited < 5000 and (not client.connection_ready() or server.peer_ids().is_empty()):
        server.poll()
        client.poll()
        OS.delay_msec(10)
        waited += 10
    if not client.connection_ready() or server.peer_ids().is_empty():
        push_error("[lockstep] ENet connection was not established within the timeout")
        server.close()
        client.close()
        return false

    var client_peer_id: int = int(server.peer_ids()[0])

    # Round-trip a packet each way.
    server.send(client_peer_id, {"t": "ping", "value": 42})
    client.send(NetTransport.HOST_PEER_ID, {"t": "pong", "value": 43})
    var got_ping: bool = false
    var got_pong: bool = false
    waited = 0
    while waited < 3000 and not (got_ping and got_pong):
        for msg in client.poll():
            if String(msg["packet"].get("t", "")) == "ping" and int(msg["packet"].get("value", 0)) == 42:
                got_ping = true
        for msg2 in server.poll():
            if String(msg2["packet"].get("t", "")) == "pong" and int(msg2["packet"].get("value", 0)) == 43:
                got_pong = true
        OS.delay_msec(10)
        waited += 10
    if not got_ping or not got_pong:
        push_error("[lockstep] ENet packet round-trip failed"); ok = false

    # A short lockstep run over the real ENet transport.
    var pair: Dictionary = _make_pair(server, client, client_peer_id)
    var host_session: LockstepSession = pair["host"]
    var client_session: LockstepSession = pair["client"]
    host_session.queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [3], "target_x": Fx.from_int(20), "target_y": Fx.from_int(20),
    })
    var guard: int = 0
    while (host_session.sim.tick_count < 90 or client_session.sim.tick_count < 90) and guard < 4000:
        host_session.try_step()
        client_session.try_step()
        if (guard % 10) == 0:
            OS.delay_msec(1)
        guard += 1
    if host_session.sim.tick_count < 90 or client_session.sim.tick_count < 90:
        push_error("[lockstep] the ENet lockstep run stalled"); ok = false
    elif host_session.sim.state_crc32() != client_session.sim.state_crc32():
        push_error("[lockstep] ENet lockstep peers diverged"); ok = false
    if host_session.desynced or client_session.desynced:
        push_error("[lockstep] ENet lockstep run reported a false desync"); ok = false

    server.close()
    client.close()
    return ok