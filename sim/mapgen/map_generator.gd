# MapGenerator — the deterministic random-map pipeline (06_Map_Generation.md §6.4).
#
# Stages (all integer / fixed-point, driven by DetRng + DetNoise only):
#   S1 macro layout   : spawns on a square ring (symmetric spacing), naturals,
#                       contested sites, lane graph
#   S2 elevation      : domain-warped fBm + biome ridged blend, terraced into
#                       discrete levels, speckle smoothing
#   S3 water & rough  : biome water cutoff + moisture-band rough/marsh
#   S3b flatten       : spawn build zones and resource sites flattened/protected
#   S4 ramps          : carve ramps (and water fords) along every lane edge
#   S5 cliffs         : level-transition cells become CLIFF unless ramped
#   S6 resources      : main/natural per spawn + contested fields, biome richness
#   S7 decoration     : forest clumps, scattered props, wreck/debris sites
#   S8 validation     : reachability (with corridor-carving repair), buildable
#                       area, resource-distance fairness; reroll with seed+1
#
# The output MapData is consumed by the sim (spawns, resources, passability)
# and the presentation (elevation, terrain classes, props). map_crc()
# fingerprints the result for cross-peer verification.

class_name MapGenerator
extends RefCounted

const MAX_ATTEMPTS: int = 5

const SPAWN_FLATTEN_RADIUS: int = 16
const SPAWN_BUILD_RADIUS: int = 12
const RESOURCE_FLATTEN_RADIUS: int = 3
const MIN_BUILDABLE_CELLS: int = 280

const BASE_FIELD_CREDITS: int = 3000
const CONTESTED_FIELD_CREDITS: int = 3750

# ---- Working state -----------------------------------------------------------

var params: MapGenParams
var biome: MapBiomeDef
var data: MapData
var rng: DetRng
var elev_noise: DetNoise
var warp_noise: DetNoise
var moisture_noise: DetNoise

var raw_elev: PackedInt32Array = PackedInt32Array()
var protected_mask: PackedByteArray = PackedByteArray()

# Site lists computed by the macro layout (cells).
var natural_sites: Array = []      # one per spawn: { "cx", "cy", "spawn": int }
var main_sites: Array = []         # one per spawn: { "cx", "cy", "spawn": int }
var contested_sites: Array = []    # shared:        { "cx", "cy" }


# ============================================================================
# Entry point
# ============================================================================

static func generate(p: MapGenParams) -> MapData:
    for attempt in MAX_ATTEMPTS:
        var gen := MapGenerator.new()
        var result: MapData = gen._generate_once(p, attempt, attempt == MAX_ATTEMPTS - 1)
        if result != null:
            return result
    # Unreachable (last attempt force-accepts), but keep the type checker happy.
    return null


func _generate_once(p: MapGenParams, attempt: int, force_accept: bool) -> MapData:
    params = p
    biome = Biomes.get_biome(p.biome_id)
    if biome == null:
        biome = Biomes.get_biome(&"plains")
    var seed_value: int = p.seed_value + attempt * 7919
    if seed_value == 0:
        seed_value = 1

    rng = DetRng.new(seed_value)
    elev_noise = DetNoise.make(seed_value, 1)
    warp_noise = DetNoise.make(seed_value, 2)
    moisture_noise = DetNoise.make(seed_value, 3)

    data = MapData.new()
    data.setup(p.cells, p.cells)
    data.seed_value = seed_value
    data.biome_id = biome.id
    data.players = p.players

    raw_elev = PackedInt32Array()
    raw_elev.resize(p.cells * p.cells)
    protected_mask = PackedByteArray()
    protected_mask.resize(p.cells * p.cells)
    protected_mask.fill(0)
    natural_sites = []
    main_sites = []
    contested_sites = []

    _place_macro_layout()
    _generate_elevation()
    _flatten_key_zones()
    _apply_water_and_rough()
    _carve_ramps_along_lanes()
    _classify_cliffs()
    _place_resources()
    _scatter_decoration()

    if _validate_and_repair() or force_accept:
        return data
    return null


# ============================================================================
# S1 — Macro layout
# ============================================================================

