# MissionDef — one campaign mission as data (Part 14).
#
# A mission is: a fixed map (seed/biome/size), briefing text, starting credits,
# an optional AI opponent, a list of starting forces placed relative to the
# player or enemy spawn point, and a set of script rules (built by Campaign
# from the generated map). Campaign.setup_mission() turns a MissionDef into a
# populated, scripted SimulationServer — the same call is used by the playable
# demo and by the headless tests.

class_name MissionDef
extends RefCounted

var id: StringName
var title: String = ""
var briefing: String = ""

# Fixed map parameters (deterministic: the same mission always plays on the
# same map).
var map_seed: int = 1
var map_biome: StringName = &"plains"
var map_cells: int = 96

var player_credits: int = 4000
var enemy_credits: int = 4000

# AI opponent: -1 = none (fully scripted enemy), otherwise an AIDifficulty level.
var ai_difficulty: int = -1
var ai_personality: StringName = &"balanced"

# Scripted missions normally drive victory/defeat themselves.
var use_default_victory: bool = false

# Starting forces: [{ "template": StringName, "dx": int, "dy": int,
#   "owner": int, "tag": String (optional), "at_enemy": bool (optional) }]
# Offsets are cells relative to the player spawn (or the enemy spawn when
# at_enemy is true).
var starting_forces: Array = []


func generate_map() -> MapData:
    return MapGenerator.generate(MapGenParams.new(map_seed, map_cells, 2, map_biome))