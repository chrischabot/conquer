# TestMapGen — determinism, fairness and sanity checks for the map generator.
#
# Each scenario generates the same map twice (fresh generator instances) and
# asserts a bit-identical map_crc, then runs structural checks with an
# independent BFS (not the generator's own) so validation bugs can't hide.

class_name TestMapGen
extends RefCounted

const SEED: int = 20260528


static func run() -> bool:
    var ok: bool = true

    for biome_id in [&"plains", &"mountainous", &"swamp", &"desert"]:
        ok = _check_scenario(biome_id, MapGenParams.SIZE_SMALL, 2) and ok
    ok = _check_scenario(&"plains", MapGenParams.SIZE_MEDIUM, 4) and ok

    if ok:
        print("[mapgen]       PASS")
    else:
        print("[mapgen]       FAIL")
    return ok


static func _check_scenario(biome_id: StringName, cells: int, players: int) -> bool:
    var ok: bool = true
    var label: String = "%s/%d/%dp" % [biome_id, cells, players]

    var m1: MapData = MapGenerator.generate(MapGenParams.new(SEED, cells, players, biome_id))
    var m2: MapData = MapGenerator.generate(MapGenParams.new(SEED, cells, players, biome_id))
    if m1 == null or m2 == null:
        push_error("[mapgen] %s: generation returned null" % label)
        return false

    # 1. Determinism.
    if m1.map_crc() != m2.map_crc():
        push_error("[mapgen] %s: map_crc differs between identical runs" % label); ok = false

    # 2. Spawns: count and separation.
    if m1.spawn_points.size() != players:
        push_error("[mapgen] %s: expected %d spawns, got %d" % [label, players, m1.spawn_points.size()]); ok = false
    for i in m1.spawn_points.size():
        for j in range(i + 1, m1.spawn_points.size()):
            var a: Dictionary = m1.spawn_points[i]
            var b: Dictionary = m1.spawn_points[j]
            var dx: int = int(a["cx"]) - int(b["cx"])
            var dy: int = int(a["cy"]) - int(b["cy"])
            if dx * dx + dy * dy < 30 * 30:
                push_error("[mapgen] %s: spawns %d and %d closer than 30 cells" % [label, i, j]); ok = false

    # 3. Resource fields: at least main + natural per player plus contested, all positive.
    if m1.resource_fields.size() < players * 2 + 1:
        push_error("[mapgen] %s: too few resource fields (%d)" % [label, m1.resource_fields.size()]); ok = false
    for f in m1.resource_fields:
        if int(f["credits"]) <= 0:
            push_error("[mapgen] %s: resource field with non-positive credits" % label); ok = false

    # 4. Reachability via an independent BFS from spawn 0.
    var dist: PackedInt32Array = _bfs(m1, int(m1.spawn_points[0]["cx"]), int(m1.spawn_points[0]["cy"]))
    for s in m1.spawn_points:
        if dist[m1.idx(int(s["cx"]), int(s["cy"]))] < 0:
            push_error("[mapgen] %s: spawn unreachable from spawn 0" % label); ok = false
    for f2 in m1.resource_fields:
        if dist[m1.idx(int(f2["cx"]), int(f2["cy"]))] < 0:
            push_error("[mapgen] %s: resource field unreachable" % label); ok = false

    # 5. Buildable area around each spawn.
    for s2 in m1.spawn_points:
        var clear: int = _clear_count(m1, int(s2["cx"]), int(s2["cy"]), 12)
        if clear < 280:
            push_error("[mapgen] %s: only %d buildable cells around a spawn" % [label, clear]); ok = false

    # 6. Props never sit on water/cliff cells or on resource fields.
    for p in m1.props:
        var cx: int = int(p["cx_fx"]) >> 16
        var cy: int = int(p["cy_fx"]) >> 16
        var t: int = m1.get_terrain(cx, cy)
        if t == MapData.CELL_WATER or t == MapData.CELL_CLIFF or t == MapData.CELL_BLOCKED:
            push_error("[mapgen] %s: prop on impassable cell (%d,%d)" % [label, cx, cy]); ok = false
        for f3 in m1.resource_fields:
            if cx == int(f3["cx"]) and cy == int(f3["cy"]):
                push_error("[mapgen] %s: prop on a resource field" % label); ok = false

    return ok


static func _bfs(m: MapData, sx: int, sy: int) -> PackedInt32Array:
    var dist: PackedInt32Array = PackedInt32Array()
    dist.resize(m.width * m.height)
    dist.fill(-1)
    var queue: Array = [[sx, sy]]
    dist[m.idx(sx, sy)] = 0
    var head: int = 0
    while head < queue.size():
        var c: Array = queue[head]
        head += 1
        var cd: int = dist[m.idx(c[0], c[1])]
        for n in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
            var nx: int = c[0] + n[0]
            var ny: int = c[1] + n[1]
            if not m.in_bounds(nx, ny):
                continue
            if dist[m.idx(nx, ny)] >= 0:
                continue
            if not m.is_passable(nx, ny):
                continue
            dist[m.idx(nx, ny)] = cd + 1
            queue.append([nx, ny])
    return dist


static func _clear_count(m: MapData, cx: int, cy: int, radius: int) -> int:
    var count: int = 0
    var r2: int = radius * radius
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy > r2:
                continue
            if m.get_terrain(cx + dx, cy + dy) == MapData.CELL_CLEAR:
                count += 1
    return count