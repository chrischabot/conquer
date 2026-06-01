# ConstructionUpdate — the Construction Yard's structure-build slot (Part 11).
#
# Westwood sidebar model: the player queues ONE structure at a time; it builds
# over time (cost paid up front, progress power-scaled exactly like unit
# production), then waits in `ready_type` until a CMD_PLACE_BUILDING places it
# on the map. Cancelling an in-progress or ready structure refunds the full
# cost (nothing has been placed yet; selling placed buildings at 50% is a
# separate, later feature).
#
# Determinism: integer counters only; all validation happens inside the sim's
# command execution.

class_name ConstructionUpdate
extends UpdateModule

var current_type: StringName = &""
var remaining_quarters: int = 0
var total_quarters: int = 1
var ready_type: StringName = &""


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func is_busy() -> bool:
    return current_type != &"" or ready_type != &""


# 0..100 progress of the current build (100 when ready).
func progress_percent() -> int:
    if ready_type != &"":
        return 100
    if current_type == &"" or total_quarters <= 0:
        return 0
    var done: int = total_quarters - remaining_quarters
    if done < 0:
        done = 0
    return (done * 100) / total_quarters


# Queue a structure for construction. Returns true if accepted (credits
# deducted); false if the yard is busy, the type isn't buildable here, the
# tech requirement isn't met, or the player can't afford it.
func queue_building(sim, owner_id: int, building_type: StringName) -> bool:
    if is_busy():
        return false
    var yard: Entity = sim.find_entity_owning_module(self)
    if yard != null and yard.template != null:
        if not yard.template.produces.has(building_type):
            return false
    var tmpl: UnitTemplate = Templates.get_template(building_type)
    if tmpl == null:
        return false
    var player = sim.get_player(owner_id)
    if player == null:
        return false
    if not Factions.can_build_structure(player, building_type):
        return false
    if tmpl.tech_level_required > player.tech_level:
        return false
    if player.credits < tmpl.cost:
        return false
    player.credits -= tmpl.cost
    var build_ticks: int = tmpl.build_time_ticks
    if build_ticks <= 0:
        build_ticks = Balance.build_ticks_for_cost(tmpl.cost)
    current_type = building_type
    total_quarters = build_ticks * Balance.PRODUCTION_FULL_RATE
    remaining_quarters = total_quarters
    return true


# Cancel the in-progress or ready structure and refund its full cost.
func cancel(sim, owner_id: int) -> void:
    var refund_type: StringName = current_type if current_type != &"" else ready_type
    if refund_type == &"":
        return
    var tmpl: UnitTemplate = Templates.get_template(refund_type)
    var player = sim.get_player(owner_id)
    if tmpl != null and player != null:
        player.credits += tmpl.cost
    current_type = &""
    ready_type = &""
    remaining_quarters = 0
    total_quarters = 1


func tick(entity: Entity, sim) -> void:
    if current_type == &"":
        return
    var rate: int = Balance.PRODUCTION_FULL_RATE
    var player = sim.get_player(entity.owner_player)
    if player != null:
        rate = Balance.production_rate(player.power_generated, player.power_drain)
    remaining_quarters -= rate
    if remaining_quarters <= 0:
        remaining_quarters = 0
        ready_type = current_type
        current_type = &""
        sim.frame_events.append({
            "type": SimulationServer.EVENT_BUILDING_READY,
            "x": entity.pos_x,
            "y": entity.pos_y,
            "template": ready_type,
            "owner": entity.owner_player,
        })