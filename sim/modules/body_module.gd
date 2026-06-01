# BodyModule — the SAGE ActiveBody analog.
#
# Responsibilities:
#   * Initialize Entity.health from the template (or a `max_health` override).
#   * Provide a single `apply_damage()` entry point that consults the entity's
#     ArmorDef and updates Entity.health.
#
# Combat itself (who fires what, target selection) is a Phase 1 concern.

class_name BodyModule
extends RefCounted

var max_health: int


func _init(params: Dictionary, entity: Entity) -> void:
    var fallback: int = 100
    if entity != null and entity.template != null:
        fallback = entity.template.max_health
    max_health = params.get("max_health", fallback)
    if entity != null:
        entity.health = max_health


# Apply damage through the entity's ArmorDef. Returns the post-armor damage that
# was actually subtracted from health (useful for combat logging in Phase 1).
func apply_damage(entity: Entity, raw_damage: int, damage_type: int) -> int:
    if entity == null:
        return 0
    var armor: ArmorDef = null
    if entity.template != null:
        armor = entity.template.armor
    var adjusted: int = raw_damage
    if armor != null:
        adjusted = armor.adjust(damage_type, raw_damage)
    entity.health -= adjusted
    if entity.health <= 0:
        entity.health = 0
        entity.active = false
    return adjusted