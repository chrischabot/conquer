# TestLockstepMulti — Part 21: LAN matches with more than two human players.
#
# Three peers (the host plus two clients), each simulating three player
# factions with a 1+2 team alliance, must execute every player's commands in
# lockstep and end bit-identical.

class_name TestLockstepMulti
extends RefCounted

const TARGET_TICKS: int = 240


static func run() -> bool:
    var ok: bool = true

    var hub: Dictionary = LoopbackTransport.create_network([1, 2, 3])
    var sims: Array = []
    var sessions: Array = []
    for peer_id in [1, 2, 3]:
        var sim := SimulationServer.new(0x3CA1AB1E)
        _build_world(sim)
        sims.append(sim)
        var remotes: Array = [2, 3] if peer_id == 1 else [NetTransport.HOST_PEER_ID]
        sessions.append(LockstepSession.new(sim, hub[peer_id], peer_id == 1, remotes))

    # Every human player issues a move for one of their own units.
    (sessions[0] as LockstepSession).queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [4], "target_x": Fx.from_int(30), "target_y": Fx.from_int(30),
    })
    (sessions[1] as LockstepSession).queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [5], "target_x": Fx.from_int(20), "target_y": Fx.from_int(45),
    })
    (sessions[2] as LockstepSession).queue_local_command({
        "type": Commands.CMD_MOVE, "sort_id": 1,
        "entity_ids": [6], "target_x": Fx.from_int(45), "target_y": Fx.from_int(20),
    })

    var guard: int = 0
    while guard < TARGET_TICKS * 30 and not _all_at(sessions, TARGET_TICKS):
        for s in sessions:
            (s as LockstepSession).try_step()
        guard += 1
    if not _all_at(sessions, TARGET_TICKS):
        push_error("[lockstep3] the three-peer match stalled before tick %d" % TARGET_TICKS)
        ok = false

    var reference: int = (sims[0] as SimulationServer).state_crc32()
    for i in range(1, sims.size()):
        if (sims[i] as SimulationServer).state_crc32() != reference:
            push_error("[lockstep3] peer %d diverged from the host" % (i + 1))
            ok = false
    for s2 in sessions:
        if (s2 as LockstepSession).desynced:
            push_error("[lockstep3] a peer reported a false desync")
            ok = false
            break

    # Every player's command took effect on every peer.
    var spawn_positions: Dictionary = {
        4: [Fx.from_int(14), Fx.from_int(12)],
        5: [Fx.from_int(14), Fx.from_int(48)],
        6: [Fx.from_int(48), Fx.from_int(12)],
    }
    for sim_check in sims:
        for moved_id in [4, 5, 6]:
            var e: Entity = (sim_check as SimulationServer).find_entity(moved_id)
            if e == null:
                push_error("[lockstep3] entity %d missing" % moved_id)
                ok = false
                continue
            var origin: Array = spawn_positions[moved_id]
            if e.pos_x == int(origin[0]) and e.pos_y == int(origin[1]):
                push_error("[lockstep3] entity %d never moved from its spawn on a peer" % moved_id)
                ok = false

    if ok:
        print("[lockstep3]    PASS  (three human peers stay CRC-identical with team alliances)")
    else:
        print("[lockstep3]    FAIL")
    return ok


static func _all_at(sessions: Array, target: int) -> bool:
    for s in sessions:
        if (s as LockstepSession).sim.tick_count < target:
            return false
    return true


# Identical three-player world on every peer (players 1+2 allied vs 3).
static func _build_world(sim: SimulationServer) -> void:
    sim.register_player(1, 4000, "Host")
    sim.register_player(2, 4000, "Ally")
    sim.register_player(3, 4000, "Foe")
    sim.set_alliance(1, 2)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(50), 2)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(50), Fx.from_int(10), 3)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(12), 1)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(48), 2)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(48), Fx.from_int(12), 3)