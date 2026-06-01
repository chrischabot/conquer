# Templates — programmatic UnitTemplate factories + a registry.
#
# All numbers come from the balance model in
# CnC_Godot_Proposal/05_Balance_Model.md (§2.6 units, §2.7 buildings), which is
# itself derived from the original Tiberian Dawn / Red Alert data tables.
#
# Conventions:
#   * build_time_ticks = Balance.build_ticks_for_cost(cost)  (build time = cost)
#   * speed_fx = cells_per_second * Fx.ONE / 30   (precomputed integer values)
#   * Weapon ROF is in 30 Hz ticks (TD ROF x 2)
#   * Weapon ranges are TD cell ranges truncated to whole cells
#   * Armed templates carry a CombatUpdate module; unarmed ones do not
#
# This file is purely additive over Phase 0; sim/demo_template.gd's
# DemoTemplate.make() (used by the determinism test) is unchanged.

class_name Templates
extends RefCounted

static var _registry: Dictionary = {}
static var _initialized: bool = false


# ============================================================================
# Registry API
# ============================================================================

static func get_template(type_id: StringName) -> UnitTemplate:
    _ensure_init()
    return _registry.get(type_id)


static func get_all() -> Dictionary:
    _ensure_init()
    return _registry


static func register_template(tmpl: UnitTemplate) -> bool:
    _ensure_init()
    if tmpl == null or tmpl.id == &"":
        return false
    if tmpl.build_time_ticks <= 0 and tmpl.cost > 0:
        tmpl.build_time_ticks = Balance.build_ticks_for_cost(tmpl.cost)
    _registry[tmpl.id] = tmpl
    return true


# ============================================================================
# Internal builders
# ============================================================================

static func _make_armor() -> ArmorDef:
    # Legacy ArmorDef kept for compatibility; the combat path uses
    # UnitTemplate.armor_class + Balance.MATRIX instead.
    var a := ArmorDef.new()
    a.default_coefficient = Fx.ONE
    return a


static func _weapon(
    weapon_id: StringName, dmg: int, dtype: int, range_cells: int, rof_ticks: int,
    air: bool = false, ground: bool = true,
    splash_cells: int = 0, proj_speed_fx: int = 0, spread: int = 6,
    ammo: int = 0
) -> WeaponDef:
    var w := WeaponDef.new()
    w.id = weapon_id
    w.primary_damage = dmg
    w.damage_type = dtype
    w.attack_range_cells = range_cells
    w.reload_ticks = rof_ticks
    w.clip_size = 1
    w.targets_air = air
    w.targets_ground = ground
    w.splash_radius_cells = splash_cells
    w.projectile_speed_fx = proj_speed_fx
    w.spread_factor = spread
    w.ammo_capacity = ammo
    return w


static func _no_weapon() -> WeaponDef:
    return _weapon(&"none", 0, DamageType.DEFAULT, 0, 0)


static func _mobile(
    id_in: StringName, display: String, hp: int, armor_cls: int,
    cost: int, speed_fx: int, sight: int, weapon: WeaponDef, tech: int,
    is_air: bool = false
) -> UnitTemplate:
    var t := UnitTemplate.new()
    t.id = id_in
    t.display_name = display
    t.max_health = hp
    t.armor_class = armor_cls
    t.locomotor_speed_fx = speed_fx
    t.sight_range_cells = sight
    t.is_aircraft = is_air
    t.cost = cost
    t.build_time_ticks = Balance.build_ticks_for_cost(cost)
    t.tech_level_required = tech
    t.armor = _make_armor()
    t.primary_weapon = weapon if weapon != null else _no_weapon()
    var m_body := ModuleConfig.new(); m_body.type = &"ActiveBody"
    var m_ai := ModuleConfig.new(); m_ai.type = &"AIUpdate"
    var m_loco := ModuleConfig.new(); m_loco.type = &"Locomotor"
    t.modules = [m_body, m_ai, m_loco]
    if weapon != null and weapon.primary_damage > 0:
        var m_combat := ModuleConfig.new(); m_combat.type = &"CombatUpdate"
        t.modules.append(m_combat)
    return t


static func _harvester_template() -> UnitTemplate:
    var t: UnitTemplate = _mobile(
        &"harvester", "Harvester", 600, ArmorClass.LIGHT, 1400, 1640, 3, null, 1)
    var m_h := ModuleConfig.new(); m_h.type = &"HarvesterUpdate"
    t.modules.append(m_h)
    return t


