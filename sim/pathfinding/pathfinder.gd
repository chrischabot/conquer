# Pathfinder — deterministic, budgeted grid A* over a PathGrid.
#
# Usage (all from inside the sim):
#   * request_path(entity_id, from_fx, to_fx) queues (or replaces) a request.
#   * SimulationServer calls process() once per tick: up to MAX_PATHS_PER_TICK
#     requests are resolved, each capped at MAX_EXPANSIONS expanded cells.
#   * has_result()/take_result() hand the waypoint list ([[x_fx, y_fx], ...])
#     back to the requesting LocomotorUpdate. An empty list means "no path" —
#     the locomotor degrades to the legacy straight line.
#
# Determinism: integer costs/coordinates, fixed neighbour order, binary heap
# keyed by (f, insertion sequence), FIFO request order (module iteration order).
# See CnC_Godot_Proposal/08_Pathfinding_and_Movement.md §4.

class_name Pathfinder
extends RefCounted

const MAX_PATHS_PER_TICK: int = 4
const MAX_EXPANSIONS: int = 12000
const GOAL_CLAMP_RADIUS: int = 6

const COST_STRAIGHT: int = 10
const COST_DIAGONAL: int = 14

var grid: PathGrid = null

var _pending: Dictionary = {}   # entity_id -> request Dictionary
var _order: Array = []          # entity ids in first-request order
var _results: Dictionary = {}   # entity_id -> Array of [x_fx, y_fx]


func _init(grid_in: PathGrid) -> void:
    grid = grid_in


# ---- Request API (called by LocomotorUpdate) ---------------------------------

func request_path(entity_id: int, from_x_fx: int, from_y_fx: int, to_x_fx: int, to_y_fx: int) -> void:
    if not _pending.has(entity_id):
        _order.append(entity_id)
    _pending[entity_id] = {
        "from_x": from_x_fx, "from_y": from_y_fx,
        "to_x": to_x_fx, "to_y": to_y_fx,
    }
    _results.erase(entity_id)


func cancel(entity_id: int) -> void:
    _pending.erase(entity_id)
    _results.erase(entity_id)


func has_result(entity_id: int) -> bool:
    return _results.has(entity_id)


func take_result(entity_id: int) -> Array:
    var r: Array = _results.get(entity_id, [])
    _results.erase(entity_id)
    return r


# ---- State serialization ------------------------------------------------------

func export_state() -> Dictionary:
    var pending: Array = []
    for eid in _order:
        if not _pending.has(eid):
            continue
        var req: Dictionary = _pending[eid]
        pending.append([int(eid), int(req["from_x"]), int(req["from_y"]),
            int(req["to_x"]), int(req["to_y"])])
    var results: Array = []
    var rkeys: Array = _results.keys()
    rkeys.sort()
    for eid2 in rkeys:
        var waypoints: Array = []
        for wp in _results[eid2]:
            waypoints.append([int(wp[0]), int(wp[1])])
        results.append([int(eid2), waypoints])
    return {"pending": pending, "results": results}


func import_state(data: Dictionary) -> void:
    _pending.clear()
    _order.clear()
    _results.clear()
    for entry in data.get("pending", []):
        if entry is Array and entry.size() >= 5:
            var eid: int = int(entry[0])
            _order.append(eid)
            _pending[eid] = {
                "from_x": int(entry[1]), "from_y": int(entry[2]),
                "to_x": int(entry[3]), "to_y": int(entry[4]),
            }
    for rentry in data.get("results", []):
        if rentry is Array and rentry.size() >= 2:
            var waypoints: Array = []
            for wp in rentry[1]:
                if wp is Array and wp.size() >= 2:
                    waypoints.append([int(wp[0]), int(wp[1])])
            _results[int(rentry[0])] = waypoints


# ---- Per-tick processing ------------------------------------------------------

func process() -> void:
    var done: int = 0
    while done < MAX_PATHS_PER_TICK and not _order.is_empty():
        var eid: int = _order.pop_front()
        if not _pending.has(eid):
            continue
        var req: Dictionary = _pending[eid]
        _pending.erase(eid)
        _results[eid] = _find_path(req)
        done += 1


