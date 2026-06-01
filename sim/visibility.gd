# VisionSystem — per-player fog of war over the map grid (Part 9 + follow-ups).
#
# Three states per player per cell:
#   unexplored (never seen), explored (seen before, not currently visible),
#   visible (inside some owned entity's sight radius right now).
#
# The visible layer is fully recomputed every UPDATE_INTERVAL ticks by stamping
# a sight circle for every active owned entity; explored bits accumulate.
# Elevation rule: a ground unit cannot see cells on a higher elevation level
# than its own (adjacent cells exempt); aircraft ignore the rule.
#
# Follow-ups (Part 9 v1.1):
#   * Team vision — allied players share visibility through the alliance table;
#     is_visible / is_explored consult every ally's layer.
#   * Ghost memory — enemy structures seen at least once are remembered per
#     player (id, type, cell); the ghost persists under fog and is removed when
#     the player can see the cell again and the structure is gone.
#
# Determinism: integer math, fixed iteration order (sim entity order), packed
# byte arrays. Visibility is derived state and is not part of the CRC.
# Legacy test scenarios never construct a VisionSystem, so they are unaffected.

class_name VisionSystem
extends RefCounted

const UPDATE_INTERVAL: int = 5    # ticks between visible-layer recomputes (6 Hz)
const MAX_PLAYERS: int = 9        # player ids 1..8 (index 0 unused)

var width: int = 0
var height: int = 0
var elevation: PackedInt32Array = PackedInt32Array()

# Flat layers: index = (player_id * height + cy) * width + cx.
var visible_flat: PackedByteArray = PackedByteArray()
var explored_flat: PackedByteArray = PackedByteArray()

# Optional shroud regrowth: when enabled, explored cells that have not been
# visible for regrow_delay_ticks revert to unexplored.
var shroud_regrowth: bool = false
var regrow_delay_ticks: int = 1350
var last_seen_flat: PackedInt32Array = PackedInt32Array()

# Alliance table: player_id -> Array of allied player ids (mutual, excludes self).
var allies: Dictionary = {}

# Ghost memory: player_id -> { entity_id: { "template_id", "cx", "cy", "owner",
# "last_seen_tick" } }. Only enemy structures are remembered.
var ghosts: Dictionary = {}

# Incremented after every recompute so the presentation knows when to refresh.
var version: int = 0


func setup(map: MapData) -> void:
    width = map.width
    height = map.height
    elevation = map.elevation.duplicate()
    var total: int = MAX_PLAYERS * width * height
    visible_flat.resize(total)
    visible_flat.fill(0)
    explored_flat.resize(total)
    explored_flat.fill(0)
    last_seen_flat.resize(total)
    last_seen_flat.fill(0)
    allies.clear()
    ghosts.clear()
    version = 0


# Register a mutual alliance (shared vision) between two players.
func set_allies(a: int, b: int) -> void:
    if a == b or a <= 0 or b <= 0 or a >= MAX_PLAYERS or b >= MAX_PLAYERS:
        return
    if not allies.has(a):
        allies[a] = []
    if not allies.has(b):
        allies[b] = []
    if not (allies[a] as Array).has(b):
        (allies[a] as Array).append(b)
    if not (allies[b] as Array).has(a):
        (allies[b] as Array).append(a)


func update(sim) -> void:
    visible_flat.fill(0)
    for e in sim.entities:
        if not e.active:
            continue
        if e.owner_player <= 0 or e.owner_player >= MAX_PLAYERS:
            continue
        if e.template == null:
            continue
        _stamp(e)
    var total: int = visible_flat.size()
    for i in total:
        if visible_flat[i] != 0:
            last_seen_flat[i] = sim.tick_count
    if shroud_regrowth:
        for i2 in total:
            if explored_flat[i2] != 0 and visible_flat[i2] == 0 \
                    and sim.tick_count - last_seen_flat[i2] > regrow_delay_ticks:
                explored_flat[i2] = 0
    _update_ghosts(sim)
    version += 1


func is_visible(player_id: int, cx: int, cy: int) -> bool:
    if player_id <= 0 or player_id >= MAX_PLAYERS:
        return true
    if cx < 0 or cy < 0 or cx >= width or cy >= height:
        return false
    if visible_flat[(player_id * height + cy) * width + cx] != 0:
        return true
    for ally in allies.get(player_id, []):
        if visible_flat[(int(ally) * height + cy) * width + cx] != 0:
            return true
    return false


