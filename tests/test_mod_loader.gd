# TestModLoader — data-mod discovery and unit-stat override application (Part 15).

class_name TestModLoader
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_discovery() and ok
    ok = _test_overrides() and ok
    ok = _test_disabled_mods_do_nothing() and ok
    if ok:
        print("[mods]         PASS")
    else:
        print("[mods]         FAIL")
    return ok


# ---- 1. The shipped sample mod is discovered (and disabled) ------------------------

static func _test_discovery() -> bool:
    var ok: bool = true
    var found: Array = ModLoader.discover()
    var sample: Dictionary = {}
    for mod in found:
        if String(mod.get("name", "")) == "Sample Balance Mod":
            sample = mod
    if sample.is_empty():
        push_error("[mods] the shipped sample mod should be discovered under res://mods"); ok = false
    elif bool(sample.get("enabled", true)):
        push_error("[mods] the shipped sample mod must be disabled by default"); ok = false
    elif not (sample.get("unit_overrides", null) is Dictionary):
        push_error("[mods] the sample mod should carry unit_overrides"); ok = false
    return ok


# ---- 2. Override application on a throwaway template --------------------------------

static func _test_overrides() -> bool:
    var ok: bool = true
    var t := UnitTemplate.new()
    t.id = &"test_dummy"
    t.max_health = 100
    t.cost = 400
    t.build_time_ticks = 400
    t.locomotor_speed_fx = 2000
    t.sight_range_cells = 4
    t.tech_level_required = 1
    var w := WeaponDef.new()
    w.primary_damage = 10
    w.attack_range_cells = 3
    w.reload_ticks = 60
    t.primary_weapon = w

    ModLoader.apply_overrides_to(t, {
        "max_health": 150,
        "cost": 250,
        "locomotor_speed_fx": 3333,
        "sight_range_cells": 7,
        "tech_level_required": 9,
        "weapon_damage": 22,
        "weapon_range_cells": 5,
        "weapon_reload_ticks": 45,
    })

    if t.max_health != 150 or t.cost != 250 or t.locomotor_speed_fx != 3333 or t.sight_range_cells != 7:
        push_error("[mods] basic stat overrides were not applied"); ok = false
    if t.build_time_ticks != Balance.build_ticks_for_cost(250):
        push_error("[mods] a cost override should re-derive the build time"); ok = false
    if t.tech_level_required != 3:
        push_error("[mods] tech level overrides should clamp to the 1-3 range"); ok = false
    if t.primary_weapon.primary_damage != 22 or t.primary_weapon.attack_range_cells != 5 \
            or t.primary_weapon.reload_ticks != 45:
        push_error("[mods] weapon overrides were not applied"); ok = false
    return ok


# ---- 3. Disabled mods leave the live registry untouched ------------------------------

static func _test_disabled_mods_do_nothing() -> bool:
    var ok: bool = true
    var rifleman: UnitTemplate = Templates.get_template(&"rifleman")
    var cost_before: int = rifleman.cost
    var hp_before: int = rifleman.max_health
    var applied: Array = ModLoader.apply_all()
    if not applied.is_empty():
        push_error("[mods] no mods should be applied while every manifest is disabled"); ok = false
    if rifleman.cost != cost_before or rifleman.max_health != hp_before:
        push_error("[mods] the live registry must be untouched by disabled mods"); ok = false
    return ok