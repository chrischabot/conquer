# TestMcvAndMovement — MCV deployment, replan-on-block and idle-unit
# separation (Parts 8 and 11 follow-ups).

class_name TestMcvAndMovement
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_mcv_deploy() and ok
    ok = _test_replan_on_block() and ok
    ok = _test_idle_separation() and ok
    if ok:
        print("[mcv_move]     PASS")
    else:
        print("[mcv_move]     FAIL")
    return ok


static func _flat_map(size: int) -> MapData:
    var m := MapData.new()
    m.setup(size, size)
    m.biome_id = &"plains"
    m.players = 2
    return m


# ---- 1. MCV deployment ---------------------------------------------------------

static func _test_mcv_deploy() -> bool:
    var ok: bool = true
    var m := _flat_map(32)
    # A water strip makes the right edge illegal for deployment.
    for y in 32:
        for x in range(28, 32):
            m.set_terrain(x, y, MapData.CELL_WATER)

    var sim := SimulationServer.new(0x3C4D)
    sim.register_player(1, 0, "Founder")
    sim.setup_pathfinding(m)

    # Illegal deploy: MCV parked on the water edge.
    var mcv_bad: Entity = sim.spawn(Templates.get_template(&"mcv"), Fx.from_int(28), Fx.from_int(10), 1)
    sim.queue_command({"type": Commands.CMD_DEPLOY_MCV, "execution_tick": 1, "sort_id": 1,
        "entity_id": mcv_bad.id})
    for _i in 3:
        sim.step()
    if not mcv_bad.active:
        push_error("[mcv_move] deploy on illegal ground must be rejected"); ok = false

    # Legal deploy on open ground far from any base.
    var mcv: Entity = sim.spawn(Templates.get_template(&"mcv"), Fx.from_int(15), Fx.from_int(15), 1)
    sim.queue_command({"type": Commands.CMD_DEPLOY_MCV, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "entity_id": mcv.id})
    for _i in 3:
        sim.step()
    if mcv.active:
        push_error("[mcv_move] the MCV should be consumed by deployment"); ok = false
    var hq: Entity = null
    for e in sim.entities:
        if e.active and e.owner_player == 1 and e.template != null and e.template.id == &"building_hq":
            hq = e
    if hq == null:
        push_error("[mcv_move] deployment should create a Headquarters"); ok = false
    else:
        var has_construction: bool = false
        for mod in hq.all_modules:
            if mod is ConstructionUpdate:
                has_construction = true
        if not has_construction:
            push_error("[mcv_move] the deployed HQ should be a working Construction Yard"); ok = false
        if sim.path_grid.is_passable_cell(hq.pos_x >> 16, hq.pos_y >> 16):
            push_error("[mcv_move] the deployed HQ footprint should block movement"); ok = false
    return ok


# ---- 2. Replan when a new building blocks the path -------------------------------

static func _test_replan_on_block() -> bool:
    var ok: bool = true
    var m := _flat_map(40)
    var sim := SimulationServer.new(0xB10C)
    sim.register_player(1, 0, "Mover")

    var buggy: Entity = sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(5), Fx.from_int(20), 1)
    sim.queue_command({"type": Commands.CMD_MOVE, "execution_tick": 1, "sort_id": 1,
        "entity_ids": [buggy.id], "target_x": Fx.from_int(35), "target_y": Fx.from_int(20)})

    # Hold off the spawn-time pathfinding setup until after the first order so
    # the unit has a straight east-bound path, then drop a wall of structures
    # across it mid-journey.
    sim.setup_pathfinding(m)
    for _i in 60:
        sim.step()
    var wall_tmpl: UnitTemplate = Templates.get_template(&"building_silo")
    for wy in range(16, 25):
        sim.spawn(wall_tmpl, Fx.from_int(20), Fx.from_int(wy), 1)
    if sim.path_grid.is_passable_cell(20, 20):
        push_error("[mcv_move] the silo wall should block its cells"); ok = false

    for _i in 1200:
        sim.step()
    var cx: int = buggy.pos_x >> 16
    var cy: int = buggy.pos_y >> 16
    if not sim.path_grid.is_passable_cell(cx, cy):
        push_error("[mcv_move] the unit ended on an impassable cell"); ok = false
    var dx: int = cx - 35
    var dy: int = cy - 20
    if dx < 0: dx = -dx
    if dy < 0: dy = -dy
    if (dx if dx > dy else dy) > 3:
        push_error("[mcv_move] the unit should re-route around the new wall and reach its goal (ended %d,%d)" % [cx, cy])
        ok = false
    return ok


# ---- 3. Idle-unit separation -------------------------------------------------------

static func _test_idle_separation() -> bool:
    var ok: bool = true
    var m := _flat_map(32)
    var sim := SimulationServer.new(0x5E9A)
    sim.register_player(1, 0, "Crowd")
    sim.setup_pathfinding(m)

    # Three riflemen stacked on the exact same point.
    var ids: Array = []
    for _i in 3:
        ids.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(10), Fx.from_int(10), 1).id)
    for _i in 300:
        sim.step()

    var min_dist_sq: int = 1 << 62
    for i in ids.size():
        for j in range(i + 1, ids.size()):
            var a: Entity = sim.find_entity(int(ids[i]))
            var b: Entity = sim.find_entity(int(ids[j]))
            var dx: int = a.pos_x - b.pos_x
            var dy: int = a.pos_y - b.pos_y
            var dsq: int = dx * dx + dy * dy
            if dsq < min_dist_sq:
                min_dist_sq = dsq
    var min_sep: int = 16384  # at least a quarter cell apart
    if min_dist_sq < min_sep * min_sep:
        push_error("[mcv_move] stacked idle units should be pushed apart"); ok = false
    return ok