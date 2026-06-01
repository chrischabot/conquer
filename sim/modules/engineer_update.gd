# EngineerUpdate — the classic C&C engineer capture role (Part 17 backlog).
#
# Every CAPTURE_SCAN_INTERVAL ticks the engineer looks for an enemy structure
# whose footprint it is standing next to (within CAPTURE_RANGE_CELLS of the
# structure centre, scaled by its footprint). The first such structure (lowest
# entity id) is captured: its owner flips to the engineer's player, any
# production / construction / research queues are cleared (no refunds — the
# previous owner paid for them), paid repair stops, and the engineer is
# consumed, exactly like TD's MISSION_CAPTURE.
#
# Determinism: integer math, fixed iteration order, no RNG.

class_name EngineerUpdate
extends UpdateModule

const CAPTURE_SCAN_INTERVAL: int = 10
const CAPTURE_RANGE_CELLS: int = 1


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func tick(entity: Entity, sim) -> void:
    if ((sim.tick_count + entity.id) % CAPTURE_SCAN_INTERVAL) != 0:
        return
    for b in sim.entities:
        if not b.active or b.template == null:
            continue
        if b.owner_player <= 0 or b.owner_player == entity.owner_player:
            continue
        if sim.is_ally(entity.owner_player, b.owner_player):
            continue
        if not String(b.template.id).begins_with("building_"):
            continue
        var size: int = b.template.footprint if b.template.footprint > 0 else 2
        var reach_fx: int = Fx.from_int(CAPTURE_RANGE_CELLS) + (size * Fx.ONE) / 2
        var dx: int = b.pos_x - entity.pos_x
        var dy: int = b.pos_y - entity.pos_y
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx > reach_fx or dy > reach_fx:
            continue
        _capture(entity, sim, b)
        return


func _capture(entity: Entity, sim, building: Entity) -> void:
    building.owner_player = entity.owner_player
    building.repairing = false
    # The new owner does not inherit the old owner's queued work.
    for m in building.all_modules:
        if m is ProductionUpdate:
            m.queue.clear()
        elif m is ConstructionUpdate:
            m.current_type = &""
            m.ready_type = &""
            m.remaining_quarters = 0
            m.total_quarters = 1
        elif m is ResearchUpdate:
            m.queue.clear()
    var p: Player = sim.get_player(entity.owner_player)
    if p != null:
        p.structures_built += 1
    # The engineer is consumed by the capture.
    entity.active = false
    entity.health = 0