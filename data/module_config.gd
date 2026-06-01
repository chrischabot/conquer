# ModuleConfig — one (type, params) tuple, an entry in `UnitTemplate.modules`.
#
# Direct mirror of one slot in SAGE's `ModuleInfo m_behaviorModuleInfo` on
# `ThingTemplate`. The ModuleFactory dispatches `type` to a constructor and
# passes `params` opaquely.

class_name ModuleConfig
extends Resource

# Constructor key — e.g. &"ActiveBody", &"AIUpdate", &"Locomotor".
@export var type: StringName

# Arbitrary parameter dictionary. Keys are module-specific (e.g. "speed_fx").
@export var params: Dictionary = {}