static func _building(
    id_in: StringName, display: String, hp: int, cost: int, tech: int,
    power_gen: int = 0, power_dr: int = 0,
    armor_cls: int = ArmorClass.STRUCTURE, sight: int = 4
) -> UnitTemplate:
    var t := UnitTemplate.new()
    t.id = id_in
    t.display_name = display
    t.max_health = hp
    t.armor_class = armor_cls
    t.locomotor_speed_fx = 0
    t.sight_range_cells = sight
    t.cost = cost
    t.build_time_ticks = Balance.build_ticks_for_cost(cost)
    t.tech_level_required = tech
    t.power_generated = power_gen
    t.power_drain = power_dr
    t.armor = _make_armor()
    t.primary_weapon = _no_weapon()
    var m_body := ModuleConfig.new(); m_body.type = &"ActiveBody"
    t.modules = [m_body]
    return t


static func _turret(
    id_in: StringName, display: String, hp: int, cost: int, tech: int,
    power_dr: int, weapon: WeaponDef, sight: int
) -> UnitTemplate:
    var t: UnitTemplate = _building(
        id_in, display, hp, cost, tech, 0, power_dr, ArmorClass.HEAVY, sight)
    t.footprint = 1
    t.primary_weapon = weapon
    var m_combat := ModuleConfig.new(); m_combat.type = &"CombatUpdate"
    t.modules.append(m_combat)
    return t


static func _factory(
    id_in: StringName, display: String, hp: int, cost: int, tech: int,
    power_dr: int, produces: Array
) -> UnitTemplate:
    var t: UnitTemplate = _building(id_in, display, hp, cost, tech, 0, power_dr)
    var typed_produces: Array[StringName] = []
    for p in produces:
        typed_produces.append(p)
    t.produces = typed_produces
    var m_prod := ModuleConfig.new(); m_prod.type = &"ProductionUpdate"
    t.modules.append(m_prod)
    return t


static func _research_center(
    id_in: StringName, display: String, hp: int, cost: int, tech: int, power_dr: int
) -> UnitTemplate:
    var t: UnitTemplate = _building(id_in, display, hp, cost, tech, 0, power_dr)
    var m_research := ModuleConfig.new(); m_research.type = &"ResearchUpdate"
    t.modules.append(m_research)
    return t


static func _resource_field(id_in: StringName, display: String) -> UnitTemplate:
    var t := UnitTemplate.new()
    t.id = id_in
    t.display_name = display
    t.max_health = 1
    t.locomotor_speed_fx = 0
    t.initial_resources = Balance.RESOURCE_FIELD_CREDITS
    t.armor = _make_armor()
    t.primary_weapon = _no_weapon()
    var m_body := ModuleConfig.new(); m_body.type = &"ActiveBody"
    t.modules = [m_body]
    return t


# ============================================================================
# Registry population — values from 05_Balance_Model.md §2.6 / §2.7
# ============================================================================

