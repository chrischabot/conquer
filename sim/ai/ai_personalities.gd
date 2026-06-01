# AIPersonalities — registry of AIPersonality presets (Part 12 v2).
#
# Same pattern as Templates / Upgrades / Biomes: a static registry of
# programmatic Resources. "balanced" reproduces the original hard-coded
# AIPlayer behaviour exactly; "rusher" and "turtle" change only data.

class_name AIPersonalities
extends RefCounted

static var _registry: Dictionary = {}
static var _initialized: bool = false


static func get_personality(id: StringName) -> AIPersonality:
    _ensure_init()
    return _registry.get(id, _registry.get(&"balanced"))


static func all_ids() -> Array:
    _ensure_init()
    var ids: Array = _registry.keys()
    ids.sort()
    return ids


static func from_string(s: String) -> StringName:
    _ensure_init()
    var key := StringName(s.to_lower())
    if _registry.has(key):
        return key
    return &"balanced"


static func _ensure_init() -> void:
    if _initialized:
        return

    # ---- Balanced: the original AIPlayer behaviour, expressed as data ----------
    var balanced := AIPersonality.new()
    balanced.id = &"balanced"
    balanced.display_name = "Balanced"
    balanced.build_list = [
        [&"building_power_plant", 2, 1],
        [&"building_barracks", 1, 1],
        [&"building_refinery", 2, 1],
        [&"building_war_factory", 1, 2],
        [&"building_turret_av", 2, 1],
        [&"building_research", 1, 2],
        [&"building_airfield", 1, 2],
        [&"building_turret_aa", 1, 1],
        [&"building_adv_power", 1, 2],
        [&"building_turret_av", 4, 2],
    ]
    balanced.barracks_mix = [
        &"rifleman", &"rocket_soldier", &"rifleman", &"rocket_soldier", &"sniper"]
    balanced.factory_mix = [
        &"light_tank", &"scout_buggy", &"light_tank", &"heavy_tank", &"artillery"]
    balanced.air_mix = [&"recon_helo", &"attack_helo", &"fighter"]
    balanced.naval_mix = [&"gunboat", &"destroyer", &"cruiser"]
    balanced.navy_cap = 4
    balanced.upgrade_order = [
        &"weapons_basic", &"armor_basic", &"engines_basic",
        &"weapons_advanced", &"armor_advanced", &"engines_advanced"]
    balanced.attack_team_templates = [
        {&"light_tank": 3, &"rocket_soldier": 2, &"rifleman": 2},
        {&"heavy_tank": 2, &"artillery": 1, &"rifleman": 3},
    ]
    _registry[balanced.id] = balanced

    # ---- Rusher: early infantry pressure, frequent smaller waves ----------------
    var rusher := AIPersonality.new()
    rusher.id = &"rusher"
    rusher.display_name = "Rusher"
    rusher.build_list = [
        [&"building_power_plant", 1, 1],
        [&"building_barracks", 2, 1],
        [&"building_refinery", 1, 1],
        [&"building_power_plant", 2, 1],
        [&"building_war_factory", 1, 2],
        [&"building_refinery", 2, 1],
        [&"building_turret_av", 1, 1],
        [&"building_research", 1, 2],
        [&"building_airfield", 1, 2],
    ]
    rusher.barracks_mix = [
        &"rifleman", &"rifleman", &"rocket_soldier", &"rifleman", &"rocket_soldier"]
    rusher.factory_mix = [
        &"scout_buggy", &"light_tank", &"scout_buggy", &"light_tank", &"heavy_tank"]
    rusher.air_mix = [&"recon_helo", &"attack_helo"]
    rusher.naval_mix = [&"gunboat", &"gunboat", &"destroyer"]
    rusher.navy_cap = 3
    rusher.upgrade_order = [
        &"weapons_basic", &"engines_basic", &"armor_basic",
        &"weapons_advanced", &"engines_advanced", &"armor_advanced"]
    rusher.attack_team_templates = [
        {&"rifleman": 4, &"scout_buggy": 2},
        {&"light_tank": 2, &"rifleman": 3},
    ]
    rusher.attack_wave_size_bonus = -3
    rusher.attack_cooldown_scale_fx = 39322   # ~0.6x — waves come more often
    _registry[rusher.id] = rusher

    # ---- Turtle: defence-heavy base, rarer but larger pushes --------------------
    var turtle := AIPersonality.new()
    turtle.id = &"turtle"
    turtle.display_name = "Turtle"
    turtle.build_list = [
        [&"building_power_plant", 2, 1],
        [&"building_barracks", 1, 1],
        [&"building_refinery", 2, 1],
        [&"building_turret_av", 3, 1],
        [&"building_turret_aa", 2, 1],
        [&"building_war_factory", 1, 2],
        [&"building_research", 1, 2],
        [&"building_adv_power", 1, 2],
        [&"building_turret_arty", 2, 2],
        [&"building_airfield", 1, 2],
        [&"building_turret_av", 5, 2],
    ]
    turtle.barracks_mix = [
        &"rifleman", &"rocket_soldier", &"sniper", &"rocket_soldier", &"medic"]
    turtle.factory_mix = [
        &"heavy_tank", &"light_tank", &"artillery", &"heavy_tank", &"light_tank"]
    turtle.air_mix = [&"fighter", &"attack_helo", &"bomber"]
    turtle.naval_mix = [&"destroyer", &"cruiser", &"gunboat"]
    turtle.navy_cap = 4
    turtle.upgrade_order = [
        &"armor_basic", &"weapons_basic", &"engines_basic",
        &"armor_advanced", &"weapons_advanced", &"engines_advanced"]
    turtle.attack_team_templates = [
        {&"heavy_tank": 3, &"artillery": 2, &"rocket_soldier": 3},
    ]
    turtle.attack_wave_size_bonus = 4
    turtle.attack_cooldown_scale_fx = 98304   # 1.5x — fewer, bigger pushes
    turtle.defend_radius_bonus_cells = 6
    _registry[turtle.id] = turtle

    _initialized = true