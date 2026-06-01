# AIUpdate — the per-unit order/mission state machine (Part 10 + follow-ups).
#
# Orders:
#   ORDER_NONE        : idle. Aggressive units guard: they pursue enemies seen
#                       within sight range, staying within a leash of their
#                       guard anchor, and walk back afterwards. Hold-position
#                       and hold-fire units stay put.
#   ORDER_MOVE        : head to the destination (combat fires opportunistically).
#   ORDER_ATTACK_MOVE : head to the destination, but stand and fight whenever
#                       the unit's combat module has a live target; resume when
#                       the engagement ends; the order completes on arrival.
#   ORDER_PATROL      : attack-move semantics that bounce between the issue
#                       point and the patrol target indefinitely.
#
# Completed orders promote the next entry from the entity's shift-queued
# order_queue (waypoint chains).
#
# Determinism: integer math; the idle guard scan runs on a fixed per-entity
# stagger ((tick + id) % GUARD_SCAN_INTERVAL) and iterates entities in spawn
# order with deterministic tie-breaks.

class_name AIUpdate
extends UpdateModule

const STATE_IDLE: int = 0
const STATE_MOVE: int = 1
const STATE_ENGAGED: int = 2

const GUARD_SCAN_INTERVAL: int = 15
const PURSUIT_LEASH_CELLS: int = 8
const ANCHOR_RETURN_TOLERANCE_FX: int = 65536   # 1 cell

var state: int = STATE_IDLE


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func tick(entity: Entity, sim) -> void:
    match entity.order_type:
        Entity.ORDER_ATTACK_MOVE:
            _tick_attack_move(entity, sim, false)
        Entity.ORDER_PATROL:
            _tick_attack_move(entity, sim, true)
        Entity.ORDER_MOVE:
            if entity.has_target:
                state = STATE_MOVE
            else:
                _complete_order(entity, sim)
        _:
            _tick_idle(entity, sim)


# ---- Attack-move / patrol ------------------------------------------------------

func _tick_attack_move(entity: Entity, sim, is_patrol: bool) -> void:
    var engaged: bool = entity.combat != null and entity.combat.target_id >= 0
    if engaged:
        # Stand and fight: suspend movement while the combat module has a target.
        if entity.has_target:
            entity.has_target = false
        state = STATE_ENGAGED
        return
    if not entity.has_target:
        if entity.pos_x == entity.order_x and entity.pos_y == entity.order_y:
            if is_patrol:
                # Bounce: head back to the other patrol endpoint.
                var back_x: int = entity.patrol_return_x
                var back_y: int = entity.patrol_return_y
                entity.patrol_return_x = entity.order_x
                entity.patrol_return_y = entity.order_y
                entity.order_x = back_x
                entity.order_y = back_y
                entity.target_x = back_x
                entity.target_y = back_y
                entity.has_target = true
                state = STATE_MOVE
                return
            _complete_order(entity, sim)
            return
        # Resume toward the strategic destination.
        entity.target_x = entity.order_x
        entity.target_y = entity.order_y
        entity.has_target = true
    state = STATE_MOVE


# ---- Idle guard behaviour --------------------------------------------------------

func _tick_idle(entity: Entity, sim) -> void:
    # Bookkeeping for plain moves that just finished outside the order machine.
    if entity.has_target:
        state = STATE_MOVE
        return
    state = STATE_IDLE

    # Only mobile combat units guard; buildings and unarmed units stay passive.
    if entity.combat == null or entity.locomotor == null or entity.template == null:
        return
    if entity.template.locomotor_speed_fx <= 0:
        return

    if not entity.has_anchor:
        entity.anchor_x = entity.pos_x
        entity.anchor_y = entity.pos_y
        entity.has_anchor = true

    # An aircraft that is out of ammo is flying home to rearm — the combat
    # module owns its movement until the magazine is refilled.
    if entity.combat.rearming:
        return

    if entity.stance != Entity.STANCE_AGGRESSIVE:
        return
    if sim == null:
        return
    if ((sim.tick_count + entity.id) % GUARD_SCAN_INTERVAL) != 0:
        return

    # If the combat module is already firing at something in range, hold still.
    if entity.combat.target_id >= 0:
        return

    var prey: Entity = _nearest_visible_enemy(entity, sim)
    if prey != null:
        # Pursue only while the prey stays within the leash of the anchor.
        var leash_fx: int = Fx.from_int(PURSUIT_LEASH_CELLS)
        var dx: int = prey.pos_x - entity.anchor_x
        var dy: int = prey.pos_y - entity.anchor_y
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx <= leash_fx and dy <= leash_fx:
            entity.target_x = prey.pos_x
            entity.target_y = prey.pos_y
            entity.has_target = true
            state = STATE_MOVE
            return

    # Nothing to fight: walk back to the guard anchor if we wandered off.
    var ax: int = entity.anchor_x - entity.pos_x
    var ay: int = entity.anchor_y - entity.pos_y
    if ax < 0: ax = -ax
    if ay < 0: ay = -ay
    if ax > ANCHOR_RETURN_TOLERANCE_FX or ay > ANCHOR_RETURN_TOLERANCE_FX:
        entity.target_x = entity.anchor_x
        entity.target_y = entity.anchor_y
        entity.has_target = true
        state = STATE_MOVE


# Nearest hostile the unit's weapon could engage, within sight range.
func _nearest_visible_enemy(entity: Entity, sim) -> Entity:
    var weapon: WeaponDef = entity.combat.weapon
    if weapon == null or weapon.primary_damage <= 0:
        return null
    var sight_fx: int = Fx.from_int(entity.template.sight_range_cells if entity.template.sight_range_cells > 0 else 4)
    var sight_sq: int = sight_fx * sight_fx
    var best: Entity = null
    var best_dsq: int = 0
    for t in sim.entities:
        if not t.active or t == entity or t.template == null:
            continue
        if t.owner_player <= 0 or t.owner_player == entity.owner_player:
            continue
        if sim.is_ally(entity.owner_player, t.owner_player):
            continue
        if t.template.id == &"resource_field":
            continue
        var t_is_air: bool = t.template.is_aircraft
        if t_is_air and not weapon.targets_air:
            continue
        if not t_is_air and not weapon.targets_ground:
            continue
        if not sim.is_detected(t, entity.owner_player):
            continue
        if sim.vision != null and not sim.vision.is_visible(entity.owner_player, t.pos_x >> 16, t.pos_y >> 16):
            continue
        var dx: int = t.pos_x - entity.pos_x
        var dy: int = t.pos_y - entity.pos_y
        var dsq: int = dx * dx + dy * dy
        if dsq > sight_sq:
            continue
        if best == null or dsq < best_dsq:
            best = t
            best_dsq = dsq
    return best


# ---- Order completion / queued waypoints ------------------------------------------

func _complete_order(entity: Entity, sim) -> void:
    if entity.order_queue.is_empty():
        entity.order_type = Entity.ORDER_NONE
        state = STATE_IDLE
        return
    var next_order: Dictionary = entity.order_queue.pop_front()
    if sim != null:
        sim.apply_order(entity, int(next_order["type"]), int(next_order["x"]), int(next_order["y"]))
    state = STATE_MOVE