# GameAudio — presentation-side sound bank and player (Part 17 release polish).
#
# Loads Kenney CC0 audio with candidate lists (every path existence-checked, so
# a missing pack just means silence, never an error) and exposes throttled
# playback helpers:
#   * play_at(key, world_pos)   — positional one-shot (weapons, explosions)
#   * play_ui(key)              — non-positional UI feedback
#   * acknowledge_move/select() — unit voice barks with a longer cooldown
#   * victory()/defeat()        — end-of-match stings
#
# Throttling keeps dense battles from stacking dozens of identical sounds in a
# single frame. Randomised variant selection is presentation-only and never
# touches the simulation.

class_name GameAudio
extends Node

const SCIFI: String = "res://art/kenney/sci-fi-sounds/Audio/"
const IMPACT: String = "res://art/kenney/impact-sounds/Audio/"
const UI: String = "res://art/kenney/ui-audio/Audio/"
const VOICE_M: String = "res://art/kenney/voiceover-pack/Male/"
const VOICE_F: String = "res://art/kenney/voiceover-pack/Female/"

# key -> [candidate paths...]; every existing file becomes a playable variant.
const SOUND_SETS: Dictionary = {
    &"shot_small": [
        SCIFI + "laserSmall_000.ogg", SCIFI + "laserSmall_001.ogg",
        SCIFI + "laserSmall_002.ogg", SCIFI + "laserSmall_003.ogg",
    ],
    &"shot_heavy": [
        SCIFI + "laserLarge_000.ogg", SCIFI + "laserLarge_001.ogg",
        SCIFI + "laserRetro_000.ogg", SCIFI + "laserRetro_001.ogg",
    ],
    &"explosion": [
        SCIFI + "explosionCrunch_000.ogg", SCIFI + "explosionCrunch_001.ogg",
        SCIFI + "explosionCrunch_002.ogg", SCIFI + "explosionCrunch_003.ogg",
    ],
    &"impact": [
        SCIFI + "impactMetal_000.ogg", SCIFI + "impactMetal_001.ogg",
        SCIFI + "impactMetal_002.ogg", SCIFI + "impactMetal_003.ogg",
        IMPACT + "impactMetal_light_000.ogg", IMPACT + "impactMetal_light_001.ogg",
    ],
    &"place": [
        IMPACT + "impactMetal_heavy_000.ogg", IMPACT + "impactMetal_heavy_001.ogg",
        IMPACT + "impactMetal_medium_000.ogg", SCIFI + "doorClose_000.ogg",
    ],
    &"ui_click": [UI + "click1.ogg"],
    &"ui_confirm": [UI + "click3.ogg", UI + "switch1.ogg"],
    &"ack_move": [
        VOICE_M + "war_go_go_go.ogg", VOICE_M + "go.ogg",
        VOICE_F + "war_go_go_go.ogg", VOICE_F + "go.ogg",
    ],
    &"ack_select": [
        VOICE_M + "ready.ogg", VOICE_F + "ready.ogg",
        VOICE_M + "war_hold.ogg",
    ],
    &"victory": [VOICE_M + "mission_completed.ogg", VOICE_F + "mission_completed.ogg"],
    &"defeat": [VOICE_M + "mission_failed.ogg", VOICE_F + "mission_failed.ogg"],
    &"power_ready": [VOICE_F + "power_up.ogg", VOICE_M + "power_up.ogg"],
    &"objective_new": [UI + "switch1.ogg", UI + "click2.ogg"],
    &"objective_done": [VOICE_M + "objective_achieved.ogg", VOICE_F + "objective_achieved.ogg"],
    &"unit_ready": [VOICE_M + "ready.ogg", VOICE_F + "ready.ogg"],
    &"construction_done": [VOICE_F + "level_up.ogg", VOICE_M + "level_up.ogg", UI + "switch1.ogg"],
    &"under_attack": [
        VOICE_M + "war_look_out.ogg", VOICE_F + "war_look_out.ogg",
        VOICE_M + "war_call_for_backup.ogg", VOICE_F + "war_call_for_backup.ogg",
    ],
    &"low_power": [VOICE_F + "hurry_up.ogg", VOICE_M + "hurry_up.ogg", UI + "switch1.ogg"],
}

const VOICE_KEYS: Dictionary = {
    &"ack_move": true, &"ack_select": true, &"victory": true, &"defeat": true,
    &"power_ready": true, &"objective_done": true, &"unit_ready": true,
    &"construction_done": true, &"under_attack": true, &"low_power": true,
}

