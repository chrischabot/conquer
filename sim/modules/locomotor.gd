# LocomotorUpdate — fixed-point movement toward (target_x, target_y).
#
# Two modes:
#   * Path-following (sim.pathfinder present and the unit is not an aircraft):
#     a new/changed target triggers a Pathfinder request; the unit waits for
#     the budgeted result, then follows the waypoint list. When the final
#     waypoint is reached the order completes (has_target clears) even if the
#     goal was clamped to the nearest reachable cell. A failed search degrades
#     to the straight line so units never deadlock.
#   * Legacy straight line (no pathfinder — the Phase 0/combat test scenarios —
#     or aircraft, which ignore ground passability): byte-identical to the
#     original Phase 0 behaviour, preserving CRC=0xAF506D26.
#
# Player speed bonuses (upgrades) apply in both modes.

class_name LocomotorUpdate
extends UpdateModule

const NO_TARGET: int = -(1 << 60)

var speed_fx: int = 4096
var is_aircraft: bool = false
var is_naval: bool = false

# Path-following state.
var path: Array = []                 # remaining waypoints [[x_fx, y_fx], ...]
var path_target_x: int = NO_TARGET   # the target the current path/request is for
var path_target_y: int = NO_TARGET
var waiting_for_path: bool = false

var flow_field = null


func set_flow_field(ff) -> void:
    flow_field = ff
    path.clear()
    waiting_for_path = false
    path_target_x = NO_TARGET
    path_target_y = NO_TARGET


func invalidate_path() -> void:
    path.clear()
    waiting_for_path = false
    path_target_x = NO_TARGET
    path_target_y = NO_TARGET
    flow_field = null


func _init(params: Dictionary, entity: Entity) -> void:
    var fallback: int = 4096
    if entity != null and entity.template != null:
        fallback = entity.template.locomotor_speed_fx
        is_aircraft = entity.template.is_aircraft
        is_naval = entity.template.is_naval
    speed_fx = params.get("speed_fx", fallback)


func tick(entity: Entity, sim) -> void:
    if not entity.has_target:
        if waiting_for_path or not path.is_empty() or flow_field != null:
            _reset_path(entity, sim)
        return

    # Apply player speed-bonus multiplier if applicable.
    var effective_speed: int = speed_fx
    if sim != null and entity.owner_player > 0:
        var player = sim.get_player(entity.owner_player)
        if player != null and player.speed_bonus_fx != 65536:
            effective_speed = Fx.mul(speed_fx, player.speed_bonus_fx)

    var pf = null
    if sim != null and not is_aircraft:
        pf = sim.naval_pathfinder if is_naval else sim.pathfinder
    var use_pathfinder: bool = pf != null

    var following_field: bool = false
    var field_tx: int = 0
    var field_ty: int = 0
    if use_pathfinder and flow_field != null:
        var ccx: int = entity.pos_x >> 16
        var ccy: int = entity.pos_y >> 16
        var d: int = flow_field.dist_at(ccx, ccy)
        if d < 0:
            flow_field = null
        elif d <= FlowField.ARRIVE_DIST:
            flow_field = null
        else:
            var nxt: Array = flow_field.next_step_cell(ccx, ccy)
            if nxt.is_empty():
                flow_field = null
            else:
                following_field = true
                field_tx = MapData.cell_to_fx(nxt[0])
                field_ty = MapData.cell_to_fx(nxt[1])

    if use_pathfinder and not following_field:
        # New or changed target -> (re)request a path.
        if entity.target_x != path_target_x or entity.target_y != path_target_y:
            path_target_x = entity.target_x
            path_target_y = entity.target_y
            path.clear()
            waiting_for_path = true
            pf.request_path(
                entity.id, entity.pos_x, entity.pos_y, entity.target_x, entity.target_y)
        if waiting_for_path:
            if pf.has_result(entity.id):
                path = pf.take_result(entity.id)
                waiting_for_path = false
            else:
                return  # hold position until the budgeted search completes

    # Current movement goal: flow-field step, next waypoint, or the raw target.
    var tx: int = entity.target_x
    var ty: int = entity.target_y
    if following_field:
        tx = field_tx
        ty = field_ty
    elif not path.is_empty():
        tx = path[0][0]
        ty = path[0][1]

    var step: Array = Fx2.step_toward(entity.pos_x, entity.pos_y, tx, ty, effective_speed)
    entity.pos_x += step[0]
    entity.pos_y += step[1]
    if step[0] != 0 or step[1] != 0:
        entity.facing16 = _facing8(step[0], step[1])

    if entity.pos_x == tx and entity.pos_y == ty:
        if following_field:
            return  # reached the intermediate field cell; keep following next tick
        if not path.is_empty():
            path.pop_front()
            if path.is_empty():
                # Order complete (the final waypoint is the goal, possibly clamped).
                entity.has_target = false
                path_target_x = NO_TARGET
                path_target_y = NO_TARGET
        else:
            entity.has_target = false
            path_target_x = NO_TARGET
            path_target_y = NO_TARGET


func _reset_path(entity: Entity, sim) -> void:
    path.clear()
    waiting_for_path = false
    path_target_x = NO_TARGET
    path_target_y = NO_TARGET
    flow_field = null
    if sim != null:
        if is_naval:
            if sim.naval_pathfinder != null:
                sim.naval_pathfinder.cancel(entity.id)
        elif sim.pathfinder != null:
            sim.pathfinder.cancel(entity.id)


static func _facing8(dx: int, dy: int) -> int:
    var ax: int = absi(dx)
    var ay: int = absi(dy)
    var on_axis_y: bool = ay > ax * 2
    var on_axis_x: bool = ax > ay * 2
    if dy < 0 and on_axis_y: return 0
    if dy > 0 and on_axis_y: return 4
    if dx > 0 and on_axis_x: return 2
    if dx < 0 and on_axis_x: return 6
    if dx > 0 and dy < 0:    return 1
    if dx > 0 and dy > 0:    return 3
    if dx < 0 and dy > 0:    return 5
    return 7