func is_explored(player_id: int, cx: int, cy: int) -> bool:
    if player_id <= 0 or player_id >= MAX_PLAYERS:
        return true
    if cx < 0 or cy < 0 or cx >= width or cy >= height:
        return false
    if explored_flat[(player_id * height + cy) * width + cx] != 0:
        return true
    for ally in allies.get(player_id, []):
        if explored_flat[(int(ally) * height + cy) * width + cx] != 0:
            return true
    return false


# Permanently reveal (mark explored) a circular area for one player — used by
# script REVEAL_AREA actions and the radar-scan special power. When a seen_tick
# is supplied the cells also count as freshly seen for shroud regrowth.
func reveal_circle(player_id: int, cx: int, cy: int, radius: int, seen_tick: int = -1) -> void:
    if player_id <= 0 or player_id >= MAX_PLAYERS:
        return
    var r2: int = radius * radius
    var layer_base: int = player_id * height
    for dy in range(-radius, radius + 1):
        var y: int = cy + dy
        if y < 0 or y >= height:
            continue
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy > r2:
                continue
            var x: int = cx + dx
            if x < 0 or x >= width:
                continue
            var idx_cell: int = (layer_base + y) * width + x
            explored_flat[idx_cell] = 1
            if seen_tick >= 0:
                last_seen_flat[idx_cell] = seen_tick
    version += 1


# ---- Ghost memory --------------------------------------------------------------

func is_ghost_known(player_id: int, entity_id: int) -> bool:
    return (ghosts.get(player_id, {}) as Dictionary).has(entity_id)


func get_ghosts(player_id: int) -> Dictionary:
    return ghosts.get(player_id, {})


# ---- State serialization (Part 16) ------------------------------------------------

func export_state(player_ids: Array) -> Dictionary:
    var layer_size: int = width * height
    var explored_out: Array = []
    var visible_out: Array = []
    var last_seen_out: Array = []
    for pid in player_ids:
        var p: int = int(pid)
        if p <= 0 or p >= MAX_PLAYERS:
            continue
        var base: int = p * layer_size
        explored_out.append([p, Marshalls.raw_to_base64(explored_flat.slice(base, base + layer_size))])
        visible_out.append([p, Marshalls.raw_to_base64(visible_flat.slice(base, base + layer_size))])
        last_seen_out.append([p, Marshalls.raw_to_base64(last_seen_flat.slice(base, base + layer_size).to_byte_array())])
    var ghosts_out: Dictionary = {}
    for viewer_key in ghosts.keys():
        var book: Dictionary = ghosts[viewer_key]
        var entries: Array = []
        for gid in book.keys():
            var g: Dictionary = book[gid]
            entries.append([int(gid), String(g["template_id"]), int(g["cx"]), int(g["cy"]),
                int(g["owner"]), int(g["last_seen_tick"])])
        ghosts_out[str(int(viewer_key))] = entries
    return {
        "explored": explored_out,
        "visible": visible_out,
        "last_seen": last_seen_out,
        "shroud_regrowth": shroud_regrowth,
        "regrow_delay": regrow_delay_ticks,
        "ghosts": ghosts_out,
    }


