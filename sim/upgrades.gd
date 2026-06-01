# Upgrades — registry of UpgradeDef Resources, like Templates.
#
# Each entry is researched by a building with a ResearchUpdate module
# (currently the Research Centre). On completion the upgrade's multipliers
# are composed into the player's bonus_fx state and applied to all current
# and future units of that player.

class_name Upgrades
extends RefCounted

static var _registry: Dictionary = {}
static var _initialized: bool = false


static func _ensure_init() -> void:
    if _initialized:
        return
    # Tier 1 (tech_level 1, cost 1500, 20 s research)
    _registry[&"engines_basic"]  = _make(&"engines_basic",  "Improved Engines", 1500, 600, 1, 81920, 65536, 65536)
    _registry[&"weapons_basic"]  = _make(&"weapons_basic",  "Improved Weapons", 1500, 600, 1, 65536, 81920, 65536)
    _registry[&"armor_basic"]    = _make(&"armor_basic",    "Improved Armor",   1500, 600, 1, 65536, 65536, 49152)
    # Tier 2 (tech_level 2, cost 3000, 30 s research)
    _registry[&"engines_advanced"] = _make(&"engines_advanced", "Advanced Engines", 3000, 900, 2, 81920, 65536, 65536)
    _registry[&"weapons_advanced"] = _make(&"weapons_advanced", "Advanced Weapons", 3000, 900, 2, 65536, 81920, 65536)
    _registry[&"armor_advanced"]   = _make(&"armor_advanced",   "Advanced Armor",   3000, 900, 2, 65536, 65536, 49152)
    _initialized = true


static func _make(
    id_in: StringName, display: String, cost: int, time: int, tech: int,
    speed: int, dmg: int, armor: int
) -> UpgradeDef:
    var d := UpgradeDef.new()
    d.id = id_in
    d.display_name = display
    d.cost = cost
    d.research_time_ticks = time
    d.tech_level_required = tech
    d.speed_mult = speed
    d.damage_mult = dmg
    d.armor_mult = armor
    return d


static func get_upgrade(id: StringName) -> UpgradeDef:
    _ensure_init()
    return _registry.get(id)


static func all() -> Dictionary:
    _ensure_init()
    return _registry