# Per-key minimum interval between plays (seconds).
const COOLDOWNS: Dictionary = {
    &"shot_small": 0.07,
    &"shot_heavy": 0.10,
    &"explosion": 0.12,
    &"impact": 0.09,
    &"place": 0.2,
    &"ack_move": 1.6,
    &"ack_select": 1.2,
    &"power_ready": 4.0,
    &"objective_done": 2.0,
    &"unit_ready": 3.0,
    &"construction_done": 3.0,
    &"under_attack": 9.0,
    &"low_power": 20.0,
}

const MAX_ACTIVE_3D: int = 24

var _streams: Dictionary = {}      # key -> Array[AudioStream]
var _last_play_ms: Dictionary = {} # key -> int
var _rng := RandomNumberGenerator.new()
var _loaded_count: int = 0


func _ready() -> void:
    _rng.randomize()
    GameSettings.ensure_buses()
    var empty_keys: Array = []
    for key in SOUND_SETS.keys():
        var variants: Array = []
        for path in SOUND_SETS[key]:
            var s: AudioStream = _load_stream(path)
            if s != null:
                variants.append(s)
        _streams[key] = variants
        _loaded_count += variants.size()
        if variants.is_empty():
            empty_keys.append(String(key))
    print("[game_audio] %d CC0 sound variants loaded across %d keys." % [_loaded_count, SOUND_SETS.size()])
    if not empty_keys.is_empty():
        print("[game_audio] No audio found for keys: %s (run scripts/fetch_starter_assets.sh)" % ", ".join(empty_keys))


# Load a sound through the import system when available, or straight from the
# .ogg file on disk otherwise (downloaded packs work even before an editor
# import pass has generated their .import sidecars).
func _load_stream(path: String) -> AudioStream:
    if ResourceLoader.exists(path):
        var s = ResourceLoader.load(path)
        if s is AudioStream:
            return s
    if path.ends_with(".ogg") and FileAccess.file_exists(path):
        var ogg := AudioStreamOggVorbis.load_from_file(path)
        if ogg != null:
            return ogg
    return null


func has_sounds() -> bool:
    return _loaded_count > 0


# ---- Playback helpers ----------------------------------------------------------

func _pick(key: StringName) -> AudioStream:
    var variants: Array = _streams.get(key, [])
    if variants.is_empty():
        return null
    return variants[_rng.randi_range(0, variants.size() - 1)]


func _cooldown_ok(key: StringName) -> bool:
    var now: int = Time.get_ticks_msec()
    var min_gap: int = int(float(COOLDOWNS.get(key, 0.05)) * 1000.0)
    if now - int(_last_play_ms.get(key, -100000)) < min_gap:
        return false
    _last_play_ms[key] = now
    return true


# Positional one-shot at a world position.
func play_at(key: StringName, world_pos: Vector3, volume_db: float = 0.0) -> void:
    if not _cooldown_ok(key):
        return
    var stream: AudioStream = _pick(key)
    if stream == null:
        return
    var active: int = 0
    for c in get_children():
        if c is AudioStreamPlayer3D:
            active += 1
    if active >= MAX_ACTIVE_3D:
        return
    var p := AudioStreamPlayer3D.new()
    p.stream = stream
    p.position = world_pos
    p.volume_db = volume_db
    p.unit_size = 14.0
    p.max_db = 3.0
    p.attenuation_filter_cutoff_hz = 12000
    p.bus = "Voice" if VOICE_KEYS.has(key) else "SFX"
    add_child(p)
    p.finished.connect(p.queue_free)
    p.play()


# Non-positional UI / voice playback.
func play_ui(key: StringName, volume_db: float = 0.0) -> void:
    if not _cooldown_ok(key):
        return
    var stream: AudioStream = _pick(key)
    if stream == null:
        return
    var p := AudioStreamPlayer.new()
    p.stream = stream
    p.volume_db = volume_db
    p.bus = "Voice" if VOICE_KEYS.has(key) else "SFX"
    add_child(p)
    p.finished.connect(p.queue_free)
    p.play()


func acknowledge_move() -> void:
    play_ui(&"ack_move", -4.0)


func acknowledge_select() -> void:
    play_ui(&"ack_select", -6.0)


func victory_sting() -> void:
    play_ui(&"victory", 1.0)


func defeat_sting() -> void:
    play_ui(&"defeat", 1.0)


# Weapon report keyed by the warhead type carried in the sim's fire events.
func play_weapon(damage_type: int, world_pos: Vector3) -> void:
    match damage_type:
        DamageType.KINETIC, DamageType.EXPLOSION:
            play_at(&"shot_heavy", world_pos, -2.0)
        _:
            play_at(&"shot_small", world_pos, -5.0)