func import_state(data: Dictionary) -> void:
    var layer_size: int = width * height
    explored_flat.fill(0)
    visible_flat.fill(0)
    last_seen_flat.fill(0)
    shroud_regrowth = bool(data.get("shroud_regrowth", shroud_regrowth))
    regrow_delay_ticks = int(data.get("regrow_delay", regrow_delay_ticks))
    for entry in data.get("explored", []):
        if not (entry is Array) or entry.size() < 2:
            continue
        var p: int = int(entry[0])
        if p <= 0 or p >= MAX_PLAYERS:
            continue
        var bytes: PackedByteArray = Marshalls.base64_to_raw(String(entry[1]))
        if bytes.size() != layer_size:
            continue
        var base: int = p * layer_size
        for i in layer_size:
            explored_flat[base + i] = bytes[i]
    for entry2 in data.get("visible", []):
        if not (entry2 is Array) or entry2.size() < 2:
            continue
        var p2: int = int(entry2[0])
        if p2 <= 0 or p2 >= MAX_PLAYERS:
            continue
        var bytes2: PackedByteArray = Marshalls.base64_to_raw(String(entry2[1]))
        if bytes2.size() != layer_size:
            continue
        var base2: int = p2 * layer_size
        for i2 in layer_size:
            visible_flat[base2 + i2] = bytes2[i2]
    for entry3 in data.get("last_seen", []):
        if not (entry3 is Array) or entry3.size() < 2:
            continue
        var p3: int = int(entry3[0])
        if p3 <= 0 or p3 >= MAX_PLAYERS:
            continue
        var bytes3: PackedByteArray = Marshalls.base64_to_raw(String(entry3[1]))
        if bytes3.size() != layer_size * 4:
            continue
        var ints: PackedInt32Array = bytes3.to_int32_array()
        var base3: int = p3 * layer_size
        for i3 in layer_size:
            last_seen_flat[base3 + i3] = ints[i3]
    ghosts.clear()
    var ghosts_in = data.get("ghosts", {})
    if ghosts_in is Dictionary:
        for viewer_key in ghosts_in.keys():
            var viewer: int = int(String(viewer_key))
            var book: Dictionary = {}
            for g in ghosts_in[viewer_key]:
                if g is Array and g.size() >= 6:
                    book[int(g[0])] = {
                        "template_id": StringName(String(g[1])),
                        "cx": int(g[2]),
                        "cy": int(g[3]),
                        "owner": int(g[4]),
                        "last_seen_tick": int(g[5]),
                    }
            ghosts[viewer] = book
    version += 1


func _update_ghosts(sim) -> void:
    # Which players are actually present (own at least one entity or are registered)?
    var viewers: Dictionary = {}
    for i in sim.players.size():
        if sim.players[i] != null and i > 0 and i < MAX_PLAYERS:
            viewers[i] = true
    for e in sim.entities:
        if e.active and e.owner_player > 0 and e.owner_player < MAX_PLAYERS:
            viewers[e.owner_player] = true

    for viewer_key in viewers.keys():
        var viewer: int = int(viewer_key)
        if not ghosts.has(viewer):
            ghosts[viewer] = {}
        var book: Dictionary = ghosts[viewer]

        # Record every enemy structure currently visible to the viewer (or an ally).
        for e in sim.entities:
            if not e.active or e.template == null:
                continue
            if e.owner_player <= 0 or e.owner_player == viewer:
                continue
            if (allies.get(viewer, []) as Array).has(e.owner_player):
                continue
            if not String(e.template.id).begins_with("building_"):
                continue
            var cx: int = e.pos_x >> 16
            var cy: int = e.pos_y >> 16
            if is_visible(viewer, cx, cy):
                book[e.id] = {
                    "template_id": e.template.id,
                    "cx": cx,
                    "cy": cy,
                    "owner": e.owner_player,
                    "last_seen_tick": sim.tick_count,
                }

        # Forget ghosts whose cell the viewer can see again but where the
        # structure no longer stands.
        var stale: Array = []
        for gid_key in book.keys():
            var gid: int = int(gid_key)
            var g: Dictionary = book[gid_key]
            if not is_visible(viewer, int(g["cx"]), int(g["cy"])):
                continue
            var still_there: Entity = sim.find_entity(gid)
            if still_there == null or not still_there.active:
                stale.append(gid_key)
        for s in stale:
            book.erase(s)


# ---- Internals ---------------------------------------------------------------

func _stamp(e) -> void:
    var pid: int = e.owner_player
    var sight: int = 3
    if e.template.sight_range_cells > 0:
        sight = e.template.sight_range_cells
    var is_air: bool = e.template.is_aircraft

    var cx: int = e.pos_x >> 16
    var cy: int = e.pos_y >> 16
    if cx < 0: cx = 0
    if cy < 0: cy = 0
    if cx >= width: cx = width - 1
    if cy >= height: cy = height - 1

    var unit_elev: int = elevation[cy * width + cx]
    var r2: int = sight * sight
    var layer_base: int = pid * height

    for dy in range(-sight, sight + 1):
        var y: int = cy + dy
        if y < 0 or y >= height:
            continue
        for dx in range(-sight, sight + 1):
            var d2: int = dx * dx + dy * dy
            if d2 > r2:
                continue
            var x: int = cx + dx
            if x < 0 or x >= width:
                continue
            var cell: int = y * width + x
            if not is_air and d2 > 2 and elevation[cell] > unit_elev:
                continue
            var i: int = (layer_base + y) * width + x
            visible_flat[i] = 1
            explored_flat[i] = 1