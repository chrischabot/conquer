# TestTeams — Part 19: team skirmishes over the alliance system.
#
#   * 2v2 victory: when both members of the enemy team lose their structures,
#     the surviving allied team wins together (winner = its lowest player id).
#   * Allied AI: an AI brain allied with the human neither targets the human's
#     structures nor lets its defenses fire on the human's units.

class_name TestTeams
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_team_victory() and ok
    ok = _test_allied_ai() and ok
    if ok:
        print("[teams]        PASS  (2v2 team victory, allied AI does not attack its teammate)")
    else:
        print("[teams]        FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _test_team_victory() -> bool:
    var sim := SimulationServer.new(0x7EA30001)
    for pid in [1, 2, 3, 4]:
        sim.register_player(pid, 1000, "P%d" % pid)
    sim.set_alliance(1, 2)
    sim.set_alliance(3, 4)

    _spawn(sim, &"building_power_plant", 10, 10, 1)
    _spawn(sim, &"building_power_plant", 20, 10, 2)
    var b3: Entity = _spawn(sim, &"building_power_plant", 10, 40, 3)
    var b4: Entity = _spawn(sim, &"building_power_plant", 20, 40, 4)

    for _i in 35:
        sim.step()
    if sim.winner_player != 0:
        push_error("[teams] no winner should be declared while both teams stand")
        return false

    b3.health = 0
    b3.active = false
    b4.health = 0
    b4.active = false
    for _j in 35:
        sim.step()
    if sim.winner_player != 1:
        push_error("[teams] the surviving allied team should win (winner=1, got %d)" % sim.winner_player)
        return false
    return true


static func _test_allied_ai() -> bool:
    var map: MapData = MapGenerator.generate(MapGenParams.new(606060, MapGenParams.SIZE_SMALL, 2, &"plains"))
    var sim := SimulationServer.new(0x7EA30002)
    sim.map_crc_value = map.map_crc()
    sim.register_player(1, 5000, "Human")
    sim.register_player(2, 5000, "AI Ally")
    sim.set_alliance(1, 2)
    sim.setup_pathfinding(map)
    sim.setup_visibility(map)

    var ally_cx: int = int(map.spawn_points[0]["cx"])
    var ally_cy: int = int(map.spawn_points[0]["cy"])
    # The AI ally's base.
    _spawn(sim, &"building_hq", ally_cx, ally_cy, 2)
    _spawn(sim, &"building_power_plant", ally_cx - 5, ally_cy, 2)
    _spawn(sim, &"building_refinery", ally_cx + 5, ally_cy, 2)
    _spawn(sim, &"building_barracks", ally_cx - 2, ally_cy + 5, 2)
    _spawn(sim, &"building_turret_av", ally_cx + 3, ally_cy - 4, 2)
    _spawn(sim, &"harvester", ally_cx + 7, ally_cy + 2, 2)
    # The human teammate's outpost right inside the ally's base, plus a unit
    # standing next to the ally's defensive turret.
    var human_post: Entity = _spawn(sim, &"building_power_plant", ally_cx + 6, ally_cy - 4, 1)
    var human_unit: Entity = _spawn(sim, &"light_tank", ally_cx + 4, ally_cy - 4, 1)
    var post_health: int = human_post.health
    var unit_health: int = human_unit.health

    for f in map.resource_fields:
        var rf: Entity = _spawn(sim, &"resource_field", int(f["cx"]), int(f["cy"]), 0)
        sim.set_resource_field_credits(rf.id, int(f["credits"]))

    sim.register_ai_player(2, AIDifficulty.NORMAL, &"balanced")

    for _i in 1500:
        sim.step()

    if not human_post.active or human_post.health < post_health:
        push_error("[teams] the allied AI damaged its teammate's structure")
        return false
    if not human_unit.active or human_unit.health < unit_health:
        push_error("[teams] the allied AI's defenses fired on its teammate's unit")
        return false
    var p2: Player = sim.get_player(2)
    if p2.kills != 0:
        push_error("[teams] the allied AI should have no kills in an enemy-free match")
        return false
    return true