func _place_macro_layout() -> void:
    var w: int = data.width
    var margin: int = SPAWN_FLATTEN_RADIUS + 6
    if margin < w / 6:
        margin = w / 6
    var lo: int = margin
    var hi: int = w - 1 - margin
    var side: int = hi - lo
    var perimeter: int = side * 4
    var center: int = w / 2

    var offset: int = rng.next_int(0, perimeter)
    for k in params.players:
        var d: int = (offset + (k * perimeter) / params.players) % perimeter
        var sp: Array = _perimeter_point(lo, hi, d)
        data.spawn_points.append({"cx": sp[0], "cy": sp[1]})

    # Naturals + mains: along the spawn->centre direction.
    for k in params.players:
        var s: Dictionary = data.spawn_points[k]
        var dx: int = center - int(s["cx"])
        var dy: int = center - int(s["cy"])
        var dist: int = Fx.isqrt(dx * dx + dy * dy)
        if dist < 1:
            dist = 1
        var main_d: int = 8
        var nat_d: int = dist * 35 / 100
        if nat_d > 22:
            nat_d = 22
        if nat_d < 14:
            nat_d = 14
        main_sites.append({
            "cx": int(s["cx"]) + dx * main_d / dist,
            "cy": int(s["cy"]) + dy * main_d / dist,
            "spawn": k,
        })
        natural_sites.append({
            "cx": int(s["cx"]) + dx * nat_d / dist,
            "cy": int(s["cy"]) + dy * nat_d / dist,
            "spawn": k,
        })

    # Contested sites: map centre + pulled-in midpoints between adjacent spawns.
    contested_sites.append({"cx": center, "cy": center})
    if params.players >= 2:
        for k in params.players:
            var a: Dictionary = data.spawn_points[k]
            var b: Dictionary = data.spawn_points[(k + 1) % params.players]
            var mx: int = (int(a["cx"]) + int(b["cx"])) / 2
            var my: int = (int(a["cy"]) + int(b["cy"])) / 2
            mx += (center - mx) * 25 / 100
            my += (center - my) * 25 / 100
            contested_sites.append({"cx": mx, "cy": my})

    # Lane graph: spawn->natural, natural->centre, spawn->next spawn.
    for k in params.players:
        var s2: Dictionary = data.spawn_points[k]
        var n2: Dictionary = natural_sites[k]
        data.lane_edges.append({
            "x1": int(s2["cx"]), "y1": int(s2["cy"]),
            "x2": int(n2["cx"]), "y2": int(n2["cy"]),
        })
        data.lane_edges.append({
            "x1": int(n2["cx"]), "y1": int(n2["cy"]),
            "x2": center, "y2": center,
        })
        var s3: Dictionary = data.spawn_points[(k + 1) % params.players]
        data.lane_edges.append({
            "x1": int(s2["cx"]), "y1": int(s2["cy"]),
            "x2": int(s3["cx"]), "y2": int(s3["cy"]),
        })


# Walk the rectangle perimeter [lo..hi]^2 by distance d.
func _perimeter_point(lo: int, hi: int, d: int) -> Array:
    var side: int = hi - lo
    var leg: int = d / side
    var t: int = d % side
    match leg % 4:
        0: return [lo + t, lo]          # top edge, left -> right
        1: return [hi, lo + t]          # right edge, top -> bottom
        2: return [hi - t, hi]          # bottom edge, right -> left
        _: return [lo, hi - t]          # left edge, bottom -> top


# ============================================================================
# S2 — Elevation
# ============================================================================

func _generate_elevation() -> void:
    var w: int = data.width
    var h: int = data.height
    var levels: int = biome.elevation_levels
    if levels < 1:
        levels = 1
    var blend: int = biome.ridged_blend_fx
    var spacing: int = biome.feature_size_cells

    for cy in h:
        for cx in w:
            var e: int = elev_noise.warped_fbm(
                cx, cy, 4, spacing, warp_noise, biome.warp_amp_cells, 48)
            if blend > 0:
                var r: int = elev_noise.ridged_fbm(cx, cy, 3, spacing)
                e = ((e * (65536 - blend)) + (r * blend)) >> 16
            var i: int = cy * w + cx
            raw_elev[i] = e
            var level: int = (e * levels) >> 16
            if level >= levels:
                level = levels - 1
            data.elevation[i] = level

    _smooth_levels()


