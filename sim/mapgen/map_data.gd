# MapData — the generated map, in pure integers.
#
# This is the single source of truth the simulation consumes (spawn points,
# resource fields, passability) and the presentation renders from (elevation,
# terrain classes, props). Nothing in here is a float and nothing references
# the scene tree, so it is lockstep-safe and unit-testable headlessly.
#
# Cell coordinates are plain ints (0..width-1, 0..height-1); world fixed-point
# positions are cell * Fx.ONE + Fx.HALF (cell centres).

class_name MapData
extends RefCounted

# Terrain classes (passability + splat driver).
const CELL_CLEAR: int   = 0   # buildable, passable
const CELL_ROUGH: int   = 1   # passable (slow later), not buildable
const CELL_FOREST: int  = 2   # reserved for the pathfinding phase
const CELL_WATER: int   = 3   # impassable (naval later)
const CELL_CLIFF: int   = 4   # impassable level transition
const CELL_RAMP: int    = 5   # passable level transition
const CELL_BLOCKED: int = 6   # impassable misc

var width: int = 0
var height: int = 0
var seed_value: int = 0
var biome_id: StringName = &""
var players: int = 2

var terrain: PackedInt32Array = PackedInt32Array()
var elevation: PackedInt32Array = PackedInt32Array()

# [{ "cx": int, "cy": int }] — one per player, index = player slot.
var spawn_points: Array = []
# [{ "cx": int, "cy": int, "credits": int, "kind": StringName }] kind: main / natural / contested
var resource_fields: Array = []
# [{ "type": StringName, "cx_fx": int, "cy_fx": int, "rot16": int, "scale_fx": int, "blocker": bool }]
var props: Array = []
# [{ "x1": int, "y1": int, "x2": int, "y2": int }] — macro lanes used for ramps/validation
var lane_edges: Array = []


func setup(w: int, h: int) -> void:
    width = w
    height = h
    terrain.resize(w * h)
    elevation.resize(w * h)
    terrain.fill(CELL_CLEAR)
    elevation.fill(0)


func idx(cx: int, cy: int) -> int:
    return cy * width + cx


func in_bounds(cx: int, cy: int) -> bool:
    return cx >= 0 and cy >= 0 and cx < width and cy < height


func get_terrain(cx: int, cy: int) -> int:
    if not in_bounds(cx, cy):
        return CELL_BLOCKED
    return terrain[cy * width + cx]


func set_terrain(cx: int, cy: int, v: int) -> void:
    if in_bounds(cx, cy):
        terrain[cy * width + cx] = v


func get_elevation(cx: int, cy: int) -> int:
    if not in_bounds(cx, cy):
        return 0
    return elevation[cy * width + cx]


func set_elevation(cx: int, cy: int, v: int) -> void:
    if in_bounds(cx, cy):
        elevation[cy * width + cx] = v


# Passable for ground movement (pathfinding phase will refine this).
func is_passable(cx: int, cy: int) -> bool:
    var t: int = get_terrain(cx, cy)
    return t == CELL_CLEAR or t == CELL_ROUGH or t == CELL_RAMP or t == CELL_FOREST


# Cell centre in 16.16 world units.
static func cell_to_fx(c: int) -> int:
    return c * 65536 + 32768


# ---- Canonical CRC ------------------------------------------------------------
# Fingerprint of everything gameplay-affecting; compared across peers at game
# start (and folded into the sim state CRC) to catch generation desyncs.

func map_crc() -> int:
    var values: Array = []
    values.append(width)
    values.append(height)
    values.append(seed_value)
    values.append(Crc32.hash_string(String(biome_id)))
    values.append(players)
    for i in terrain.size():
        values.append(terrain[i])
        values.append(elevation[i])
    for sp in spawn_points:
        values.append(int(sp["cx"]))
        values.append(int(sp["cy"]))
    for rf in resource_fields:
        values.append(int(rf["cx"]))
        values.append(int(rf["cy"]))
        values.append(int(rf["credits"]))
    for p in props:
        values.append(Crc32.hash_string(String(p["type"])))
        values.append(int(p["cx_fx"]))
        values.append(int(p["cy_fx"]))
        values.append(int(p["rot16"]))
        values.append(int(p["scale_fx"]))
        values.append(1 if p["blocker"] else 0)
    return Crc32.of_ints(values)