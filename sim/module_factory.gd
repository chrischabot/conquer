# ModuleFactory — the SAGE `TheModuleFactory->newModule(...)` analog.
#
# For each `ModuleConfig` in `template.modules`, instantiates the right module
# class with the config's params, places it in `entity.all_modules`, and (if it
# extends UpdateModule) also `entity.update_modules`. Common interfaces are
# cached on the entity for O(1) access during the hot tick.
#
# Adding a new module type is: subclass UpdateModule (or another base), then
# add one match arm here.

class_name ModuleFactory
extends RefCounted


static func build(entity: Entity) -> void:
    if entity == null or entity.template == null:
        return
    for cfg in entity.template.modules:
        var mod = _new_module(cfg.type, cfg.params, entity)
        if mod == null:
            push_warning("ModuleFactory: unknown module type '%s'" % cfg.type)
            continue
        entity.all_modules.append(mod)
        if mod is UpdateModule:
            entity.update_modules.append(mod)
        if mod is BodyModule:
            entity.body = mod
        elif mod is AIUpdate:
            entity.ai = mod
        elif mod is CombatUpdate:
            entity.combat = mod
        elif mod is LocomotorUpdate:
            entity.locomotor = mod


static func _new_module(type: StringName, params: Dictionary, entity: Entity):
    var t: String = String(type)
    match t:
        "ActiveBody":
            return BodyModule.new(params, entity)
        "AIUpdate":
            return AIUpdate.new(params, entity)
        "Locomotor":
            return LocomotorUpdate.new(params, entity)
        "ProductionUpdate":
            return ProductionUpdate.new(params, entity)
        "HarvesterUpdate":
            return HarvesterUpdate.new(params, entity)
        "ResearchUpdate":
            return ResearchUpdate.new(params, entity)
        "CombatUpdate":
            return CombatUpdate.new(params, entity)
        "Construction":
            return ConstructionUpdate.new(params, entity)
        "HealerUpdate":
            return HealerUpdate.new(params, entity)
        "EngineerUpdate":
            return EngineerUpdate.new(params, entity)
        "TransportUpdate":
            return TransportUpdate.new(params, entity)
        "GarrisonUpdate":
            return GarrisonUpdate.new(params, entity)
    return null