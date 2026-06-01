# UpdateModule — base for any module that participates in the per-tick loop.
#
# SAGE's `UpdateModule` derived from `BehaviorModule`. We collapse the two for
# Phase 0: anything that wants per-tick callbacks extends this; anything purely
# query-shaped (like BodyModule's damage interface) doesn't have to.

class_name UpdateModule
extends RefCounted


# Override in subclasses. Called once per logic tick in template-list order.
# `sim` is the SimulationServer (typed as Variant to avoid a cyclic preload).
func tick(_entity: Entity, _sim) -> void:
    pass