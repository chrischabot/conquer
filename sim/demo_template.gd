# DemoTemplate — programmatic factory for the demo UnitTemplate.
#
# Phase 0 doesn't depend on .tres loading (we ship a sample anyway in
# data/templates/demo_unit.tres for the data-driven workflow demonstration), so
# every code path that needs the demo unit builds it via the same factory here.
# That keeps the visual demo and the determinism test in lockstep about what
# unit they're simulating.

class_name DemoTemplate
extends RefCounted


static func make() -> UnitTemplate:
    var armor: ArmorDef = ArmorDef.new()
    armor.default_coefficient = Fx.ONE  # full damage against all types

    var weapon: WeaponDef = WeaponDef.new()
    weapon.id = &"basic_gun"
    weapon.primary_damage = 10
    weapon.damage_type = DamageType.KINETIC
    weapon.attack_range_cells = 4

    var tmpl: UnitTemplate = UnitTemplate.new()
    tmpl.id = &"demo_unit"
    tmpl.display_name = "Demo Unit"
    tmpl.max_health = 100
    tmpl.locomotor_speed_fx = 4096  # 0.0625 cell/tick
    tmpl.armor = armor
    tmpl.primary_weapon = weapon

    var m_body: ModuleConfig = ModuleConfig.new()
    m_body.type = &"ActiveBody"
    var m_ai: ModuleConfig = ModuleConfig.new()
    m_ai.type = &"AIUpdate"
    var m_loco: ModuleConfig = ModuleConfig.new()
    m_loco.type = &"Locomotor"
    tmpl.modules = [m_body, m_ai, m_loco]

    return tmpl