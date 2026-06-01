# Factions — the playable faction registry (Part 15).
#
# Same pattern as Templates / Upgrades / Biomes / AIPersonalities: a static
# registry of programmatic Resources. Two asymmetric factions ship with the
# vertical slice; adding another faction is a new entry here (or a .tres), no
# engine changes.
#
#   Vanguard Combine — heavy/industrial: tougher and slower, fields the heavy
#     armour and artillery exclusives, signature power: Artillery Barrage.
#   Crimson Pact — fast/guerrilla: quicker and harder-hitting but fragile,
#     fields the stealth/commando exclusives, signature power: Radar Scan.
#
# A player with no faction (faction_id == &"") has the full roster and no
# doctrine modifiers, so every pre-faction scenario and test is unaffected.

class_name Factions
extends RefCounted

static var _registry: Dictionary = {}
static var _order: Array = []
static var _initialized: bool = false


static func get_faction(id: StringName) -> FactionDef:
    _ensure_init()
    return _registry.get(id)


static func all_ids() -> Array:
    _ensure_init()
    return _order.duplicate()


static func from_string(s: String) -> StringName:
    _ensure_init()
    var key := StringName(s.to_lower())
    if _registry.has(key):
        return key
    return &""


# Compose a faction's doctrine into the player's bonus pipeline and remember
# the faction id. Call once at match setup, before the first tick.
static func apply_to_player(player, faction_id: StringName) -> void:
    var f: FactionDef = get_faction(faction_id)
    if player == null or f == null:
        return
    player.faction_id = faction_id
    player.speed_bonus_fx = (player.speed_bonus_fx * f.speed_mult_fx) >> 16
    player.damage_bonus_fx = (player.damage_bonus_fx * f.damage_mult_fx) >> 16
    player.armor_bonus_fx = (player.armor_bonus_fx * f.armor_mult_fx) >> 16


# Roster gates consulted by ProductionUpdate / ConstructionUpdate.
static func can_build_unit(player, unit_id: StringName) -> bool:
    if player == null or player.faction_id == &"":
        return true
    var f: FactionDef = get_faction(player.faction_id)
    if f == null:
        return true
    return not f.excluded_units.has(unit_id)


static func can_build_structure(player, building_id: StringName) -> bool:
    if player == null or player.faction_id == &"":
        return true
    var f: FactionDef = get_faction(player.faction_id)
    if f == null:
        return true
    return not f.excluded_structures.has(building_id)


# ============================================================================
# Registry
# ============================================================================

static func _ensure_init() -> void:
    if _initialized:
        return

    var vanguard := FactionDef.new()
    vanguard.id = &"vanguard"
    vanguard.display_name = "Vanguard Combine"
    vanguard.description = "Industrial heavy armour doctrine: tougher, slower, and able to field the heaviest guns."
    vanguard.color = Color(0.30, 0.65, 1.00)
    vanguard.speed_mult_fx = 60293        # 0.92x speed
    vanguard.damage_mult_fx = 65536       # 1.00x damage
    vanguard.armor_mult_fx = 55706        # takes 0.85x damage
    vanguard.excluded_units = [&"stealth", &"commando"]
    vanguard.excluded_structures = []
    vanguard.powers = [&"artillery_barrage", &"orbital_strike", &"aegis_shield"]
    _register(vanguard)

    var crimson := FactionDef.new()
    crimson.id = &"crimson"
    crimson.display_name = "Crimson Pact"
    crimson.description = "Guerrilla speed doctrine: faster and harder-hitting, but lightly armoured and without the heaviest equipment."
    crimson.color = Color(1.00, 0.40, 0.30)
    crimson.speed_mult_fx = 75366         # 1.15x speed
    crimson.damage_mult_fx = 68813        # 1.05x damage
    crimson.armor_mult_fx = 72090         # takes 1.10x damage
    crimson.excluded_units = [&"heavy_tank", &"bomber"]
    crimson.excluded_structures = [&"building_turret_arty"]
    crimson.powers = [&"radar_scan", &"orbital_strike", &"aegis_shield"]
    _register(crimson)

    _initialized = true


static func _register(def: FactionDef) -> void:
    _registry[def.id] = def
    _order.append(def.id)