# MapGenParams — inputs for one map generation run.
#
# Size presets follow CnC_Godot_Proposal/06_Map_Generation.md §6.2:
#   Small 96 (2P), Medium 128 (2-4P), Large 192 (4-6P), Extra-Large 256 (6-8P).

class_name MapGenParams
extends RefCounted

const SIZE_SMALL: int  = 96
const SIZE_MEDIUM: int = 128
const SIZE_LARGE: int  = 192
const SIZE_XLARGE: int = 256

var seed_value: int = 1
var cells: int = SIZE_MEDIUM
var players: int = 2
var biome_id: StringName = &"plains"


func _init(
    seed_in: int = 1, cells_in: int = SIZE_MEDIUM,
    players_in: int = 2, biome_in: StringName = &"plains"
) -> void:
    seed_value = seed_in
    cells = cells_in
    players = clampi(players_in, 2, 8)
    biome_id = biome_in


# Smallest preset that comfortably fits the player count.
static func size_for_players(n: int) -> int:
    if n <= 2:
        return SIZE_SMALL
    if n <= 4:
        return SIZE_MEDIUM
    if n <= 6:
        return SIZE_LARGE
    return SIZE_XLARGE


static func size_name(cells_in: int) -> String:
    match cells_in:
        SIZE_SMALL:  return "Small"
        SIZE_MEDIUM: return "Medium"
        SIZE_LARGE:  return "Large"
        SIZE_XLARGE: return "Extra-Large"
    return "%dx%d" % [cells_in, cells_in]