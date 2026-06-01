# HealerUpdate — the medic's combat role (Part 17 mechanics backlog).
#
# Every HEAL_INTERVAL ticks the healer restores HEAL_AMOUNT hit points to the
# most-damaged friendly infantry unit within HEAL_RANGE_CELLS (ties broken by
# lowest entity id). Healers never heal themselves, never heal vehicles or
# structures, and do nothing while the patient is already at full health.
#
# Determinism: integer math, fixed iteration order (sim entity order), a fixed
# per-entity stagger on the pulse, no RNG.

class_name HealerUpdate
extends UpdateModule

const HEAL_INTERVAL: int = 15        # one pulse every half second at 30 Hz
const HEAL_AMOUNT: int = 5
const HEAL_RANGE_CELLS: int = 3


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


func tick(entity: Entity, sim) -> void:
    if ((sim.tick_count + entity.id) % HEAL_INTERVAL) != 0:
        return
    var range_fx: int = Fx.from_int(HEAL_RANGE_CELLS)
    var range_sq: int = range_fx * range_fx
    var best: Entity = null
    var best_missing: int = 0
    for t in sim.entities:
        if not t.active or t == entity or t.template == null:
            continue
        if t.owner_player != entity.owner_player and not sim.is_ally(entity.owner_player, t.owner_player):
            continue
        if t.template.armor_class != ArmorClass.INFANTRY:
            continue
        if t.health >= t.template.max_health:
            continue
        var dx: int = t.pos_x - entity.pos_x
        var dy: int = t.pos_y - entity.pos_y
        if dx * dx + dy * dy > range_sq:
            continue
        var missing: int = t.template.max_health - t.health
        if best == null or missing > best_missing or (missing == best_missing and t.id < best.id):
            best = t
            best_missing = missing
    if best == null:
        return
    best.health += HEAL_AMOUNT
    if best.health > best.template.max_health:
        best.health = best.template.max_health