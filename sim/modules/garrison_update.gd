# GarrisonUpdate — garrisonable neutral structures (Part 20).
#
# Model (Generals/RA2 garrison reduced to the essentials): infantry ordered to
# garrison chase the structure and are absorbed into an occupant manifest
# (template, health, experience, rank preserved). The first occupant gives the
# garrisoning player control of the structure; emptying it returns the
# structure to neutral. While occupied the structure fires rifle volleys at
# the nearest valid enemy (damage scales with the occupant count). Destroying
# the structure kills everyone inside.
#
# Determinism: integer math, fixed iteration order, no RNG.

class_name GarrisonUpdate
extends UpdateModule

const LOAD_RANGE_CELLS: int = 2
const BOARD_SCAN_INTERVAL: int = 5
const FIRE_INTERVAL: int = 30
const FIRE_RANGE_CELLS: int = 5
const DAMAGE_PER_OCCUPANT: int = 12

# [{ "template_id": StringName, "health": int, "experience": int, "rank": int }]
var occupants: Array = []
# Entity ids ordered to garrison (they chase the structure until absorbed).
var boarding_ids: Array = []
var reload_timer: int = 0


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func occupant_count() -> int:
    return occupants.size()


func capacity(entity: Entity) -> int:
    if entity != null and entity.template != null and entity.template.garrison_capacity > 0:
        return entity.template.garrison_capacity
    return 4


# Order a set of infantry to garrison this structure (CMD_GARRISON handler).
# Only infantry may garrison; an occupied structure only accepts units of the
# controlling player; a neutral structure accepts any single player's squad.
func request_garrison(sim, structure: Entity, ids: Array) -> void:
    if structure == null or structure.template == null or structure.template.garrison_capacity <= 0:
        return
    for id in ids:
        var e: Entity = sim.find_entity(int(id))
        if e == null or not e.active or e.template == null:
            continue
        if e.template.armor_class != ArmorClass.INFANTRY:
            continue
        if structure.owner_player != 0 and structure.owner_player != e.owner_player:
            continue
        if not boarding_ids.has(int(id)):
            boarding_ids.append(int(id))
        sim.apply_order(e, Entity.ORDER_MOVE, structure.pos_x, structure.pos_y)


# Release every occupant on passable cells around the structure (CMD_UNGARRISON).
func ungarrison(sim, structure: Entity) -> void:
    if occupants.is_empty():
        boarding_ids.clear()
        return
    var offsets: Array = [[2, 0], [-2, 0], [0, 2], [0, -2], [2, 2], [-2, 2], [2, -2], [-2, -2], [3, 0], [-3, 0]]
    var slot: int = 0
    for entry in occupants:
        var tmpl: UnitTemplate = Templates.get_template(entry.get("template_id", &""))
        if tmpl == null:
            continue
        var spawn_x: int = structure.pos_x
        var spawn_y: int = structure.pos_y
        while slot < offsets.size():
            var ox: int = structure.pos_x + Fx.from_int(int(offsets[slot][0]))
            var oy: int = structure.pos_y + Fx.from_int(int(offsets[slot][1]))
            slot += 1
            if sim.path_grid == null or sim.path_grid.is_passable_cell(ox >> 16, oy >> 16):
                spawn_x = ox
                spawn_y = oy
                break
        var e: Entity = sim.spawn(tmpl, spawn_x, spawn_y, structure.owner_player)
        e.health = mini(int(entry.get("health", tmpl.max_health)), tmpl.max_health)
        e.experience = int(entry.get("experience", 0))
        e.rank = int(entry.get("rank", 0))
    occupants.clear()
    boarding_ids.clear()
    structure.owner_player = 0


func tick(entity: Entity, sim) -> void:
    if reload_timer > 0:
        reload_timer -= 1
    _process_boarding(entity, sim)
    if not occupants.is_empty():
        _process_fire(entity, sim)


# ---- Boarding -----------------------------------------------------------------

