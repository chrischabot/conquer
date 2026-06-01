# AISquad — a runtime attack wave formed by AIPlayer (Part 12 §2.1).
#
# The squad keeps its member list pruned, re-issues the attack-move for any
# member that finished an engagement early (so waves push on instead of
# trickling to a halt), retreats to its rally-back point when losses exceed the
# retreat threshold, and reports DONE when all members are dead or idle in the
# target area. Data-driven TeamType compositions live in AIPersonality.

class_name AISquad
extends RefCounted

const STATE_ATTACKING: int = 0
const STATE_DONE: int = 1

const ARRIVE_CELLS: int = 6
# Retreat when the surviving share of the wave falls below this percentage.
const RETREAT_FRACTION_PCT: int = 35

var member_ids: Array = []
var initial_count: int = 0
var target_x: int = 0
var target_y: int = 0
var retreat_x: int = 0
var retreat_y: int = 0
var has_retreat_point: bool = false
var state: int = STATE_ATTACKING


func has_member(entity_id: int) -> bool:
    return member_ids.has(entity_id)


func tick(sim) -> void:
    if state == STATE_DONE:
        return
    var alive: Array = []
    var resend: Array = []
    var all_settled: bool = true
    for id in member_ids:
        var e = sim.find_entity(id)
        if e == null or not e.active:
            continue
        alive.append(id)
        var engaged: bool = e.combat != null and e.combat.target_id >= 0
        var idle: bool = e.order_type == Entity.ORDER_NONE and not engaged
        var dx: int = (e.pos_x - target_x) >> 16
        var dy: int = (e.pos_y - target_y) >> 16
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        var dist_cells: int = dx if dx > dy else dy
        if idle and dist_cells > ARRIVE_CELLS:
            resend.append(id)
            all_settled = false
        elif not idle:
            all_settled = false
    member_ids = alive
    if member_ids.is_empty():
        state = STATE_DONE
        return

    # Retreat threshold (Part 12 v1.1): a mauled wave pulls back to the base.
    if initial_count > 0 and member_ids.size() * 100 < initial_count * RETREAT_FRACTION_PCT:
        if has_retreat_point:
            sim.issue_group_order(member_ids, retreat_x, retreat_y, Entity.ORDER_MOVE, true)
        state = STATE_DONE
        return

    if not resend.is_empty():
        sim.issue_group_order(resend, target_x, target_y, Entity.ORDER_ATTACK_MOVE, true)
    elif all_settled:
        state = STATE_DONE