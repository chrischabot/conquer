# TestMultiAI — Part 18 / 1.1: free-for-all skirmishes against multiple AI
# opponents. A three-faction match (one passive human stand-in plus two AI
# brains) on a generated map must be bit-for-bit deterministic across runs,
# and both AI factions must develop (construct structures and field armies).

class_name TestMultiAI
extends RefCounted

const MAP_SEED: int = 880011
const TICKS: int = 3000


static func run() -> bool:
    var a: Dictionary = _run_match()
    var b: Dictionary = _run_match()
    var ok: bool = true
    if int(a["crc"]) != int(b["crc"]):
        push_error("[multi_ai] identical 3-player runs diverged: 0x%08X vs 0x%08X"
            % [int(a["crc"]), int(b["crc"])])
        ok = false
    for pid in [2, 3]:
        if int(a["built_%d" % pid]) < 1:
            push_error("[multi_ai] AI player %d should construct at least one structure" % pid)
            ok = false
        if int(a["army_%d" % pid]) < 1:
            push_error("[multi_ai] AI player %d should field at least one combat unit" % pid)
            ok = false
    if ok:
        print("[multi_ai]     PASS  (3-faction FFA deterministic, both AIs developed)")
    else:
        print("[multi_ai]     FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _base(sim: SimulationServer, map: MapData, slot: int, owner_id: int) -> void:
    var cx: int = int(map.spawn_points[slot]["cx"])
    var cy: int = int(map.spawn_points[slot]["cy"])
    _spawn(sim, &"building_hq", cx, cy, owner_id)
    _spawn(sim, &"building_power_plant", cx - 5, cy, owner_id)
    _spawn(sim, &"building_refinery", cx + 5, cy, owner_id)
    _spawn(sim, &"building_barracks", cx - 2, cy + 5, owner_id)
    _spawn(sim, &"building_war_factory", cx + 3, cy + 5, owner_id)
    _spawn(sim, &"harvester", cx + 7, cy + 2, owner_id)
    _spawn(sim, &"light_tank", cx, cy + 8, owner_id)
    for i in 3:
        _spawn(sim, &"rifleman", cx - 3 + i * 2, cy + 9, owner_id)


static func _run_match() -> Dictionary:
    var map: MapData = MapGenerator.generate(MapGenParams.new(MAP_SEED, MapGenParams.SIZE_SMALL, 4, &"plains"))
    var sim := SimulationServer.new(0xFFA0FFA)
    sim.map_crc_value = map.map_crc()
    sim.register_player(1, 5000, "Defender")
    sim.register_player(2, 5000, "AI Red")
    sim.register_player(3, 5000, "AI Gold")
    sim.setup_pathfinding(map)
    sim.setup_visibility(map)

    _base(sim, map, 0, 1)
    _base(sim, map, 1, 2)
    _base(sim, map, 2, 3)

    for f in map.resource_fields:
        var rf: Entity = _spawn(sim, &"resource_field", int(f["cx"]), int(f["cy"]), 0)
        sim.set_resource_field_credits(rf.id, int(f["credits"]))

    var built_before: Dictionary = {2: _structures(sim, 2), 3: _structures(sim, 3)}

    sim.register_ai_player(2, AIDifficulty.NORMAL, &"balanced")
    sim.register_ai_player(3, AIDifficulty.NORMAL, &"rusher")

    for _i in TICKS:
        sim.step()

    return {
        "crc": sim.state_crc32(),
        "built_2": _structures(sim, 2) - int(built_before[2]),
        "built_3": _structures(sim, 3) - int(built_before[3]),
        "army_2": _combat_units(sim, 2),
        "army_3": _combat_units(sim, 3),
    }


static func _structures(sim: SimulationServer, owner_id: int) -> int:
    var n: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == owner_id and e.template != null \
                and String(e.template.id).begins_with("building_"):
            n += 1
    return n


static func _combat_units(sim: SimulationServer, owner_id: int) -> int:
    var n: int = 0
    for e in sim.entities:
        if not e.active or e.owner_player != owner_id or e.template == null:
            continue
        if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
            continue
        if e.template.id == &"harvester":
            continue
        if e.template.primary_weapon != null and e.template.primary_weapon.primary_damage > 0:
            n += 1
    return n