# PathGrid — ground-movement costs and reachability zones for one match.
#
# Built once from MapData at match setup (08_Pathfinding_and_Movement.md §4).
# Costs are integer step multipliers consumed by the A* in pathfinder.gd:
#   CLEAR / RAMP -> 10     (baseline)
#   FOREST       -> 12     (slight penalty until forests gate vehicles)
#   ROUGH        -> 20     (marsh / scree route at half value)
#   WATER / CLIFF / BLOCKED -> 0 (impassable)
#
# Zones are flood-filled connected components over passable cells; two cells in
# different zones are mutually unreachable, which lets the pathfinder reject or
# clamp impossible goals without running a search.
#
# Deterministic: integer-only, fixed iteration order.

class_name PathGrid
extends RefCounted

var width: int = 0
var height: int = 0
var cost: PackedInt32Array = PackedInt32Array()   # 0 = impassable
var zone: PackedInt32Array = PackedInt32Array()   # -1 = impassable
var zone_count: int = 0
var naval: bool = false


func build_from_map(map: MapData, naval_mode: bool = false) -> void:
    naval = naval_mode
    width = map.width
    height = map.height
    cost.resize(width * height)
    zone.resize(width * height)
    zone.fill(-1)
    for cy in height:
        for cx in width:
            cost[cy * width + cx] = _terrain_cost(map.get_terrain(cx, cy))
    _flood_zones()


func _terrain_cost(t: int) -> int:
    if naval:
        return 10 if t == MapData.CELL_WATER else 0
    match t:
        MapData.CELL_CLEAR, MapData.CELL_RAMP:
            return 10
        MapData.CELL_FOREST:
            return 12
        MapData.CELL_ROUGH:
            return 20
        _:
            return 0


func idx(cx: int, cy: int) -> int:
    return cy * width + cx


func in_bounds(cx: int, cy: int) -> bool:
    return cx >= 0 and cy >= 0 and cx < width and cy < height


func is_passable_cell(cx: int, cy: int) -> bool:
    if not in_bounds(cx, cy):
        return false
    return cost[cy * width + cx] > 0


func cell_cost(cx: int, cy: int) -> int:
    if not in_bounds(cx, cy):
        return 0
    return cost[cy * width + cx]


func zone_of(cx: int, cy: int) -> int:
    if not in_bounds(cx, cy):
        return -1
    return zone[cy * width + cx]


# Nearest passable cell to (cx, cy) within max_radius, optionally restricted to
# a zone. Deterministic expanding-ring search; returns [x, y] or [].
func nearest_passable_cell(cx: int, cy: int, max_radius: int = 6, required_zone: int = -1) -> Array:
    if is_passable_cell(cx, cy) and (required_zone < 0 or zone_of(cx, cy) == required_zone):
        return [cx, cy]
    for r in range(1, max_radius + 1):
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                var ring: int = dx if dx >= 0 else -dx
                var ring_y: int = dy if dy >= 0 else -dy
                if (ring if ring > ring_y else ring_y) != r:
                    continue
                var x: int = cx + dx
                var y: int = cy + dy
                if is_passable_cell(x, y) and (required_zone < 0 or zone_of(x, y) == required_zone):
                    return [x, y]
    return []


# Mark a square footprint of cells impassable (building placed/pre-placed).
# Zones are left untouched: blocked cells are excluded by is_passable_cell,
# and reachability for the rest of their zone is unaffected in practice.
func stamp_blocked(anchor_x: int, anchor_y: int, size: int) -> void:
    for dy in size:
        for dx in size:
            var x: int = anchor_x + dx
            var y: int = anchor_y + dy
            if in_bounds(x, y):
                cost[y * width + x] = 0


# Restore a previously stamped footprint (sold or destroyed building),
# recomputing each cell's cost from the map terrain — or the CLEAR baseline
# when no map is supplied (synthetic test scenarios).
func unstamp(anchor_x: int, anchor_y: int, size: int, map = null) -> void:
    for dy in size:
        for dx in size:
            var x: int = anchor_x + dx
            var y: int = anchor_y + dy
            if not in_bounds(x, y):
                continue
            var c: int = 0 if naval else 10
            if map != null:
                c = _terrain_cost(map.get_terrain(x, y))
            cost[y * width + x] = c


# ---- Internals ---------------------------------------------------------------

func _flood_zones() -> void:
    zone_count = 0
    for cy in height:
        for cx in width:
            var i: int = cy * width + cx
            if cost[i] <= 0 or zone[i] >= 0:
                continue
            _flood_from(cx, cy, zone_count)
            zone_count += 1


func _flood_from(sx: int, sy: int, zone_id: int) -> void:
    var queue: Array = [[sx, sy]]
    zone[sy * width + sx] = zone_id
    var head: int = 0
    while head < queue.size():
        var c: Array = queue[head]
        head += 1
        for n in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
            var nx: int = c[0] + n[0]
            var ny: int = c[1] + n[1]
            if not in_bounds(nx, ny):
                continue
            var ni: int = ny * width + nx
            if cost[ni] <= 0 or zone[ni] >= 0:
                continue
            zone[ni] = zone_id
            queue.append([nx, ny])