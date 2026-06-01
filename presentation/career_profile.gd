# CareerProfile — persistent local career statistics (Part 19 / 1.2).
#
# A released-RTS convention: the shell remembers how many matches the player
# has fought and won. Stored in user://profile.json; recorded by the game
# world at the end of single-player matches (replays and spectated matches do
# not count) and shown as a summary line in the lobby.

class_name CareerProfile
extends RefCounted

const SAVE_PATH: String = "user://profile.json"

static var _cached: Dictionary = {}


static func load_profile() -> Dictionary:
    if not _cached.is_empty():
        return _cached
    var out: Dictionary = {"matches": 0, "wins": 0, "losses": 0}
    if FileAccess.file_exists(SAVE_PATH):
        var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
        if f != null:
            var parsed = JSON.parse_string(f.get_as_text())
            f.close()
            if parsed is Dictionary:
                for k in out.keys():
                    out[k] = int(parsed.get(k, 0))
    _cached = out
    return out


static func record(won: bool) -> void:
    var p: Dictionary = load_profile().duplicate(true)
    p["matches"] = int(p["matches"]) + 1
    if won:
        p["wins"] = int(p["wins"]) + 1
    else:
        p["losses"] = int(p["losses"]) + 1
    _cached = p
    var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
    if f != null:
        f.store_string(JSON.stringify(p))
        f.close()


static func summary() -> String:
    var p: Dictionary = load_profile()
    if int(p["matches"]) == 0:
        return "Career: no matches played yet"
    return "Career: %d matches · %d victories · %d defeats" % [
        int(p["matches"]), int(p["wins"]), int(p["losses"])]