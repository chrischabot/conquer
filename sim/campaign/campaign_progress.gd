# CampaignProgress — campaign completion persistence (Part 17 backlog).
#
# Stores the set of completed mission ids in user://campaign_progress.json.
# Pure meta-game state: the lobby reads it to lock/unlock missions and mark
# completed ones, and the game world writes it when a campaign mission is won.
# It never influences an in-progress simulation, so determinism is unaffected.

class_name CampaignProgress
extends RefCounted

const SAVE_PATH: String = "user://campaign_progress.json"


static func load_completed() -> Dictionary:
    if not FileAccess.file_exists(SAVE_PATH):
        return {}
    var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
    if f == null:
        return {}
    var parsed = JSON.parse_string(f.get_as_text())
    f.close()
    var out: Dictionary = {}
    if parsed is Dictionary:
        for k in parsed.get("completed", []):
            out[StringName(String(k))] = true
    return out


static func mark_complete(mission_id: StringName) -> void:
    if mission_id == &"":
        return
    var done: Dictionary = load_completed()
    done[mission_id] = true
    var ids: Array = []
    for k in done.keys():
        ids.append(String(k))
    ids.sort()
    var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
    if f != null:
        f.store_string(JSON.stringify({"completed": ids}))
        f.close()


static func is_completed(mission_id: StringName) -> bool:
    return load_completed().has(mission_id)


# A mission is unlocked when it is the first mission of the campaign or its
# predecessor in the campaign order has been completed.
static func is_unlocked(mission_id: StringName) -> bool:
    var order: Array = Campaign.all_ids()
    var idx: int = order.find(mission_id)
    if idx <= 0:
        return idx == 0
    return load_completed().has(order[idx - 1])