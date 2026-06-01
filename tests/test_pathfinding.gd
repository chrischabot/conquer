# TestPathfinding — correctness and determinism checks for the grid pathfinder.

class_name TestPathfinding
extends RefCounted

const MAP_SEED: int = 424242


static func run() -> bool:
    var ok: bool = true
    ok = _test_wall_gap() and ok
    ok = _test_unreachable_and_clamp() and ok
    ok = _test_generated_map_movement() and ok
    if ok:
        print("[pathfinding]  PASS")
    else:
        print("[pathfinding]  FAIL")
    return ok


# ---- Synthetic map helpers ---------------------------------------------------

static func _walled_map(gap: bool) -> MapData:
    var m := MapData.new()
    m.setup(32, 32)
    m.biome_id = &"plains"
    m.players = 2
    for y in 32:
        if gap and (y == 5 or y == 6):
            continue
        m.set_terrain(16, y, MapData.CELL_CLIFF)
    return m


# ---- 1. Path through the only gap in a wall -----------------------------------

static func _test_wall_gap() -> bool:
    var ok: bool = true
    var m := _walled_map(true)
    var grid := PathGrid.new()
    grid.build_from_map(m)
    var pf := Pathfinder.new(grid)

    var target_x: int = MapData.cell_to_fx(28)
    var target_y: int = MapData.cell_to_fx(20)
    pf.request_path(1, MapData.cell_to_fx(4), MapData.cell_to_fx(20), target_x, target_y)
    pf.process()
    var path: Array = pf.take_result(1)

    if path.is_empty():
        push_error("[pathfinding] no path found through the wall gap"); return false
    var last: Array = path[path.size() - 1]
    if last[0] != target_x or last[1] != target_y:
        push_error("[pathfinding] path does not end on the requested target"); ok = false

    var crossed_gap: bool = false
    for wp in path:
        var cx: int = int(wp[0]) >> 16
        var cy: int = int(wp[1]) >> 16
        if not grid.is_passable_cell(cx, cy):
            push_error("[pathfinding] waypoint on impassable cell (%d,%d)" % [cx, cy]); ok = false
        if cx >= 14 and cx <= 18 and cy >= 3 and cy <= 8:
            crossed_gap = true
    if not crossed_gap:
        push_error("[pathfinding] path did not cross the wall through the gap"); ok = false
    return ok


# ---- 2. Unreachable goals and goal clamping ------------------------------------

static func _test_unreachable_and_clamp() -> bool:
    var ok: bool = true
    var m := _walled_map(false)   # solid wall, two separate zones
    var grid := PathGrid.new()
    grid.build_from_map(m)
    if grid.zone_count < 2:
        push_error("[pathfinding] solid wall should create two zones"); ok = false
    var pf := Pathfinder.new(grid)

    # Other side of the wall: unreachable, must fail cleanly.
    pf.request_path(1, MapData.cell_to_fx(4), MapData.cell_to_fx(20), MapData.cell_to_fx(28), MapData.cell_to_fx(20))
    # Goal directly on the wall: must clamp to a nearby passable cell on our side.
    pf.request_path(2, MapData.cell_to_fx(4), MapData.cell_to_fx(20), MapData.cell_to_fx(16), MapData.cell_to_fx(20))
    pf.process()

    var unreachable: Array = pf.take_result(1)
    if not unreachable.is_empty():
        push_error("[pathfinding] unreachable goal should produce no path"); ok = false

    var clamped: Array = pf.take_result(2)
    if clamped.is_empty():
        push_error("[pathfinding] goal on a cliff cell should clamp to a nearby cell"); ok = false
    else:
        var last: Array = clamped[clamped.size() - 1]
        var cx: int = int(last[0]) >> 16
        var cy: int = int(last[1]) >> 16
        if not grid.is_passable_cell(cx, cy):
            push_error("[pathfinding] clamped goal is not passable"); ok = false
        if cx > 16:
            push_error("[pathfinding] clamped goal jumped to the unreachable side"); ok = false
    return ok


# ---- 3. Generated-map movement: deterministic and terrain-aware ----------------

static func _test_generated_map_movement() -> bool:
    var a: Dictionary = _run_generated(MAP_SEED)
    var b: Dictionary = _run_generated(MAP_SEED)
    var ok: bool = true

    if int(a["crc"]) != int(b["crc"]):
        push_error("[pathfinding] generated-map runs diverged: 0x%08X vs 0x%08X"
            % [int(a["crc"]), int(b["crc"])])
        ok = false
    if not bool(a["all_passable"]):
        push_error("[pathfinding] a unit finished on an impassable cell"); ok = false
    if not bool(a["moved"]):
        push_error("[pathfinding] units did not move"); ok = false
    if int(a["worst_dist_cells"]) > 14:
        push_error("[pathfinding] a unit ended %d cells from the target" % int(a["worst_dist_cells"]))
        ok = false
    return ok


static func _run_generated(seed_value: int) -> Dictionary:
    var map: MapData = MapGenerator.generate(MapGenParams.new(seed_value, MapGenParams.SIZE_SMALL, 2, &"plains"))
    var sim := SimulationServer.new(seed_value)
    sim.setup_pathfinding(map)

    var s0: Dictionary = map.spawn_points[0]
    var s1: Dictionary = map.spawn_points[1]
    var tmpl: UnitTemplate = Templates.get_template(&"scout_buggy")

    var ids: Array = []
    var start_positions: Dictionary = {}
    for i in 4:
        var e: Entity = sim.spawn(tmpl,
            MapData.cell_to_fx(int(s0["cx"]) + (i & 1) * 2 - 1),
            MapData.cell_to_fx(int(s0["cy"]) + (i >> 1) * 2 - 1), 1)
        ids.append(e.id)
        start_positions[e.id] = [e.pos_x, e.pos_y]

    var target_x: int = MapData.cell_to_fx(int(s1["cx"]))
    var target_y: int = MapData.cell_to_fx(int(s1["cy"]))
    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 5, "sort_id": 1,
        "entity_ids": ids,
        "target_x": target_x, "target_y": target_y,
        "spread": true,
    })

    for _i in 1500:
        sim.step()

    var all_passable: bool = true
    var moved: bool = false
    var worst_dist_cells: int = 0
    for e in sim.entities:
        var cx: int = e.pos_x >> 16
        var cy: int = e.pos_y >> 16
        if not sim.path_grid.is_passable_cell(cx, cy):
            all_passable = false
        var sp: Array = start_positions.get(e.id, [e.pos_x, e.pos_y])
        if e.pos_x != sp[0] or e.pos_y != sp[1]:
            moved = true
        var dx: int = (e.pos_x - target_x) >> 16
        var dy: int = (e.pos_y - target_y) >> 16
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        var d: int = dx if dx > dy else dy
        if d > worst_dist_cells:
            worst_dist_cells = d

    return {
        "crc": sim.state_crc32(),
        "all_passable": all_passable,
        "moved": moved,
        "worst_dist_cells": worst_dist_cells,
    }