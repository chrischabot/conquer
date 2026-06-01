# TestFlowField — flow-field correctness and group-movement determinism (Part 12 §2.2).

class_name TestFlowField
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_field_correctness() and ok
    ok = _test_group_arrival() and ok
    if ok:
        print("[flowfield]    PASS")
    else:
        print("[flowfield]    FAIL")
    return ok


static func _walled_map(size: int, wall_x: int, gap_y_from: int, gap_y_to: int) -> MapData:
    var m := MapData.new()
    m.setup(size, size)
    m.biome_id = &"plains"
    m.players = 2
    for y in size:
        if y >= gap_y_from and y <= gap_y_to:
            continue
        m.set_terrain(wall_x, y, MapData.CELL_CLIFF)
    return m


# ---- 1. Field correctness ------------------------------------------------------

static func _test_field_correctness() -> bool:
    var ok: bool = true
    var m := _walled_map(32, 16, 5, 6)
    var grid := PathGrid.new()
    grid.build_from_map(m)

    var ff := FlowField.new()
    ff.build(grid, 28, 20)
    if not ff.valid:
        push_error("[flowfield] field build failed"); return false

    if ff.dist_at(16, 10) != -1:
        push_error("[flowfield] cliff cell should be off the field"); ok = false
    var d: int = ff.dist_at(4, 20)
    if d < 0:
        push_error("[flowfield] far side of the wall should drain through the gap"); ok = false

    # Following the field from (4,20) must reach the goal without entering
    # impassable cells, in at most dist steps.
    var cx: int = 4
    var cy: int = 20
    var steps: int = 0
    while (cx != ff.goal_cx or cy != ff.goal_cy) and steps <= d:
        var nxt: Array = ff.next_step_cell(cx, cy)
        if nxt.is_empty():
            push_error("[flowfield] dead end while following the field"); ok = false
            break
        cx = nxt[0]
        cy = nxt[1]
        steps += 1
        if not grid.is_passable_cell(cx, cy):
            push_error("[flowfield] field led into an impassable cell"); ok = false
            break
    if cx != ff.goal_cx or cy != ff.goal_cy:
        push_error("[flowfield] following the field did not reach the goal"); ok = false

    # Deterministic rebuild.
    var ff2 := FlowField.new()
    ff2.build(grid, 28, 20)
    if ff2.dist != ff.dist:
        push_error("[flowfield] two builds of the same field differ"); ok = false
    return ok


# ---- 2. Group arrival across the wall -------------------------------------------

static func _group_run() -> Dictionary:
    var m := _walled_map(48, 24, 22, 25)
    var sim := SimulationServer.new(0xF10F1E1D)
    sim.setup_pathfinding(m)
    var buggy: UnitTemplate = Templates.get_template(&"scout_buggy")

    var ids: Array = []
    for i in 12:
        var col: int = i % 4
        var row: int = i / 4
        var e: Entity = sim.spawn(buggy,
            MapData.cell_to_fx(5 + col), MapData.cell_to_fx(20 + row), 1)
        ids.append(e.id)

    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 2, "sort_id": 1,
        "entity_ids": ids,
        "target_x": MapData.cell_to_fx(40), "target_y": MapData.cell_to_fx(23),
        "spread": true,
    })

    for _i in 1500:
        sim.step()

    var worst: int = 0
    for e2 in sim.entities:
        var dx: int = (e2.pos_x >> 16) - 40
        var dy: int = (e2.pos_y >> 16) - 23
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        var d: int = dx if dx > dy else dy
        if d > worst:
            worst = d
    return {"crc": sim.state_crc32(), "worst": worst}


static func _test_group_arrival() -> bool:
    var a: Dictionary = _group_run()
    var b: Dictionary = _group_run()
    var ok: bool = true
    if int(a["worst"]) > 6:
        push_error("[flowfield] a group member ended %d cells from the goal" % int(a["worst"])); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[flowfield] group runs diverged: 0x%08X vs 0x%08X" % [int(a["crc"]), int(b["crc"])]); ok = false
    return ok