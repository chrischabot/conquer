# SpecialPowers — superweapon / support power registry (Part 15).
#
# A power is: a charge time, a required structure that must stand (and belong
# to the player) for the charge to accumulate, and an effect applied at a
# target point when fired. Charging and firing run inside the deterministic
# sim (SimulationServer._charge_special_powers / CMD_USE_POWER); the registry
# itself is pure data.
#
#   artillery_barrage — requires a Research Center; a creeping pattern of
#     explosive impacts delivered through the projectile system.
#   radar_scan — requires a Headquarters; permanently reveals an area.
#
# Faction tie-in: a faction's `powers` list limits which powers that faction
# can charge (its signature powers); players without a faction can use all.

class_name SpecialPowers
extends RefCounted

static var _registry: Dictionary = {}
static var _order: Array = []
static var _initialized: bool = false


static func get_power(id: StringName) -> Dictionary:
    _ensure_init()
    return _registry.get(id, {})


static func all_ids() -> Array:
    _ensure_init()
    return _order.duplicate()


# The powers a given player may charge and fire (faction signature powers, or
# every power when the player has no faction).
static func available_for(player) -> Array:
    _ensure_init()
    if player == null:
        return []
    if player.faction_id != &"":
        var f: FactionDef = Factions.get_faction(player.faction_id)
        if f != null and not f.powers.is_empty():
            var out: Array = []
            for pid in f.powers:
                if _registry.has(pid):
                    out.append(pid)
            return out
    return _order.duplicate()


static func _ensure_init() -> void:
    if _initialized:
        return
    _registry[&"artillery_barrage"] = {
        "id": &"artillery_barrage",
        "display_name": "Artillery Barrage",
        "description": "A coordinated off-map barrage saturates the target area.",
        "charge_ticks": 3600,                       # 2 minutes at 30 Hz
        "required_building": &"building_research",
        "effect": "barrage",
        "damage": 150,
        "splash_cells": 3,
        "shells": 7,
    }
    _order.append(&"artillery_barrage")
    _registry[&"radar_scan"] = {
        "id": &"radar_scan",
        "display_name": "Radar Scan",
        "description": "A deep radar sweep permanently reveals the target area.",
        "charge_ticks": 1800,                       # 1 minute at 30 Hz
        "required_building": &"building_hq",
        "effect": "scan",
        "reveal_radius": 14,
    }
    _order.append(&"radar_scan")
    _registry[&"airstrike"] = {
        "id": &"airstrike",
        "display_name": "Air Strike",
        "description": "A napalm run saturates a line through the target point.",
        "charge_ticks": 2400,                       # 80 seconds at 30 Hz
        "required_building": &"building_airfield",
        "effect": "airstrike",
        "damage": 90,
        "splash_cells": 2,
        "shells": 4,
    }
    _order.append(&"airstrike")
    _registry[&"paratroopers"] = {
        "id": &"paratroopers",
        "display_name": "Paratroopers",
        "description": "A transport drops a squad of riflemen at the target point.",
        "charge_ticks": 2700,                       # 90 seconds at 30 Hz
        "required_building": &"building_airfield",
        "effect": "paradrop",
        "count": 5,
    }
    _order.append(&"paratroopers")
    _registry[&"orbital_strike"] = {
        "id": &"orbital_strike",
        "display_name": "Orbital Strike",
        "description": "The Uplink Center directs an orbital weapon onto the target area.",
        "charge_ticks": 7200,                       # 4 minutes at 30 Hz
        "required_building": &"building_uplink",
        "effect": "orbital",
        "damage": 350,
        "splash_cells": 4,
    }
    _order.append(&"orbital_strike")
    _registry[&"aegis_shield"] = {
        "id": &"aegis_shield",
        "display_name": "Aegis Shield",
        "description": "A defensive field halves the damage taken by friendly units in the target area.",
        "charge_ticks": 3000,                       # 100 seconds at 30 Hz
        "required_building": &"building_research",
        "effect": "shield",
        "radius_cells": 6,
        "duration_ticks": 450,
    }
    _order.append(&"aegis_shield")
    _initialized = true