# ---- Search -------------------------------------------------------------------

func _find_path(req: Dictionary) -> Array:
    if grid == null:
        return []
    var sx: int = clampi(int(req["from_x"]) >> 16, 0, grid.width - 1)
    var sy: int = clampi(int(req["from_y"]) >> 16, 0, grid.height - 1)
    var gx: int = clampi(int(req["to_x"]) >> 16, 0, grid.width - 1)
    var gy: int = clampi(int(req["to_y"]) >> 16, 0, grid.height - 1)

    # Start cell: if somehow impassable (shouldn't happen), look nearby.
    if not grid.is_passable_cell(sx, sy):
        var s2: Array = grid.nearest_passable_cell(sx, sy, 3)
        if s2.is_empty():
            return []
        sx = s2[0]
        sy = s2[1]
    var start_zone: int = grid.zone_of(sx, sy)

    # Goal: clamp to the nearest passable cell reachable from the start zone.
    var goal_exact: bool = grid.is_passable_cell(gx, gy) and grid.zone_of(gx, gy) == start_zone
    if not goal_exact:
        var g2: Array = grid.nearest_passable_cell(gx, gy, GOAL_CLAMP_RADIUS, start_zone)
        if g2.is_empty():
            return []
        gx = g2[0]
        gy = g2[1]

    if sx == gx and sy == gy:
        var single: Array = []
        if goal_exact:
            single.append([int(req["to_x"]), int(req["to_y"])])
        else:
            single.append([MapData.cell_to_fx(gx), MapData.cell_to_fx(gy)])
        return single

    var cells: Array = _astar(sx, sy, gx, gy)
    if cells.is_empty():
        return []
    var smoothed: Array = _smooth(cells)

    # Convert to fixed-point waypoints (skip the start cell itself).
    var waypoints: Array = []
    for i in range(1, smoothed.size()):
        var c: Array = smoothed[i]
        waypoints.append([MapData.cell_to_fx(c[0]), MapData.cell_to_fx(c[1])])
    if waypoints.is_empty():
        waypoints.append([MapData.cell_to_fx(gx), MapData.cell_to_fx(gy)])
    if goal_exact:
        # End exactly on the requested point inside the goal cell.
        waypoints[waypoints.size() - 1] = [int(req["to_x"]), int(req["to_y"])]
    return waypoints


func _astar(sx: int, sy: int, gx: int, gy: int) -> Array:
    var w: int = grid.width
    var total: int = w * grid.height
    var g_cost: PackedInt32Array = PackedInt32Array()
    g_cost.resize(total)
    g_cost.fill(2147483647)
    var came_from: PackedInt32Array = PackedInt32Array()
    came_from.resize(total)
    came_from.fill(-1)

    var start_i: int = sy * w + sx
    var goal_i: int = gy * w + gx
    g_cost[start_i] = 0

    var heap: Array = []
    var seq: int = 0
    _heap_push(heap, _heuristic(sx, sy, gx, gy) * 1000000 + seq, start_i)
    seq += 1

    var neighbors: Array = [
        [1, 0, false], [-1, 0, false], [0, 1, false], [0, -1, false],
        [1, 1, true], [1, -1, true], [-1, 1, true], [-1, -1, true],
    ]

    var expansions: int = 0
    while not heap.is_empty():
        var top: Array = _heap_pop(heap)
        var ci: int = top[1]
        if ci == goal_i:
            return _reconstruct(came_from, start_i, goal_i)
        expansions += 1
        if expansions > MAX_EXPANSIONS:
            return []
        var cx: int = ci % w
        var cy: int = ci / w
        var cg: int = g_cost[ci]
        for n in neighbors:
            var nx: int = cx + n[0]
            var ny: int = cy + n[1]
            if not grid.is_passable_cell(nx, ny):
                continue
            if n[2]:
                # No corner cutting: both orthogonal neighbours must be open.
                if not grid.is_passable_cell(cx + n[0], cy) or not grid.is_passable_cell(cx, cy + n[1]):
                    continue
            var ni: int = ny * w + nx
            var base: int = COST_DIAGONAL if n[2] else COST_STRAIGHT
            var step_cost: int = (base * grid.cell_cost(nx, ny)) / 10
            var ng: int = cg + step_cost
            if ng < g_cost[ni]:
                g_cost[ni] = ng
                came_from[ni] = ci
                var f: int = ng + _heuristic(nx, ny, gx, gy)
                _heap_push(heap, f * 1000000 + seq, ni)
                seq += 1
    return []


