# ModLoader — data-mod discovery and application (Part 15).
#
# A mod is a directory containing `mod.json`:
#
#   {
#     "name": "My Balance Mod",
#     "version": "1.0",
#     "enabled": true,
#     "unit_overrides": {
#       "rifleman": { "cost": 75, "max_health": 60 },
#       "scout_buggy": { "locomotor_speed_fx": 5000, "weapon_damage": 20 }
#     }
#   }
#
# Mods are discovered under `res://mods/` (shipped samples) and `user://mods/`
# (player-installed). Only mods with "enabled": true are applied; application
# rewrites the live Templates registry, so it happens once at startup before
# any simulation is built. In multiplayer every peer must run the same mods —
# a mismatch is caught by the lockstep CRC comparison as a desync.
#
# Per-user enable/disable overrides are persisted to user://mods_enabled.json
# (the lobby MODS panel writes them); they take precedence over the
# manifest's "enabled" flag.
#
# .tres data packs: a mod may carry a `templates/` folder of UnitTemplate
# resources. Each is registered into the live registry — an existing id
# replaces that template, a new id adds a brand-new unit/structure.
#
# Supported override fields: max_health, cost (build time follows), 
# locomotor_speed_fx, sight_range_cells, tech_level_required, weapon_damage,
# weapon_range_cells, weapon_reload_ticks.

class_name ModLoader
extends RefCounted

const MOD_ROOTS: Array[String] = ["res://mods", "user://mods"]
const ENABLED_OVERRIDES_PATH: String = "user://mods_enabled.json"


# Find every mod manifest. Returns parsed dictionaries (with "_path" added),
# enabled or not.
static func discover() -> Array:
    var found: Array = []
    for root in MOD_ROOTS:
        var dir := DirAccess.open(root)
        if dir == null:
            continue
        dir.list_dir_begin()
        var entry: String = dir.get_next()
        while entry != "":
            if dir.current_is_dir() and not entry.begins_with("."):
                var json_path: String = root + "/" + entry + "/mod.json"
                if FileAccess.file_exists(json_path):
                    var f := FileAccess.open(json_path, FileAccess.READ)
                    if f != null:
                        var parsed = JSON.parse_string(f.get_as_text())
                        f.close()
                        if parsed is Dictionary:
                            parsed["_path"] = json_path
                            found.append(parsed)
            entry = dir.get_next()
        dir.list_dir_end()
    return found


# ---- Per-user enable/disable overrides -----------------------------------------

static func load_enabled_overrides() -> Dictionary:
    if not FileAccess.file_exists(ENABLED_OVERRIDES_PATH):
        return {}
    var f := FileAccess.open(ENABLED_OVERRIDES_PATH, FileAccess.READ)
    if f == null:
        return {}
    var parsed = JSON.parse_string(f.get_as_text())
    f.close()
    return parsed if parsed is Dictionary else {}


static func set_enabled(mod_name: String, enabled: bool) -> void:
    var overrides: Dictionary = load_enabled_overrides()
    overrides[mod_name] = enabled
    var f := FileAccess.open(ENABLED_OVERRIDES_PATH, FileAccess.WRITE)
    if f != null:
        f.store_string(JSON.stringify(overrides))
        f.close()


# Whether a discovered mod manifest is enabled, honouring the user override.
static func is_enabled(mod: Dictionary) -> bool:
    var overrides: Dictionary = load_enabled_overrides()
    var mod_name: String = String(mod.get("name", mod.get("_path", "")))
    if overrides.has(mod_name):
        return bool(overrides[mod_name])
    return bool(mod.get("enabled", false))


# Apply every enabled mod to the live template registry. Returns the names of
# the mods that were applied (for logging / the lobby).
static func apply_all() -> Array:
    var applied: Array = []
    for mod in discover():
        if not is_enabled(mod):
            continue
        apply(mod)
        applied.append(String(mod.get("name", mod.get("_path", "unnamed mod"))))
    return applied


# Apply one parsed mod manifest to the live template registry.
static func apply(mod: Dictionary) -> void:
    var overrides = mod.get("unit_overrides", {})
    if overrides is Dictionary:
        for template_id in overrides.keys():
            var fields = overrides[template_id]
            if not (fields is Dictionary):
                continue
            var tmpl: UnitTemplate = Templates.get_template(StringName(String(template_id)))
            if tmpl == null:
                continue
            apply_overrides_to(tmpl, fields)
    # .tres data pack: register every UnitTemplate resource in templates/.
    var manifest_path: String = String(mod.get("_path", ""))
    if not manifest_path.is_empty():
        apply_template_pack(manifest_path.get_base_dir() + "/templates")


# Register every .tres UnitTemplate found in `dir_path` (a mod's data pack).
# Returns the number of templates registered.
static func apply_template_pack(dir_path: String) -> int:
    var dir := DirAccess.open(dir_path)
    if dir == null:
        return 0
    var registered: int = 0
    var names: Array = []
    dir.list_dir_begin()
    var entry: String = dir.get_next()
    while entry != "":
        if not dir.current_is_dir() and (entry.ends_with(".tres") or entry.ends_with(".res")):
            names.append(entry)
        entry = dir.get_next()
    dir.list_dir_end()
    names.sort()
    for file_name in names:
        var res = ResourceLoader.load(dir_path + "/" + file_name)
        if res is UnitTemplate and Templates.register_template(res):
            registered += 1
    return registered


# Apply override fields to a single template (also used directly by the tests
# against throwaway templates so the shared registry is never mutated there).
static func apply_overrides_to(tmpl: UnitTemplate, fields: Dictionary) -> void:
    if tmpl == null:
        return
    if fields.has("max_health"):
        tmpl.max_health = int(fields["max_health"])
    if fields.has("cost"):
        tmpl.cost = int(fields["cost"])
        tmpl.build_time_ticks = Balance.build_ticks_for_cost(tmpl.cost)
    if fields.has("locomotor_speed_fx"):
        tmpl.locomotor_speed_fx = int(fields["locomotor_speed_fx"])
    if fields.has("sight_range_cells"):
        tmpl.sight_range_cells = int(fields["sight_range_cells"])
    if fields.has("tech_level_required"):
        tmpl.tech_level_required = clampi(int(fields["tech_level_required"]), 1, 3)
    if tmpl.primary_weapon != null:
        if fields.has("weapon_damage"):
            tmpl.primary_weapon.primary_damage = int(fields["weapon_damage"])
        if fields.has("weapon_range_cells"):
            tmpl.primary_weapon.attack_range_cells = int(fields["weapon_range_cells"])
        if fields.has("weapon_reload_ticks"):
            tmpl.primary_weapon.reload_ticks = int(fields["weapon_reload_ticks"])