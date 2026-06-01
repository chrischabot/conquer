# MusicPlayer — background soundtrack playback (Part 18 / 1.1).
#
# A released RTS ships music; the CC0 packs this project bundles do not, so the
# music system is fully wired but content-optional: every .ogg/.mp3 found in
# res://art/music/ or user://music/ becomes part of a shuffled playlist played
# on the "Music" audio bus (volume controlled from the options menu). With no
# tracks installed the node stays silent and costs nothing.

class_name MusicPlayer
extends Node

const SEARCH_DIRS: Array[String] = ["res://art/music", "user://music"]

var _playlist: Array = []
var _player: AudioStreamPlayer = null
var _index: int = 0


func _ready() -> void:
    GameSettings.ensure_buses()
    _player = AudioStreamPlayer.new()
    _player.bus = "Music"
    add_child(_player)
    _player.finished.connect(_play_next)
    _scan()
    if not _playlist.is_empty():
        # Deterministic shuffle is unnecessary here — music is presentation only.
        _playlist.shuffle()
        _play_next()
        print("[music] %d soundtrack file(s) found." % _playlist.size())
    else:
        print("[music] No soundtrack installed (drop CC0 .ogg files into art/music/ or user://music/).")


func _scan() -> void:
    for dir_path in SEARCH_DIRS:
        var dir := DirAccess.open(dir_path)
        if dir == null:
            continue
        dir.list_dir_begin()
        var entry: String = dir.get_next()
        while entry != "":
            if not dir.current_is_dir():
                var lower: String = entry.to_lower()
                if lower.ends_with(".ogg") or lower.ends_with(".mp3") or lower.ends_with(".wav"):
                    _playlist.append(dir_path + "/" + entry)
            entry = dir.get_next()
        dir.list_dir_end()


func _play_next() -> void:
    if _playlist.is_empty() or _player == null:
        return
    var path: String = _playlist[_index % _playlist.size()]
    _index += 1
    var stream: AudioStream = null
    if ResourceLoader.exists(path):
        var loaded = ResourceLoader.load(path)
        if loaded is AudioStream:
            stream = loaded
    elif FileAccess.file_exists(path):
        var lower: String = path.to_lower()
        if lower.ends_with(".ogg"):
            stream = AudioStreamOggVorbis.load_from_file(path)
        elif lower.ends_with(".mp3"):
            var mp3 := AudioStreamMP3.new()
            var f := FileAccess.open(path, FileAccess.READ)
            if f != null:
                mp3.data = f.get_buffer(f.get_length())
                f.close()
                stream = mp3
        elif lower.ends_with(".wav"):
            var wav_loaded = ResourceLoader.load(path)
            if wav_loaded is AudioStream:
                stream = wav_loaded
    if stream == null:
        # Skip unreadable entries without looping forever.
        if _index < _playlist.size() * 2:
            _play_next()
        return
    _player.stream = stream
    _player.play()