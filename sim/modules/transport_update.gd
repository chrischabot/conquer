# TransportUpdate — infantry transport load/unload (Part 17 backlog).
#
# Model: passengers cease to exist as world entities while aboard. Boarding
# infantry are recorded in `boarding_ids` and chase the transport; when one
# gets within LOAD_RANGE_CELLS it is absorbed into the `manifest` (template,
# health, experience, rank preserved) and silently removed from the world.
# Unloading respawns every manifest entry on passable cells around the
# transport. If the transport dies, its passengers are lost with it — exactly
# like the classic C&C APC/Chinook.
#
# Determinism: integer math, fixed iteration order, no RNG.

class_name TransportUpdate
extends UpdateModule

const CAPACITY: int = 5
const LOAD_RANGE_CELLS: int = 2
const BOARD_SCAN_INTERVAL: int = 5

# [{ "template_id": StringName, "health": int, "experience": int, "rank": int }]
var manifest: Array = []
# Entity ids ordered to board (they chase the transport until absorbed).
var boarding_ids: Array = []


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func passenger_count() -> int:
    return manifest.size()


# Order a set of own infantry to board (called by the CMD_LOAD_TRANSPORT handler).
func request_load(sim, transport: Entity, ids: Array) -> void:
    for id in ids:
        var e: Entity = sim.find_entity(int(id))
        if e == null or not e.active or e.template == null:
            continue
        if e.owner_player != transport.owner_player:
            continue
        if e.template.armor_class != ArmorClass.INFANTRY:
            continue
        if not boarding_ids.has(int(id)):
            boarding_ids.append(int(id))
        sim.apply_order(e, Entity.ORDER_MOVE, transport.pos_x, transport.pos_y)


# Respawn every passenger on passable ground around the transport.
func unload(sim, transport: Entity) -> void:
    if manifest.is_empty():
        return
    var offsets: Array = [
        [1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, 1], [1, -1], [-1, -1],
        [2, 0], [-2, 0], [0, 2], [0, -2], [2, 1], [2, -1], [-2, 1], [-2, -1],
        [1, 2], [-1, 2], [1, -2], [-1, -2], [2, 2], [-2, 2], [2, -2], [-2, -2],
    ]
    var used: Dictionary = {}
    for entry in manifest:
        var tmpl: UnitTemplate = Templates.get_template(entry.get("template_id", &""))
        if tmpl == null:
            continue
        var spawn_x: int = transport.pos_x
        var spawn_y: int = transport.pos_y
        for off in offsets:
            var key: String = "%d_%d" % [int(off[0]), int(off[1])]
            if used.has(key):
                continue
            var ox: int = transport.pos_x + Fx.from_int(int(off[0]))
            var oy: int = transport.pos_y + Fx.from_int(int(off[1]))
            if sim.path_grid == null or sim.path_grid.is_passable_cell(ox >> 16, oy >> 16):
                spawn_x = ox
                spawn_y = oy
                used[key] = true
                break
        var e: Entity = sim.spawn(tmpl, spawn_x, spawn_y, transport.owner_player)
        e.health = mini(int(entry.get("health", tmpl.max_health)), tmpl.max_health)
        e.experience = int(entry.get("experience", 0))
        e.rank = int(entry.get("rank", 0))
    manifest.clear()
    boarding_ids.clear()


func tick(entity: Entity, sim) -> void:
    if boarding_ids.is_empty():
        return
    if ((sim.tick_count + entity.id) % BOARD_SCAN_INTERVAL) != 0:
        return
    var range_fx: int = Fx.from_int(LOAD_RANGE_CELLS)
    var still_boarding: Array = []
    for id in boarding_ids:
        var e: Entity = sim.find_entity(int(id))
        if e == null or not e.active or e.template == null:
            continue
        if manifest.size() >= CAPACITY:
            # Full: keep the order so the unit can board after an unload.
            still_boarding.append(int(id))
            continue
        var dx: int = e.pos_x - entity.pos_x
        var dy: int = e.pos_y - entity.pos_y
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx <= range_fx and dy <= range_fx:
            # Absorb the passenger (silently — no death effects).
            manifest.append({
                "template_id": e.template.id,
                "health": e.health,
                "experience": e.experience,
                "rank": e.rank,
            })
            sim.silent_removals[e.id] = true
            e.active = false
            continue
        # Keep chasing the transport's current position.
        if not e.has_target or e.order_type != Entity.ORDER_MOVE:
            sim.apply_order(e, Entity.ORDER_MOVE, entity.pos_x, entity.pos_y)
        else:
            e.target_x = entity.pos_x
            e.target_y = entity.pos_y
        still_boarding.append(int(id))
    boarding_ids = still_boarding