static func _heuristic(x1: int, y1: int, x2: int, y2: int) -> int:
    var dx: int = x2 - x1
    if dx < 0:
        dx = -dx
    var dy: int = y2 - y1
    if dy < 0:
        dy = -dy
    var lo: int = dx if dx < dy else dy
    var hi: int = dx if dx > dy else dy
    return COST_DIAGONAL * lo + COST_STRAIGHT * (hi - lo)


func _reconstruct(came_from: PackedInt32Array, start_i: int, goal_i: int) -> Array:
    var w: int = grid.width
    var cells: Array = []
    var cur: int = goal_i
    while cur != -1:
        cells.append([cur % w, cur / w])
        if cur == start_i:
            break
        cur = came_from[cur]
    cells.reverse()
    return cells


# ---- Smoothing (string pulling over passable cells) ----------------------------

func _smooth(cells: Array) -> Array:
    if cells.size() <= 2:
        return cells
    var out: Array = [cells[0]]
    var anchor: int = 0
    while anchor < cells.size() - 1:
        var best: int = anchor + 1
        var j: int = cells.size() - 1
        while j > anchor + 1:
            if _line_passable(cells[anchor][0], cells[anchor][1], cells[j][0], cells[j][1]):
                best = j
                break
            j -= 1
        out.append(cells[best])
        anchor = best
    return out


func _line_passable(x1: int, y1: int, x2: int, y2: int) -> bool:
    var dx: int = x2 - x1
    var dy: int = y2 - y1
    var adx: int = dx if dx >= 0 else -dx
    var ady: int = dy if dy >= 0 else -dy
    var sx: int = 1 if dx >= 0 else -1
    var sy: int = 1 if dy >= 0 else -1
    var x: int = x1
    var y: int = y1
    if adx >= ady:
        var err: int = adx / 2
        while x != x2:
            err -= ady
            if err < 0:
                # Diagonal step: keep corner-cut rule.
                if not grid.is_passable_cell(x + sx, y) or not grid.is_passable_cell(x, y + sy):
                    return false
                y += sy
                err += adx
            x += sx
            if not grid.is_passable_cell(x, y):
                return false
    else:
        var err2: int = ady / 2
        while y != y2:
            err2 -= adx
            if err2 < 0:
                if not grid.is_passable_cell(x + sx, y) or not grid.is_passable_cell(x, y + sy):
                    return false
                x += sx
                err2 += ady
            y += sy
            if not grid.is_passable_cell(x, y):
                return false
    return true


# ---- Binary min-heap (key, value) ----------------------------------------------

static func _heap_push(heap: Array, key: int, val: int) -> void:
    heap.append([key, val])
    var i: int = heap.size() - 1
    while i > 0:
        var parent: int = (i - 1) >> 1
        if heap[parent][0] <= heap[i][0]:
            break
        var tmp: Array = heap[parent]
        heap[parent] = heap[i]
        heap[i] = tmp
        i = parent


static func _heap_pop(heap: Array) -> Array:
    var top: Array = heap[0]
    var last: Array = heap.pop_back()
    if not heap.is_empty():
        heap[0] = last
        var i: int = 0
        var n: int = heap.size()
        while true:
            var l: int = i * 2 + 1
            var r: int = l + 1
            var smallest: int = i
            if l < n and heap[l][0] < heap[smallest][0]:
                smallest = l
            if r < n and heap[r][0] < heap[smallest][0]:
                smallest = r
            if smallest == i:
                break
            var tmp: Array = heap[smallest]
            heap[smallest] = heap[i]
            heap[i] = tmp
            i = smallest
    return top