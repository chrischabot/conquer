# GameSettings — persistent player settings and audio bus management
# (Part 18 / 1.1: the released-RTS shell features).
#
# Settings are stored in user://settings.json and applied at startup and
# whenever the options menu changes them:
#   * master / sfx / voice / music volumes (linear 0..1, applied to audio buses)
#   * fullscreen toggle
#   * camera pan speed multiplier
#
# The class also owns the runtime audio bus layout (SFX / Voice / Music routed
# into Master) so the mixer exists without a .tres bus layout file, and a pair
# of cross-scene statics used by the post-game flow (PLAY AGAIN restarts with
# the same lobby config, MAIN MENU forces the lobby even when PC_* environment
# configuration is present).

class_name GameSettings
extends RefCounted

const SAVE_PATH: String = "user://settings.json"

const DEFAULTS: Dictionary = {
    "master_volume": 1.0,
    "sfx_volume": 1.0,
    "voice_volume": 1.0,
    "music_volume": 0.7,
    "fullscreen": false,
    "pan_speed": 1.0,
    "language": "en",
}

const DEFAULT_KEYBINDS: Dictionary = {
    "stop": KEY_H,
    "stance": KEY_G,
    "select_army": KEY_F,
    "center_base": KEY_HOME,
    "direct_control": KEY_T,
}

# Cross-scene flow statics (survive scene reloads within the process).
static var force_menu: bool = false
static var restart_config: Dictionary = {}

static var _cached: Dictionary = {}


# ---- Persistence ---------------------------------------------------------------

static func load_settings() -> Dictionary:
    if not _cached.is_empty():
        return _cached
    var out: Dictionary = DEFAULTS.duplicate(true)
    out["keybinds"] = DEFAULT_KEYBINDS.duplicate(true)
    if FileAccess.file_exists(SAVE_PATH):
        var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
        if f != null:
            var parsed = JSON.parse_string(f.get_as_text())
            f.close()
            if parsed is Dictionary:
                for k in DEFAULTS.keys():
                    if parsed.has(k):
                        out[k] = parsed[k]
                var kb = parsed.get("keybinds", {})
                if kb is Dictionary:
                    for action in DEFAULT_KEYBINDS.keys():
                        if kb.has(action):
                            (out["keybinds"] as Dictionary)[action] = int(kb[action])
    _cached = out
    return out


static func save_settings(settings: Dictionary) -> void:
    _cached = settings.duplicate(true)
    var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
    if f != null:
        f.store_string(JSON.stringify(_cached))
        f.close()


static func get_value(key: String):
    return load_settings().get(key, DEFAULTS.get(key))


static func set_value(key: String, value) -> void:
    var s: Dictionary = load_settings().duplicate(true)
    s[key] = value
    save_settings(s)
    apply(s)


# ---- Keybinds -------------------------------------------------------------------

static func key_for(action: String) -> int:
    var kb = load_settings().get("keybinds", {})
    if kb is Dictionary and kb.has(action):
        return int(kb[action])
    return int(DEFAULT_KEYBINDS.get(action, 0))


static func set_keybind(action: String, keycode: int) -> void:
    var s: Dictionary = load_settings().duplicate(true)
    if not (s.get("keybinds") is Dictionary):
        s["keybinds"] = DEFAULT_KEYBINDS.duplicate(true)
    (s["keybinds"] as Dictionary)[action] = keycode
    save_settings(s)


static func keybind_label(action: String) -> String:
    return OS.get_keycode_string(key_for(action))


# ---- Audio buses & application --------------------------------------------------

# Make sure the SFX / Voice / Music buses exist (created at runtime so no bus
# layout resource is required) and apply the stored settings.
static func ensure_buses() -> void:
    for bus_name in ["SFX", "Voice", "Music"]:
        if AudioServer.get_bus_index(bus_name) == -1:
            AudioServer.add_bus()
            var idx: int = AudioServer.bus_count - 1
            AudioServer.set_bus_name(idx, bus_name)
            AudioServer.set_bus_send(idx, "Master")


static func apply(settings: Dictionary = {}) -> void:
    if settings.is_empty():
        settings = load_settings()
    ensure_buses()
    Locale.set_language(String(settings.get("language", "en")))
    _set_bus_volume("Master", float(settings.get("master_volume", 1.0)))
    _set_bus_volume("SFX", float(settings.get("sfx_volume", 1.0)))
    _set_bus_volume("Voice", float(settings.get("voice_volume", 1.0)))
    _set_bus_volume("Music", float(settings.get("music_volume", 0.7)))
    var fullscreen: bool = bool(settings.get("fullscreen", false))
    var window := DisplayServer.window_get_mode()
    if fullscreen and window != DisplayServer.WINDOW_MODE_FULLSCREEN:
        DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
    elif not fullscreen and window == DisplayServer.WINDOW_MODE_FULLSCREEN:
        DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


static func _set_bus_volume(bus_name: String, linear: float) -> void:
    var idx: int = AudioServer.get_bus_index(bus_name)
    if idx < 0:
        return
    linear = clampf(linear, 0.0, 1.0)
    AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
    AudioServer.set_bus_mute(idx, linear <= 0.001)