# Remove single-cell speckles: a cell whose level matches none of its
# 4-neighbours adopts the most common neighbour level.
func _smooth_levels() -> void:
    var w: int = data.width
    var h: int = data.height
    for cy in h:
        for cx in w:
            var lv: int = data.get_elevation(cx, cy)
            var counts: Dictionary = {}
            var matches: int = 0
            for n in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
                var nx: int = cx + n[0]
                var ny: int = cy + n[1]
                if not data.in_bounds(nx, ny):
                    continue
                var nl: int = data.get_elevation(nx, ny)
                counts[nl] = int(counts.get(nl, 0)) + 1
                if nl == lv:
                    matches += 1
            if matches == 0 and counts.size() > 0:
                var best_level: int = lv
                var best_count: int = 0
                var keys: Array = counts.keys()
                keys.sort()
                for key in keys:
                    if int(counts[key]) > best_count:
                        best_count = int(counts[key])
                        best_level = int(key)
                data.set_elevation(cx, cy, best_level)


# ============================================================================
# S3b — Flatten and protect key zones
# ============================================================================

func _flatten_key_zones() -> void:
    for k in params.players:
        var s: Dictionary = data.spawn_points[k]
        _flatten_circle(int(s["cx"]), int(s["cy"]), SPAWN_FLATTEN_RADIUS,
            data.get_elevation(int(s["cx"]), int(s["cy"])))
    for site in main_sites + natural_sites + contested_sites:
        var cx: int = int(site["cx"])
        var cy: int = int(site["cy"])
        _flatten_circle(cx, cy, RESOURCE_FLATTEN_RADIUS, data.get_elevation(cx, cy))


func _flatten_circle(cx: int, cy: int, radius: int, level: int) -> void:
    var r2: int = radius * radius
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy > r2:
                continue
            var x: int = cx + dx
            var y: int = cy + dy
            if not data.in_bounds(x, y):
                continue
            data.set_elevation(x, y, level)
            protected_mask[y * data.width + x] = 1


# ============================================================================
# S3 — Water and rough ground
# ============================================================================

func _apply_water_and_rough() -> void:
    var w: int = data.width
    var h: int = data.height
    var cutoff: int = biome.water_cutoff_fx
    var rough_band: int = biome.rough_band_fx

    for cy in h:
        for cx in w:
            var i: int = cy * w + cx
            if protected_mask[i] != 0:
                continue
            if cutoff > 0 and raw_elev[i] < cutoff and data.elevation[i] == 0:
                data.terrain[i] = MapData.CELL_WATER
                continue
            if rough_band > 0:
                var m: int = moisture_noise.fbm(cx, cy, 3, 22)
                if m > 32768 - rough_band / 2 and m < 32768 + rough_band / 2:
                    data.terrain[i] = MapData.CELL_ROUGH

    # Swamp: ring every water cell with marsh (ROUGH).
    if biome.marsh_rings_water:
        for cy in h:
            for cx in w:
                var i2: int = cy * w + cx
                if data.terrain[i2] != MapData.CELL_CLEAR or protected_mask[i2] != 0:
                    continue
                for n in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
                    if data.get_terrain(cx + n[0], cy + n[1]) == MapData.CELL_WATER:
                        data.terrain[i2] = MapData.CELL_ROUGH
                        break


# ============================================================================
# S4 — Ramps and fords along the lane graph
# ============================================================================

func _carve_ramps_along_lanes() -> void:
    for edge in data.lane_edges:
        var line: Array = _line_cells(int(edge["x1"]), int(edge["y1"]), int(edge["x2"]), int(edge["y2"]))
        for j in line.size():
            var c: Array = line[j]
            var cx: int = c[0]
            var cy: int = c[1]
            # Ford any water on the lane.
            if data.get_terrain(cx, cy) == MapData.CELL_WATER:
                _stamp_ramp(cx, cy, MapData.CELL_ROUGH)
            # Ramp any elevation transition along the lane.
            if j > 0:
                var p: Array = line[j - 1]
                if data.get_elevation(cx, cy) != data.get_elevation(p[0], p[1]):
                    _stamp_ramp(cx, cy, MapData.CELL_RAMP)
                    _stamp_ramp(p[0], p[1], MapData.CELL_RAMP)


func _stamp_ramp(cx: int, cy: int, cell_class: int) -> void:
    for dy in range(-1, 2):
        for dx in range(-1, 2):
            var x: int = cx + dx
            var y: int = cy + dy
            if not data.in_bounds(x, y):
                continue
            var t: int = data.get_terrain(x, y)
            if cell_class == MapData.CELL_ROUGH:
                if t == MapData.CELL_WATER:
                    data.set_terrain(x, y, MapData.CELL_ROUGH)
            else:
                if t == MapData.CELL_CLEAR or t == MapData.CELL_ROUGH:
                    data.set_terrain(x, y, MapData.CELL_RAMP)


