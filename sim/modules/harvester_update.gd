# HarvesterUpdate — classic C&C harvester state machine.
#
# State transitions:
#   IDLE                  -> finds nearest non-empty resource field, paths to it
#   TRAVEL_TO_FIELD       -> when has_target clears (arrival), enter GATHERING
#   GATHERING             -> gathers one bail (Balance.BAIL_VALUE_CREDITS) every
#                            Balance.GATHER_TICKS_PER_BAIL ticks until the load
#                            reaches Balance.HARVESTER_FULL_LOAD or the field
#                            runs dry, then heads to the nearest refinery
#   TRAVEL_TO_REFINERY    -> when has_target clears, enter DELIVERING
#   DELIVERING            -> after Balance.UNLOAD_TICKS, deposit carrying credits
#
# Economics follow 05_Balance_Model.md §2.5 (TD bail value 25, RA BailCount 28
# -> 700-credit full load; ~9.3 s of gathering plus travel and a 2 s unload).
#
# Determinism: integer state and tick counters; field/refinery selection breaks
# ties by lowest entity id.

class_name HarvesterUpdate
extends UpdateModule

const STATE_IDLE: int                = 0
const STATE_TRAVEL_TO_FIELD: int     = 1
const STATE_GATHERING: int           = 2
const STATE_TRAVEL_TO_REFINERY: int  = 3
const STATE_DELIVERING: int          = 4

const THREAT_SCAN_INTERVAL: int = 15
const THREAT_RADIUS_CELLS: int = 4

var state: int = STATE_IDLE
var target_field_id: int = -1
var target_refinery_id: int = -1
var bail_timer: int = 0
var unload_timer: int = 0
var carrying: int = 0


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


# Player-directed field assignment (CMD_ASSIGN_HARVEST): head to the chosen
# resource field and gather there, overriding the automatic nearest-field pick.
func assign_field(sim, entity: Entity, field_id: int) -> void:
    if int(sim.resource_fields.get(field_id, 0)) <= 0:
        return
    var field = sim.find_entity(field_id)
    if field == null or not field.active:
        return
    target_field_id = field_id
    entity.target_x = field.pos_x
    entity.target_y = field.pos_y
    entity.has_target = true
    entity.order_type = Entity.ORDER_MOVE
    entity.order_x = field.pos_x
    entity.order_y = field.pos_y
    state = STATE_TRAVEL_TO_FIELD


func tick(entity: Entity, sim) -> void:
    if (state == STATE_TRAVEL_TO_FIELD or state == STATE_GATHERING) \
            and ((sim.tick_count + entity.id) % THREAT_SCAN_INTERVAL) == 0:
        if _threat_nearby(entity, sim):
            _head_to_refinery(entity, sim)
            return
    match state:
        STATE_IDLE:
            target_field_id = _find_nearest_field(entity, sim)
            if target_field_id >= 0:
                var field = sim.find_entity(target_field_id)
                if field != null:
                    entity.target_x = field.pos_x
                    entity.target_y = field.pos_y
                    entity.has_target = true
                    state = STATE_TRAVEL_TO_FIELD
        STATE_TRAVEL_TO_FIELD:
            if not entity.has_target:
                state = STATE_GATHERING
                bail_timer = Balance.GATHER_TICKS_PER_BAIL
        STATE_GATHERING:
            var available: int = int(sim.resource_fields.get(target_field_id, 0))
            if available <= 0:
                # Field ran dry mid-gather: deliver what we have, or look again.
                _cull_field_if_empty(sim, target_field_id)
                if carrying > 0:
                    _head_to_refinery(entity, sim)
                else:
                    state = STATE_IDLE
                return
            bail_timer -= 1
            if bail_timer <= 0:
                bail_timer = Balance.GATHER_TICKS_PER_BAIL
                var bail: int = Balance.BAIL_VALUE_CREDITS
                if bail > available:
                    bail = available
                var space: int = Balance.HARVESTER_FULL_LOAD - carrying
                if bail > space:
                    bail = space
                sim.resource_fields[target_field_id] = available - bail
                carrying += bail
                if int(sim.resource_fields[target_field_id]) <= 0:
                    sim.resource_fields[target_field_id] = 0
                    _cull_field_if_empty(sim, target_field_id)
                if carrying >= Balance.HARVESTER_FULL_LOAD:
                    _head_to_refinery(entity, sim)
        STATE_TRAVEL_TO_REFINERY:
            if not entity.has_target:
                state = STATE_DELIVERING
                unload_timer = Balance.UNLOAD_TICKS
        STATE_DELIVERING:
            unload_timer -= 1
            if unload_timer <= 0:
                var player = sim.get_player(entity.owner_player)
                if player != null:
                    var deposit: int = (carrying * player.income_bonus_fx) >> Fx.SHIFT
                    if player.credit_capacity > 0:
                        var space: int = player.credit_capacity - player.credits
                        if space < 0:
                            space = 0
                        if deposit > space:
                            deposit = space
                    player.credits += deposit
                    player.credits_harvested += deposit
                carrying = 0
                state = STATE_IDLE


