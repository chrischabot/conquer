# TestStateSnapshot — Phase 6 (Part 16): full sim-state serialization.
#
# 1. A live skirmish (generated map, fog of war, pathfinding, a Hard rusher AI
#    opponent, combat, production and projectiles all in flight) is captured
#    mid-battle. Restoring the snapshot onto a freshly map-initialised sim must
#    reproduce the exact state CRC, and both sims must then evolve identically
#    for hundreds of further ticks — proving the per-module, AI, vision and
#    pathfinder state in the snapshot is complete.
# 2. The same snapshot pushed through a JSON round trip (what the ENet wire
#    does to it) must restore identically as well.

class_name TestStateSnapshot
extends RefCounted

const MAP_SEED: int = 90061
const SETUP_TICKS: int = 900
const CONTINUE_TICKS: int = 600


static func run() -> bool:
    var ok: bool = true

    var map: MapData = MapGenerator.generate(MapGenParams.new(MAP_SEED, MapGenParams.SIZE_SMALL, 2, &"plains"))

    # The original match, advanced into mid-battle.
    var sim: SimulationServer = _build_match(map)
    for _i in SETUP_TICKS:
        sim.step()

    var data: Dictionary = StateSnapshot.capture(sim)
    var captured_crc: int = int(data["crc"])
    if captured_crc != sim.state_crc32():
        push_error("[snapshot] capture must not mutate the sim")
        ok = false

    # Restore onto a fresh, map-initialised sim and verify bit-identity.
    var map_b: MapData = MapGenerator.generate(MapGenParams.new(MAP_SEED, MapGenParams.SIZE_SMALL, 2, &"plains"))
    var restored: SimulationServer = _empty_sim(map_b)
    if not StateSnapshot.restore_into(restored, data):
        push_error("[snapshot] restore_into reported a CRC mismatch")
        ok = false
    if restored.state_crc32() != captured_crc:
        push_error("[snapshot] restored CRC 0x%08X != captured 0x%08X"
            % [restored.state_crc32(), captured_crc])
        ok = false

    # With no further input, the original and the restored sims must stay
    # bit-identical (the AI keeps playing on both).
    var diverged_at: int = -1
    for i in CONTINUE_TICKS:
        sim.step()
        restored.step()
        if (i % 100) == 99 and sim.state_crc32() != restored.state_crc32():
            diverged_at = sim.tick_count
            break
    if diverged_at >= 0:
        push_error("[snapshot] original and restored sims diverged by tick %d" % diverged_at)
        ok = false
    elif sim.state_crc32() != restored.state_crc32():
        push_error("[snapshot] original and restored sims ended on different CRCs")
        ok = false

    # The ENet wire JSON round trip must not change the restored result.
    var wire = JSON.parse_string(JSON.stringify(data))
    if not (wire is Dictionary):
        push_error("[snapshot] snapshot did not survive JSON serialization")
        ok = false
    else:
        var map_c: MapData = MapGenerator.generate(MapGenParams.new(MAP_SEED, MapGenParams.SIZE_SMALL, 2, &"plains"))
        var from_wire: SimulationServer = _empty_sim(map_c)
        if not StateSnapshot.restore_into(from_wire, wire):
            push_error("[snapshot] restore_into reported a failure for the JSON round-tripped snapshot")
            ok = false
        if from_wire.state_crc32() != captured_crc:
            push_error("[snapshot] JSON round-tripped snapshot restored to a different CRC")
            ok = false

    if ok:
        print("[snapshot]     PASS  (mid-battle capture restored bit-identically and stayed identical for %d more ticks)" % CONTINUE_TICKS)
    else:
        print("[snapshot]     FAIL")
    return ok


# ---- Scenario construction ----------------------------------------------------

static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _build_match(map: MapData) -> SimulationServer:
    var sim := SimulationServer.new(0xBEEFCAFE)
    sim.map_crc_value = map.map_crc()
    sim.register_player(1, 6000, "Defender")
    sim.register_player(2, 6000, "AI")
    sim.setup_pathfinding(map)
    sim.setup_visibility(map)

    var ax: int = int(map.spawn_points[0]["cx"])
    var ay: int = int(map.spawn_points[0]["cy"])
    var bx: int = int(map.spawn_points[1]["cx"])
    var by: int = int(map.spawn_points[1]["cy"])

    # Player 1: a base and a strike force.
    _spawn(sim, &"building_hq", ax, ay, 1)
    _spawn(sim, &"building_power_plant", ax - 5, ay, 1)
    _spawn(sim, &"building_refinery", ax + 5, ay, 1)
    _spawn(sim, &"building_barracks", ax - 2, ay + 5, 1)
    _spawn(sim, &"building_war_factory", ax + 3, ay + 5, 1)
    _spawn(sim, &"building_turret_av", ax, ay + 7, 1)
    _spawn(sim, &"harvester", ax + 7, ay + 2, 1)
    _spawn(sim, &"light_tank", ax - 3, ay + 8, 1)
    _spawn(sim, &"light_tank", ax, ay + 8, 1)
    _spawn(sim, &"artillery", ax + 3, ay + 8, 1)
    for i in 4:
        _spawn(sim, &"rifleman", ax - 4 + i * 2, ay + 9, 1)

    # Player 2: the AI's starting base.
    _spawn(sim, &"building_hq", bx, by, 2)
    _spawn(sim, &"building_power_plant", bx - 5, by, 2)
    _spawn(sim, &"building_refinery", bx + 5, by, 2)
    _spawn(sim, &"building_barracks", bx - 2, by + 5, 2)
    _spawn(sim, &"building_war_factory", bx + 3, by + 5, 2)
    _spawn(sim, &"harvester", bx + 7, by + 2, 2)
    _spawn(sim, &"harvester", bx - 7, by - 2, 2)
    _spawn(sim, &"light_tank", bx, by + 8, 2)

    # Resource fields from the generated map (per-field richness preserved).
    for f in map.resource_fields:
        var rf: Entity = _spawn(sim, &"resource_field", int(f["cx"]), int(f["cy"]), 0)
        sim.set_resource_field_credits(rf.id, int(f["credits"]))

    sim.register_ai_player(2, AIDifficulty.HARD, &"rusher")

    # Player 1 pushes an attack-move toward the AI base so combat, projectiles,
    # veterancy, paths and fog changes are all live when the snapshot is taken.
    var attackers: Array = []
    for e in sim.entities:
        if e.owner_player == 1 and e.template != null and e.template.locomotor_speed_fx > 0 \
                and e.template.id != &"harvester":
            attackers.append(e.id)
    attackers.sort()
    sim.queue_command({
        "type": Commands.CMD_ATTACK_MOVE,
        "execution_tick": 5,
        "sort_id": 1,
        "entity_ids": attackers,
        "target_x": MapData.cell_to_fx(bx),
        "target_y": MapData.cell_to_fx(by),
        "spread": true,
    })
    return sim


# A sim initialised exactly like a fresh match (same generated map, no
# entities) — the shape a late-joining network peer starts from.
static func _empty_sim(map: MapData) -> SimulationServer:
    var sim := SimulationServer.new(0x12345)
    sim.setup_pathfinding(map)
    sim.setup_visibility(map)
    return sim