# Bresenham line between two cells (inclusive).
func _line_cells(x1: int, y1: int, x2: int, y2: int) -> Array:
    var cells: Array = []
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
            cells.append([x, y])
            err -= ady
            if err < 0:
                y += sy
                err += adx
            x += sx
    else:
        var err2: int = ady / 2
        while y != y2:
            cells.append([x, y])
            err2 -= adx
            if err2 < 0:
                x += sx
                err2 += ady
            y += sy
    cells.append([x2, y2])
    return cells


# ============================================================================
# S5 — Cliff classification
# ============================================================================

func _classify_cliffs() -> void:
    var w: int = data.width
    var h: int = data.height
    for cy in h:
        for cx in w:
            var i: int = cy * w + cx
            var t: int = data.terrain[i]
            if t != MapData.CELL_CLEAR and t != MapData.CELL_ROUGH:
                continue
            var lv: int = data.elevation[i]
            for n in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
                var nx: int = cx + n[0]
                var ny: int = cy + n[1]
                if not data.in_bounds(nx, ny):
                    continue
                if data.get_elevation(nx, ny) != lv:
                    data.terrain[i] = MapData.CELL_CLIFF
                    break


# ============================================================================
# S6 — Resources
# ============================================================================

func _place_resources() -> void:
    var richness: int = biome.resource_richness_fx
    for site in main_sites:
        _add_field(int(site["cx"]), int(site["cy"]),
            (BASE_FIELD_CREDITS * richness) >> 16, &"main")
    for site in natural_sites:
        _add_field(int(site["cx"]), int(site["cy"]),
            (BASE_FIELD_CREDITS * richness) >> 16, &"natural")
    for site in contested_sites:
        _add_field(int(site["cx"]), int(site["cy"]),
            (CONTESTED_FIELD_CREDITS * richness) >> 16, &"contested")


func _add_field(cx: int, cy: int, credits: int, kind: StringName) -> void:
    data.set_terrain(cx, cy, MapData.CELL_CLEAR)
    data.resource_fields.append({"cx": cx, "cy": cy, "credits": credits, "kind": kind})


# ============================================================================
# S7 — Decoration (foliage, rocks, wrecks, debris)
# ============================================================================

func _scatter_decoration() -> void:
    var land_cells: int = 0
    for i in data.terrain.size():
        var t: int = data.terrain[i]
        if t == MapData.CELL_CLEAR or t == MapData.CELL_ROUGH:
            land_cells += 1

    # Forest clumps.
    var clumps: int = (land_cells * biome.forest_clumps_per_10kcell) / 10000
    for _c in clumps:
        var pos: Array = _find_decor_cell(40)
        if pos.is_empty():
            continue
        var radius: int = biome.forest_clump_radius
        var r2: int = radius * radius
        for dy in range(-radius, radius + 1):
            for dx in range(-radius, radius + 1):
                if dx * dx + dy * dy > r2:
                    continue
                if rng.next_int(0, 100) >= 30:
                    continue
                var x: int = pos[0] + dx
                var y: int = pos[1] + dy
                if _decor_allowed(x, y):
                    _add_prop(_pick(biome.tree_types), x, y)

    # Lone scatter (rocks / bushes / cacti / tufts).
    var scatter: int = (land_cells * biome.scatter_per_10kcell) / 10000
    for _s in scatter:
        var pos2: Array = _find_decor_cell(10)
        if pos2.is_empty():
            continue
        var pool: Array = biome.scatter_types if rng.next_int(0, 100) < 75 else biome.tree_types
        _add_prop(_pick(pool), pos2[0], pos2[1])

    # Wreck / debris sites: contested points and lane midpoints are old
    # battlegrounds; biomes add their own flavour spots.
    var sites: int = (land_cells * biome.wreck_sites_per_10kcell) / 10000
    if sites < 2:
        sites = 2
    var candidates: Array = []
    for site in contested_sites:
        candidates.append([int(site["cx"]), int(site["cy"])])
    for edge in data.lane_edges:
        candidates.append([(int(edge["x1"]) + int(edge["x2"])) / 2,
                           (int(edge["y1"]) + int(edge["y2"])) / 2])
    var placed: int = 0
    var ci: int = rng.next_int(0, candidates.size())
    while placed < sites and candidates.size() > 0:
        var c: Array = candidates[ci % candidates.size()]
        ci += 1
        placed += 1
        _place_wreck_site(c[0], c[1])

    # Desert: a derelict convoy strung along one lane.
    if biome.id == &"desert" and data.lane_edges.size() > 0:
        var edge2: Dictionary = data.lane_edges[rng.next_int(0, data.lane_edges.size())]
        var line: Array = _line_cells(int(edge2["x1"]), int(edge2["y1"]), int(edge2["x2"]), int(edge2["y2"]))
        var step: int = 4
        var n: int = line.size() / step
        for j in n:
            var c2: Array = line[j * step]
            if _decor_allowed(c2[0], c2[1]):
                _add_prop(&"wreck_vehicle", c2[0], c2[1])


