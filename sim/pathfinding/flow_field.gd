# FlowField — shared distance field for large group moves (Part 12 §2.2).
#
# Built once per group order from the goal cell: a breadth-first search over
# passable PathGrid cells records each cell's step distance to the goal. Units
# following the field step toward the 8-neighbour with the lowest distance
# (fixed neighbour order, ties keep the first), so one field serves any number
# of units — no per-unit A* requests for big waves.
#
# Determinism: integer-only, fixed iteration order, no RNG.

class_name FlowField
extends RefCounted

# Group orders with at least this many ground units share a flow field.
const GROUP_THRESHOLD: int = 8
# Within this BFS distance of the goal, units finish the approach directly.
const ARRIVE_DIST: int = 3

var width: int = 0
var height: int = 0
var goal_cx: int = -1
var goal_cy: int = -1
var valid: bool = false
var dist: PackedInt32Array = PackedInt32Array()   # BFS steps to goal; -1 unreachable


func build(grid: PathGrid, target_cx: int, target_cy: int) -> void:
    valid = false
    if grid == null:
        return
    width = grid.width
    height = grid.height
    var gx: int = clampi(target_cx, 0, width - 1)
    var gy: int = clampi(target_cy, 0, height - 1)
    if not grid.is_passable_cell(gx, gy):
        var near: Array = grid.nearest_passable_cell(gx, gy, 6)
        if near.is_empty():
            return
        gx = near[0]
        gy = near[1]
    goal_cx = gx
    goal_cy = gy

    dist.resize(width * height)
    dist.fill(-1)
    dist[gy * width + gx] = 0
    var queue: Array = [[gx, gy]]
    var head: int = 0
    while head < queue.size():
        var c: Array = queue[head]
        head += 1
        var cd: int = dist[c[1] * width + c[0]]
        for n in [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]:
            var nx: int = c[0] + n[0]
            var ny: int = c[1] + n[1]
            if not grid.is_passable_cell(nx, ny):
                continue
            # No corner cutting through blocked orthogonals on diagonal steps.
            if n[0] != 0 and n[1] != 0:
                if not grid.is_passable_cell(c[0] + n[0], c[1]) or not grid.is_passable_cell(c[0], c[1] + n[1]):
                    continue
            var ni: int = ny * width + nx
            if dist[ni] >= 0:
                continue
            dist[ni] = cd + 1
            queue.append([nx, ny])
    valid = true


func dist_at(cx: int, cy: int) -> int:
    if cx < 0 or cy < 0 or cx >= width or cy >= height:
        return -1
    return dist[cy * width + cx]


# The neighbouring cell with the lowest distance to the goal, or [] if the
# current cell is off the field. Fixed neighbour order keeps this deterministic.
func next_step_cell(cx: int, cy: int) -> Array:
    var here: int = dist_at(cx, cy)
    if here < 0:
        return []
    var best_d: int = here
    var best: Array = []
    for n in [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]:
        var nx: int = cx + n[0]
        var ny: int = cy + n[1]
        var d: int = dist_at(nx, ny)
        if d >= 0 and d < best_d:
            best_d = d
            best = [nx, ny]
    return best