func _process_boarding(entity: Entity, sim) -> void:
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
        if entity.owner_player != 0 and entity.owner_player != e.owner_player:
            continue
        if occupants.size() >= capacity(entity):
            still_boarding.append(int(id))
            continue
        var dx: int = e.pos_x - entity.pos_x
        var dy: int = e.pos_y - entity.pos_y
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx <= range_fx and dy <= range_fx:
            occupants.append({
                "template_id": e.template.id,
                "health": e.health,
                "experience": e.experience,
                "rank": e.rank,
            })
            sim.silent_removals[e.id] = true
            e.active = false
            # First occupant takes control of the structure.
            if entity.owner_player == 0:
                entity.owner_player = e.owner_player
            continue
        if not e.has_target or e.order_type != Entity.ORDER_MOVE:
            sim.apply_order(e, Entity.ORDER_MOVE, entity.pos_x, entity.pos_y)
        else:
            e.target_x = entity.pos_x
            e.target_y = entity.pos_y
        still_boarding.append(int(id))
    boarding_ids = still_boarding


# ---- Garrison fire --------------------------------------------------------------

func _process_fire(entity: Entity, sim) -> void:
    if entity.owner_player <= 0 or reload_timer > 0:
        return
    var range_fx: int = Fx.from_int(FIRE_RANGE_CELLS)
    var range_sq: int = range_fx * range_fx
    var target: Entity = null
    var best_dsq: int = 0
    for t in sim.entities:
        if not t.active or t == entity or t.template == null:
            continue
        if t.owner_player <= 0 or t.owner_player == entity.owner_player:
            continue
        if sim.is_ally(entity.owner_player, t.owner_player):
            continue
        if t.template.is_aircraft:
            continue
        if t.template.id == &"resource_field" or t.template.id == &"crate":
            continue
        if not sim.is_detected(t, entity.owner_player):
            continue
        if sim.vision != null and not sim.vision.is_visible(entity.owner_player, t.pos_x >> 16, t.pos_y >> 16):
            continue
        if not sim.has_line_of_fire(entity, t):
            continue
        var dx: int = t.pos_x - entity.pos_x
        var dy: int = t.pos_y - entity.pos_y
        var dsq: int = dx * dx + dy * dy
        if dsq > range_sq:
            continue
        if target == null or dsq < best_dsq:
            target = t
            best_dsq = dsq
    if target == null:
        return
    reload_timer = FIRE_INTERVAL

    var attacker_player = sim.get_player(entity.owner_player)
    var defender_player = sim.get_player(target.owner_player)
    var attacker_bonus: int = attacker_player.damage_bonus_fx if attacker_player != null else Fx.ONE
    var defender_bonus: int = defender_player.armor_bonus_fx if defender_player != null else Fx.ONE
    var raw: int = DAMAGE_PER_OCCUPANT * occupants.size()
    var armor_class: int = target.template.armor_class if target.template != null else 0
    var dmg: int = Balance.modify_damage(raw, DamageType.DEFAULT, armor_class, attacker_bonus, defender_bonus)
    if target.shield_until_tick > sim.tick_count:
        dmg = dmg >> 1
        if dmg < 1:
            dmg = 1

    sim.frame_events.append({
        "type": SimulationServer.EVENT_FIRE,
        "x": entity.pos_x, "y": entity.pos_y,
        "tx": target.pos_x, "ty": target.pos_y,
        "weapon": &"garrison_fire", "damage_type": DamageType.DEFAULT,
        "attacker_id": entity.id, "air": false,
    })
    target.health -= dmg
    sim.frame_events.append({
        "type": SimulationServer.EVENT_IMPACT,
        "x": target.pos_x, "y": target.pos_y, "splash": 0, "damage_type": DamageType.DEFAULT,
    })
    if target.health <= 0:
        target.health = 0
        target.active = false
        if attacker_player != null:
            attacker_player.kills += 1
        if defender_player != null:
            defender_player.losses += 1