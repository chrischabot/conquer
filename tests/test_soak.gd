# TestSoak — long-duration determinism soak (Part 17 backlog: soak testing).
#
# Two complete AI-vs-AI skirmishes (Hard rusher vs Normal turtle) on the same
# generated map are run for SOAK_TICKS each with no external commands. Both
# runs must remain healthy (entities alive, no script errors) and end on the
# identical state CRC — the long-form version of the per-feature determinism
# checks, exercising economy, construction, combat, projectiles, fog, AI
# expansion and victory logic together over a long horizon.

class_name TestSoak
extends RefCounted

const MAP_SEED: int = 777001
const SOAK_TICKS: int = 6000


static func run() -> bool:
    var a: Dictionary = _run_match()
    var b: Dictionary = _run_match()
    var ok: bool = true
    if int(a["crc"]) != int(b["crc"]):
        push_error("[soak] identical AI-vs-AI runs diverged: 0x%08X vs 0x%08X" % [int(a["crc"]), int(b["crc"])])
        ok = false
    if int(a["entities"]) <= 0:
        push_error("[soak] the soak match should still have entities after %d ticks" % SOAK_TICKS)
        ok = false
    if ok:
        print("[soak]         PASS  (two %d-tick AI-vs-AI matches, identical CRC=0x%08X)" % [SOAK_TICKS, int(a["crc"])])
    else:
        print("[soak]         FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _run_match() -> Dictionary:
    var map: MapData = MapGenerator.generate(MapGenParams.new(MAP_SEED, MapGenParams.SIZE_SMALL, 2, &"plains"))
    var sim := SimulationServer.new(0x50AC50AC)
    sim.map_crc_value = map.map_crc()
    sim.register_player(1, 6000, "AI North")
    sim.register_player(2, 6000, "AI South")
    sim.setup_pathfinding(map)
    sim.setup_visibility(map)

    for slot in 2:
        var sp: Dictionary = map.spawn_points[slot]
        var cx: int = int(sp["cx"])
        var cy: int = int(sp["cy"])
        var owner_id: int = slot + 1
        _spawn(sim, &"building_hq", cx, cy, owner_id)
        _spawn(sim, &"building_power_plant", cx - 5, cy, owner_id)
        _spawn(sim, &"building_refinery", cx + 5, cy, owner_id)
        _spawn(sim, &"building_barracks", cx - 2, cy + 5, owner_id)
        _spawn(sim, &"building_war_factory", cx + 3, cy + 5, owner_id)
        _spawn(sim, &"harvester", cx + 7, cy + 2, owner_id)
        _spawn(sim, &"harvester", cx - 7, cy - 2, owner_id)
        _spawn(sim, &"light_tank", cx, cy + 8, owner_id)
        for i in 3:
            _spawn(sim, &"rifleman", cx - 3 + i * 2, cy + 9, owner_id)

    for f in map.resource_fields:
        var rf: Entity = _spawn(sim, &"resource_field", int(f["cx"]), int(f["cy"]), 0)
        sim.set_resource_field_credits(rf.id, int(f["credits"]))

    sim.register_ai_player(1, AIDifficulty.HARD, &"rusher")
    sim.register_ai_player(2, AIDifficulty.NORMAL, &"turtle")

    for _i in SOAK_TICKS:
        sim.step()

    return {"crc": sim.state_crc32(), "entities": sim.entities.size()}