# ---- Internal helpers --------------------------------------------------------

func _threat_nearby(entity: Entity, sim) -> bool:
    var radius_fx: int = Fx.from_int(THREAT_RADIUS_CELLS)
    for e in sim.entities:
        if not e.active or e.template == null:
            continue
        if e.owner_player <= 0 or e.owner_player == entity.owner_player:
            continue
        if sim.is_ally(entity.owner_player, e.owner_player):
            continue
        if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
            continue
        if e.template.primary_weapon == null or e.template.primary_weapon.primary_damage <= 0:
            continue
        var dx: int = e.pos_x - entity.pos_x
        var dy: int = e.pos_y - entity.pos_y
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx <= radius_fx and dy <= radius_fx:
            return true
    return false


func _head_to_refinery(entity: Entity, sim) -> void:
    target_refinery_id = _find_nearest_refinery(entity, sim)
    if target_refinery_id < 0:
        # No refinery left: hold the load and go idle (it will retry next cycle).
        state = STATE_IDLE
        return
    var refinery = sim.find_entity(target_refinery_id)
    if refinery != null:
        entity.target_x = refinery.pos_x
        entity.target_y = refinery.pos_y
        entity.has_target = true
    state = STATE_TRAVEL_TO_REFINERY


func _cull_field_if_empty(sim, field_id: int) -> void:
    if int(sim.resource_fields.get(field_id, 0)) > 0:
        return
    var field = sim.find_entity(field_id)
    if field != null:
        field.active = false


# Find the closest resource field still holding credits (ties broken by lowest id).
func _find_nearest_field(entity: Entity, sim) -> int:
    var best_id: int = -1
    var best_dsq: int = -1
    for fid_key in sim.resource_fields.keys():
        var fid: int = int(fid_key)
        if int(sim.resource_fields[fid]) <= 0:
            continue
        var field = sim.find_entity(fid)
        if field == null or not field.active:
            continue
        var dx: int = field.pos_x - entity.pos_x
        var dy: int = field.pos_y - entity.pos_y
        var dsq: int = dx * dx + dy * dy
        if best_id < 0 or dsq < best_dsq or (dsq == best_dsq and fid < best_id):
            best_id = fid
            best_dsq = dsq
    return best_id


# Find the closest friendly refinery (ties broken by lowest id).
func _find_nearest_refinery(entity: Entity, sim) -> int:
    var best_id: int = -1
    var best_dsq: int = -1
    for e in sim.entities:
        if not e.active:
            continue
        if e.owner_player != entity.owner_player:
            continue
        if e.template == null:
            continue
        if e.template.id != &"building_refinery":
            continue
        var dx: int = e.pos_x - entity.pos_x
        var dy: int = e.pos_y - entity.pos_y
        var dsq: int = dx * dx + dy * dy
        if best_id < 0 or dsq < best_dsq or (dsq == best_dsq and e.id < best_id):
            best_id = e.id
            best_dsq = dsq
    return best_id