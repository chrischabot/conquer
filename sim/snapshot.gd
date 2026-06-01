# Snapshot — read-only per-tick projection of simulation state for the
# presentation layer.
#
# Discipline: the presentation may READ a snapshot but never write back into the
# sim through it. Snapshots are recreated each tick (not mutated in place).

class_name Snapshot
extends RefCounted

var tick: int = 0
# Each entry: { id, pos_x, pos_y, facing16, health, alive }
var entities: Array[Dictionary] = []


func _init(tick_in: int = 0, entities_in: Array[Dictionary] = []) -> void:
    tick = tick_in
    entities = entities_in