static func _ensure_init() -> void:
    if _initialized:
        return

    # ---- Infantry (armor INFANTRY) -----------------------------------------
    _registry[&"rifleman"] = _mobile(&"rifleman", "Rifleman",
        50, ArmorClass.INFANTRY, 100, 1100, 3,
        _weapon(&"m16", 15, DamageType.DEFAULT, 2, 40), 1)
    _registry[&"engineer"] = _mobile(&"engineer", "Engineer",
        25, ArmorClass.INFANTRY, 500, 1100, 3, null, 1)
    var m_capture := ModuleConfig.new(); m_capture.type = &"EngineerUpdate"
    _registry[&"engineer"].modules.append(m_capture)
    _registry[&"rocket_soldier"] = _mobile(&"rocket_soldier", "Rocket Soldier",
        25, ArmorClass.INFANTRY, 300, 875, 4,
        _weapon(&"dragon", 30, DamageType.KINETIC, 4, 120, true, true, 0, 19660), 1)
    _registry[&"sniper"] = _mobile(&"sniper", "Sniper",
        40, ArmorClass.INFANTRY, 400, 1200, 5,
        _weapon(&"sniper_rifle", 125, DamageType.PIERCING, 5, 80), 2)
    _registry[&"medic"] = _mobile(&"medic", "Medic",
        40, ArmorClass.INFANTRY, 300, 1100, 3, null, 2)
    var m_heal := ModuleConfig.new(); m_heal.type = &"HealerUpdate"
    _registry[&"medic"].modules.append(m_heal)
    _registry[&"commando"] = _mobile(&"commando", "Commando",
        80, ArmorClass.INFANTRY, 1000, 1300, 5,
        _weapon(&"sniper_rifle", 125, DamageType.PIERCING, 5, 80), 3)

    # ---- Vehicles ------------------------------------------------------------
    _registry[&"harvester"] = _harvester_template()
    _registry[&"scout_buggy"] = _mobile(&"scout_buggy", "Scout Buggy",
        140, ArmorClass.LIGHT, 300, 4150, 5,
        _weapon(&"m60_mg", 15, DamageType.DEFAULT, 4, 60), 1)
    _registry[&"light_tank"] = _mobile(&"light_tank", "Light Tank",
        300, ArmorClass.HEAVY, 600, 2400, 4,
        _weapon(&"cannon_75mm", 25, DamageType.KINETIC, 4, 120, false, true, 0, 26214), 1)
    _registry[&"artillery"] = _mobile(&"artillery", "Artillery",
        75, ArmorClass.LIGHT, 450, 1640, 5,
        _weapon(&"cannon_155mm", 150, DamageType.EXPLOSION, 6, 130, false, true, 2, 13107, 8), 2)
    _registry[&"heavy_tank"] = _mobile(&"heavy_tank", "Heavy Tank",
        600, ArmorClass.HEAVY, 1500, 1640, 4,
        _weapon(&"cannon_120mm", 40, DamageType.KINETIC, 5, 160, false, true, 0, 26214), 2)
    _registry[&"mcv"] = _mobile(&"mcv", "MCV",
        600, ArmorClass.LIGHT, 3000, 1640, 3, null, 3)

    # ---- Naval vessels (Part 19; armor LIGHT/HEAVY, is_naval) -----------------
    _registry[&"gunboat"] = _mobile(&"gunboat", "Gunboat",
        200, ArmorClass.LIGHT, 500, 3000, 6,
        _weapon(&"deck_gun", 25, DamageType.DEFAULT, 5, 90, false, true, 0, 26214), 2)
    _registry[&"gunboat"].is_naval = true
    _registry[&"destroyer"] = _mobile(&"destroyer", "Destroyer",
        400, ArmorClass.HEAVY, 1000, 2200, 6,
        _weapon(&"ship_missiles", 30, DamageType.KINETIC, 6, 110, true, true, 0, 19660), 2)
    _registry[&"destroyer"].is_naval = true
    _registry[&"cruiser"] = _mobile(&"cruiser", "Missile Cruiser",
        500, ArmorClass.HEAVY, 2000, 1400, 7,
        _weapon(&"naval_battery", 150, DamageType.EXPLOSION, 9, 220, false, true, 2, 13107, 8), 3)
    _registry[&"cruiser"].is_naval = true
    _registry[&"naval_transport"] = _mobile(&"naval_transport", "Naval Transport",
        350, ArmorClass.LIGHT, 800, 2200, 5, null, 2)
    _registry[&"naval_transport"].is_naval = true
    var m_naval_transport := ModuleConfig.new(); m_naval_transport.type = &"TransportUpdate"
    _registry[&"naval_transport"].modules.append(m_naval_transport)
    _registry[&"submarine"] = _mobile(&"submarine", "Submarine",
        250, ArmorClass.LIGHT, 1200, 1800, 5,
        _weapon(&"torpedo", 60, DamageType.KINETIC, 5, 140, false, true, 0, 13107), 3)
    _registry[&"submarine"].is_naval = true

    # ---- Aircraft (armor LIGHT, is_aircraft) ---------------------------------
    _registry[&"recon_helo"] = _mobile(&"recon_helo", "Recon Helo",
        90, ArmorClass.LIGHT, 600, 5460, 6,
        _weapon(&"m60_mg", 15, DamageType.DEFAULT, 4, 60, false, true, 0, 0, 6, 10), 1, true)
    _registry[&"attack_helo"] = _mobile(&"attack_helo", "Attack Helo",
        125, ArmorClass.LIGHT, 1200, 4800, 6,
        _weapon(&"chain_gun", 25, DamageType.DEFAULT, 4, 100, false, true, 0, 0, 6, 8), 2, true)
    _registry[&"fighter"] = _mobile(&"fighter", "Fighter",
        125, ArmorClass.LIGHT, 1200, 6100, 6,
        _weapon(&"dragon", 30, DamageType.KINETIC, 4, 80, true, true, 0, 19660, 6, 6), 2, true)
    _registry[&"bomber"] = _mobile(&"bomber", "Bomber",
        200, ArmorClass.LIGHT, 1800, 4370, 6,
        _weapon(&"napalm", 100, DamageType.FLAME, 4, 160, false, true, 2, 13107, 8, 4), 3, true)
    _registry[&"transport_helo"] = _mobile(&"transport_helo", "Transport Helo",
        250, ArmorClass.LIGHT, 1500, 4150, 6, null, 2, true)
    var m_transport := ModuleConfig.new(); m_transport.type = &"TransportUpdate"
    _registry[&"transport_helo"].modules.append(m_transport)
    _registry[&"stealth"] = _mobile(&"stealth", "Stealth Fighter",
        110, ArmorClass.LIGHT, 2000, 6100, 6,
        _weapon(&"dragon", 30, DamageType.KINETIC, 4, 80, false, true, 0, 19660, 6, 6), 3, true)

    # ---- Core buildings (armor STRUCTURE; HP/cost/power from TD BDATA) -------
    var hq_t: UnitTemplate = _building(
        &"building_hq", "Headquarters", 800, 2500, 1, 30, 15, ArmorClass.STRUCTURE, 6)
    hq_t.footprint = 3
    var hq_buildable: Array[StringName] = [
        &"building_power_plant", &"building_adv_power", &"building_refinery",
        &"building_barracks", &"building_war_factory", &"building_airfield",
        &"building_research", &"building_shipyard", &"building_uplink",
        &"building_turret_aa", &"building_turret_av",
        &"building_turret_arty", &"building_wall", &"building_gate", &"building_silo",
    ]
    hq_t.produces = hq_buildable
    var m_constr := ModuleConfig.new(); m_constr.type = &"Construction"
    hq_t.modules.append(m_constr)
    hq_t.storage_capacity = 4000
    _registry[&"building_hq"] = hq_t
    _registry[&"building_power_plant"] = _building(
        &"building_power_plant", "Power Plant", 400, 300, 1, 100, 0)
    _registry[&"building_adv_power"] = _building(
        &"building_adv_power", "Advanced Power", 600, 700, 2, 200, 0)
    _registry[&"building_refinery"] = _building(
        &"building_refinery", "Refinery", 900, 2000, 1, 10, 40)
    _registry[&"building_refinery"].storage_capacity = 2000

    # ---- Production buildings -------------------------------------------------
    _registry[&"building_barracks"] = _factory(
        &"building_barracks", "Barracks", 800, 300, 1, 20,
        [&"rifleman", &"engineer", &"rocket_soldier", &"sniper", &"medic", &"commando"])
    _registry[&"building_war_factory"] = _factory(
        &"building_war_factory", "War Factory", 1000, 2000, 2, 30,
        [&"harvester", &"scout_buggy", &"light_tank", &"artillery", &"heavy_tank", &"mcv"])
    _registry[&"building_airfield"] = _factory(
        &"building_airfield", "Airfield", 800, 1500, 2, 10,
        [&"recon_helo", &"attack_helo", &"fighter", &"bomber", &"transport_helo", &"stealth"])
    _registry[&"building_shipyard"] = _factory(
        &"building_shipyard", "Shipyard", 900, 1500, 2, 30,
        [&"gunboat", &"destroyer", &"cruiser", &"naval_transport", &"submarine"])
    _registry[&"building_shipyard"].is_naval = true

    _registry[&"building_uplink"] = _building(
        &"building_uplink", "Uplink Center", 1000, 2500, 3, 0, 200)

    var outpost_t: UnitTemplate = _building(
        &"building_outpost", "Civilian Outpost", 600, 0, 1, 0, 0, ArmorClass.STRUCTURE, 4)
    outpost_t.footprint = 2
    outpost_t.garrison_capacity = 4
    var m_garrison := ModuleConfig.new(); m_garrison.type = &"GarrisonUpdate"
    outpost_t.modules.append(m_garrison)
    _registry[&"building_outpost"] = outpost_t

    # ---- Research + defensive turrets -----------------------------------------
    _registry[&"building_research"] = _research_center(
        &"building_research", "Research Center", 1000, 1000, 2, 40)
    _registry[&"building_turret_aa"] = _turret(
        &"building_turret_aa", "Anti-Air Turret", 400, 750, 1, 20,
        _weapon(&"sam", 50, DamageType.KINETIC, 7, 100, true, false, 0, 26214), 7)
    _registry[&"building_turret_av"] = _turret(
        &"building_turret_av", "Anti-Vehicle Turret", 400, 600, 1, 20,
        _weapon(&"turret_gun", 40, DamageType.KINETIC, 6, 120, false, true, 0, 26214), 6)
    _registry[&"building_turret_arty"] = _turret(
        &"building_turret_arty", "Artillery Turret", 400, 1500, 2, 150,
        _weapon(&"cannon_155mm", 150, DamageType.EXPLOSION, 7, 180, false, true, 2, 13107, 8), 7)

    # ---- Walls / gates / silos -------------------------------------------------
    var wall_t: UnitTemplate = _building(
        &"building_wall", "Wall", 300, 100, 1, 0, 0, ArmorClass.WALL, 1)
    wall_t.footprint = 1
    _registry[&"building_wall"] = wall_t
    var gate_t: UnitTemplate = _building(
        &"building_gate", "Gate", 300, 200, 1, 0, 0, ArmorClass.WALL, 1)
    gate_t.footprint = 1
    _registry[&"building_gate"] = gate_t
    var silo_t: UnitTemplate = _building(
        &"building_silo", "Silo", 300, 150, 1, 0, 10)
    silo_t.footprint = 1
    silo_t.storage_capacity = 1500
    _registry[&"building_silo"] = silo_t

    # ---- Resource field ---------------------------------------------------------
    _registry[&"resource_field"] = _resource_field(&"resource_field", "Resource Field")

    # ---- Supply crate (neutral pickup) ------------------------------------------
    var crate_t := UnitTemplate.new()
    crate_t.id = &"crate"
    crate_t.display_name = "Supply Crate"
    crate_t.max_health = 1
    crate_t.locomotor_speed_fx = 0
    crate_t.armor = _make_armor()
    crate_t.primary_weapon = _no_weapon()
    var crate_body := ModuleConfig.new(); crate_body.type = &"ActiveBody"
    crate_t.modules = [crate_body]
    _registry[&"crate"] = crate_t

    # ---- Vehicle husk (neutral wreck left by destroyed vehicles) --------
    var husk_t := UnitTemplate.new()
    husk_t.id = &"husk"
    husk_t.display_name = "Burnt-out Husk"
    husk_t.max_health = 150
    husk_t.armor_class = ArmorClass.LIGHT
    husk_t.locomotor_speed_fx = 0
    husk_t.sight_range_cells = 0
    husk_t.armor = _make_armor()
    husk_t.primary_weapon = _no_weapon()
    var husk_body := ModuleConfig.new(); husk_body.type = &"ActiveBody"
    husk_t.modules = [husk_body]
    _registry[&"husk"] = husk_t

    # ---- Stealth / detection flags ----------------------------------------------
    _registry[&"stealth"].is_stealthy = true
    _registry[&"submarine"].is_stealthy = true
    _registry[&"recon_helo"].is_detector = true
    _registry[&"building_turret_aa"].is_detector = true
    _registry[&"destroyer"].is_detector = true

    # ---- Turret / hull turn rates (facing constraint before firing) --------------
    _registry[&"light_tank"].turn_rate_per_tick = 2
    _registry[&"heavy_tank"].turn_rate_per_tick = 1
    _registry[&"artillery"].turn_rate_per_tick = 1
    _registry[&"gunboat"].turn_rate_per_tick = 2
    _registry[&"destroyer"].turn_rate_per_tick = 1
    _registry[&"cruiser"].turn_rate_per_tick = 1
    _registry[&"submarine"].turn_rate_per_tick = 1
    _registry[&"building_turret_av"].turn_rate_per_tick = 2
    _registry[&"building_turret_arty"].turn_rate_per_tick = 1
    _registry[&"building_turret_aa"].turn_rate_per_tick = 4

    _initialized = true


# ============================================================================
# Convenience accessors (backward-compatible)
# ============================================================================

static func scout() -> UnitTemplate:        return get_template(&"scout_buggy")
static func tank_light() -> UnitTemplate:   return get_template(&"light_tank")
static func tank_heavy() -> UnitTemplate:   return get_template(&"heavy_tank")
static func aircraft() -> UnitTemplate:     return get_template(&"recon_helo")
static func building_hq() -> UnitTemplate:        return get_template(&"building_hq")
static func building_factory() -> UnitTemplate:   return get_template(&"building_war_factory")
static func building_refinery() -> UnitTemplate:  return get_template(&"building_refinery")
static func building_turret() -> UnitTemplate:    return get_template(&"building_turret_av")