func _place_wreck_site(cx: int, cy: int) -> void:
    var wrecks: int = 2 + rng.next_int(0, 3)
    var debris: int = 2 + rng.next_int(0, 2)
    for _i in wrecks:
        var x: int = cx + rng.next_int(-3, 4)
        var y: int = cy + rng.next_int(-3, 4)
        if _decor_allowed(x, y):
            _add_prop(_pick(biome.debris_types), x, y)
    for _i in debris:
        var x2: int = cx + rng.next_int(-4, 5)
        var y2: int = cy + rng.next_int(-4, 5)
        if _decor_allowed(x2, y2):
            _add_prop(&"debris_rubble", x2, y2)


func _find_decor_cell(tries: int) -> Array:
    for _t in tries:
        var cx: int = rng.next_int(2, data.width - 2)
        var cy: int = rng.next_int(2, data.height - 2)
        if _decor_allowed(cx, cy):
            return [cx, cy]
    return []


func _decor_allowed(cx: int, cy: int) -> bool:
    if not data.in_bounds(cx, cy):
        return false
    var t: int = data.get_terrain(cx, cy)
    if t != MapData.CELL_CLEAR and t != MapData.CELL_ROUGH:
        return false
    # Keep out of spawn build zones.
    for s in data.spawn_points:
        var dx: int = cx - int(s["cx"])
        var dy: int = cy - int(s["cy"])
        if dx * dx + dy * dy <= (SPAWN_BUILD_RADIUS + 2) * (SPAWN_BUILD_RADIUS + 2):
            return false
    # Keep clear of resource sites.
    for site in main_sites + natural_sites + contested_sites:
        var dx2: int = cx - int(site["cx"])
        var dy2: int = cy - int(site["cy"])
        if dx2 * dx2 + dy2 * dy2 <= 9:
            return false
    return true


func _pick(pool: Array) -> StringName:
    if pool.is_empty():
        return &"rock_small"
    return pool[rng.next_int(0, pool.size())]


func _add_prop(type: StringName, cx: int, cy: int, blocker: bool = false) -> void:
    var jitter_x: int = rng.next_int(-24576, 24577)
    var jitter_y: int = rng.next_int(-24576, 24577)
    data.props.append({
        "type": type,
        "cx_fx": MapData.cell_to_fx(cx) + jitter_x,
        "cy_fx": MapData.cell_to_fx(cy) + jitter_y,
        "rot16": rng.next_int(0, 16),
        "scale_fx": 49152 + rng.next_int(0, 32769),
        "blocker": blocker,
    })


# ============================================================================
# S8 — Validation & repair
# ============================================================================

