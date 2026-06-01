# ProductionUpdate — a factory's unit-production queue.
#
# A factory (Barracks / War Factory / Airfield) has a list of unit_type ids it
# can produce (UnitTemplate.produces) and a FIFO queue. CMD_QUEUE_UNIT
# dispatches to queue_unit(); when the head of the queue completes, the sim
# enqueues a spawn (via SimulationServer.enqueue_spawn) just south-east of the
# factory.
#
# Production timing follows the balance model (05_Balance_Model.md §2.4):
#   * build_time_ticks = cost (TD's Time_To_Build shape at 30 Hz)
#   * progress is tracked in quarter-tick units; each tick the queue head
#     advances by Balance.production_rate(power_generated, power_drain):
#     4/tick at full power down to 1/tick (4x slower) when power-starved.
#
# Rally points (Part 10): completed units receive a move order to the rally
# location when one has been set via CMD_SET_RALLY.
#
# Determinism:
#   * Integer countdown only.
#   * FIFO order (no priority sorting).
#   * Spawn offset is a fixed integer (Fx.from_int(3), Fx.from_int(3)).

class_name ProductionUpdate
extends UpdateModule

const MAX_QUEUE: int = 6

# Each entry: { "unit_type": StringName, "remaining_quarters": int }
var queue: Array = []

# Rally point (Part 10): completed units receive a move order to this point.
var has_rally: bool = false
var rally_x: int = 0
var rally_y: int = 0


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func set_rally(x_fx: int, y_fx: int) -> void:
    has_rally = true
    rally_x = x_fx
    rally_y = y_fx


# Cancel the most recently queued unit and refund its full cost.
# Returns true if something was cancelled.
func cancel_last(sim, owner_id: int) -> bool:
    if queue.is_empty():
        return false
    var entry: Dictionary = queue.pop_back()
    var tmpl: UnitTemplate = Templates.get_template(entry.get("unit_type", &""))
    var player = sim.get_player(owner_id)
    if tmpl != null and player != null:
        player.credits += tmpl.cost
    return true


# Returns true if the unit was queued (credits deducted, queue appended);
# false if the unit isn't in the factory's produces list, the queue is full,
# the player can't afford it, or the unit's tech-level requirement isn't met.
func queue_unit(sim, owner_id: int, unit_type: StringName) -> bool:
    # Validate against this factory's produces list.
    var producer: Entity = sim.find_entity_owning_module(self)
    if producer != null and producer.template != null:
        if not producer.template.produces.has(unit_type):
            return false
    if queue.size() >= MAX_QUEUE:
        return false
    var tmpl: UnitTemplate = Templates.get_template(unit_type)
    if tmpl == null:
        return false
    var player = sim.get_player(owner_id)
    if player == null:
        return false
    if not Factions.can_build_unit(player, unit_type):
        return false
    if tmpl.tech_level_required > player.tech_level:
        return false
    if player.credits < tmpl.cost:
        return false
    player.credits -= tmpl.cost
    var build_ticks: int = tmpl.build_time_ticks
    if build_ticks <= 0:
        build_ticks = Balance.build_ticks_for_cost(tmpl.cost)
    queue.append({
        "unit_type": unit_type,
        "remaining_quarters": build_ticks * Balance.PRODUCTION_FULL_RATE,
    })
    return true


func tick(entity: Entity, sim) -> void:
    if queue.is_empty():
        return

    # Power-scaled progress rate for this factory's owner.
    var rate: int = Balance.PRODUCTION_FULL_RATE
    var player = sim.get_player(entity.owner_player)
    if player != null:
        rate = Balance.production_rate(player.power_generated, player.power_drain)

    # Multi-factory acceleration: every additional factory of the same kind
    # the player owns adds one progress unit per tick, capped at +2.
    if entity.template != null:
        var same_kind: int = 0
        for e in sim.entities:
            if e.active and e.owner_player == entity.owner_player and e.template != null \
                    and e.template.id == entity.template.id:
                same_kind += 1
        var bonus: int = same_kind - 1
        if bonus > 2:
            bonus = 2
        if bonus > 0:
            rate += bonus

    var head: Dictionary = queue[0]
    head["remaining_quarters"] = int(head["remaining_quarters"]) - rate
    if head["remaining_quarters"] <= 0:
        var unit_type: StringName = head["unit_type"]
        var tmpl: UnitTemplate = Templates.get_template(unit_type)
        if tmpl != null:
            # Spawn just south-east of the factory's logical position.
            var spawn_x: int = entity.pos_x + Fx.from_int(3)
            var spawn_y: int = entity.pos_y + Fx.from_int(3)
            if tmpl.is_naval and sim.naval_path_grid != null:
                var water: Array = sim.naval_path_grid.nearest_passable_cell(
                    spawn_x >> 16, spawn_y >> 16, 8)
                if not water.is_empty():
                    spawn_x = MapData.cell_to_fx(water[0])
                    spawn_y = MapData.cell_to_fx(water[1])
            if has_rally:
                sim.enqueue_spawn(tmpl, spawn_x, spawn_y, entity.owner_player, rally_x, rally_y)
            else:
                sim.enqueue_spawn(tmpl, spawn_x, spawn_y, entity.owner_player)
            if player != null:
                player.units_built += 1
            sim.frame_events.append({
                "type": SimulationServer.EVENT_UNIT_READY,
                "x": spawn_x,
                "y": spawn_y,
                "template": unit_type,
                "owner": entity.owner_player,
            })
        queue.pop_front()