func _validate_and_repair() -> bool:
    # 1. Reachability with corridor-carving repair (two rounds).
    for _round in 2:
        var dist: PackedInt32Array = _bfs_from(int(data.spawn_points[0]["cx"]), int(data.spawn_points[0]["cy"]))
        var unreachable: Array = _unreachable_targets(dist)
        if unreachable.is_empty():
            break
        for target in unreachable:
            _carve_corridor(int(data.spawn_points[0]["cx"]), int(data.spawn_points[0]["cy"]),
                target[0], target[1])
    var final_dist: PackedInt32Array = _bfs_from(int(data.spawn_points[0]["cx"]), int(data.spawn_points[0]["cy"]))
    if not _unreachable_targets(final_dist).is_empty():
        return false

    # 2. Buildable area per spawn (force-clear repair, then assert).
    for s in data.spawn_points:
        var cx: int = int(s["cx"])
        var cy: int = int(s["cy"])
        if _buildable_count(cx, cy) < MIN_BUILDABLE_CELLS:
            _force_clear_zone(cx, cy, SPAWN_BUILD_RADIUS + 1)
        if _buildable_count(cx, cy) < MIN_BUILDABLE_CELLS:
            return false

    # 3. Resource-distance fairness: spawn -> own main + natural path distances.
    var mains: Array = []
    var naturals: Array = []
    for k in params.players:
        var sd: PackedInt32Array = _bfs_from(int(data.spawn_points[k]["cx"]), int(data.spawn_points[k]["cy"]))
        var m: Dictionary = main_sites[k]
        var n: Dictionary = natural_sites[k]
        var dm: int = sd[data.idx(int(m["cx"]), int(m["cy"]))]
        var dn: int = sd[data.idx(int(n["cx"]), int(n["cy"]))]
        if dm < 0 or dn < 0:
            return false
        mains.append(dm)
        naturals.append(dn)
    if not _spread_ok(mains, 40) or not _spread_ok(naturals, 40):
        return false
    return true


func _spread_ok(values: Array, percent: int) -> bool:
    if values.size() <= 1:
        return true
    var lo: int = int(values[0])
    var hi: int = int(values[0])
    var total: int = 0
    for v in values:
        if int(v) < lo: lo = int(v)
        if int(v) > hi: hi = int(v)
        total += int(v)
    var mean: int = total / values.size()
    if mean < 1:
        mean = 1
    return (hi - lo) * 100 / mean <= percent


func _unreachable_targets(dist: PackedInt32Array) -> Array:
    var bad: Array = []
    for s in data.spawn_points:
        if dist[data.idx(int(s["cx"]), int(s["cy"]))] < 0:
            bad.append([int(s["cx"]), int(s["cy"])])
    for f in data.resource_fields:
        if dist[data.idx(int(f["cx"]), int(f["cy"]))] < 0:
            bad.append([int(f["cx"]), int(f["cy"])])
    return bad


func _bfs_from(sx: int, sy: int) -> PackedInt32Array:
    var w: int = data.width
    var dist: PackedInt32Array = PackedInt32Array()
    dist.resize(w * data.height)
    dist.fill(-1)
    if not data.is_passable(sx, sy):
        # Spawn cells are always cleared by construction, but be safe.
        data.set_terrain(sx, sy, MapData.CELL_CLEAR)
    var queue: Array = [[sx, sy]]
    dist[sy * w + sx] = 0
    var head: int = 0
    while head < queue.size():
        var c: Array = queue[head]
        head += 1
        var cd: int = dist[c[1] * w + c[0]]
        for n in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
            var nx: int = c[0] + n[0]
            var ny: int = c[1] + n[1]
            if not data.in_bounds(nx, ny):
                continue
            var ni: int = ny * w + nx
            if dist[ni] >= 0:
                continue
            if not data.is_passable(nx, ny):
                continue
            dist[ni] = cd + 1
            queue.append([nx, ny])
    return dist


func _carve_corridor(x1: int, y1: int, x2: int, y2: int) -> void:
    var line: Array = _line_cells(x1, y1, x2, y2)
    for c in line:
        for dy in range(-1, 2):
            for dx in range(-1, 2):
                var x: int = c[0] + dx
                var y: int = c[1] + dy
                if not data.in_bounds(x, y):
                    continue
                var t: int = data.get_terrain(x, y)
                if t == MapData.CELL_CLIFF or t == MapData.CELL_BLOCKED:
                    data.set_terrain(x, y, MapData.CELL_RAMP)
                elif t == MapData.CELL_WATER:
                    data.set_terrain(x, y, MapData.CELL_ROUGH)


func _buildable_count(cx: int, cy: int) -> int:
    var count: int = 0
    var r: int = SPAWN_BUILD_RADIUS
    var r2: int = r * r
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx * dx + dy * dy > r2:
                continue
            if data.get_terrain(cx + dx, cy + dy) == MapData.CELL_CLEAR:
                count += 1
    return count


func _force_clear_zone(cx: int, cy: int, radius: int) -> void:
    var level: int = data.get_elevation(cx, cy)
    var r2: int = radius * radius
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy > r2:
                continue
            var x: int = cx + dx
            var y: int = cy + dy
            if not data.in_bounds(x, y):
                continue
            data.set_elevation(x, y, level)
            data.set_terrain(x, y, MapData.CELL_CLEAR)