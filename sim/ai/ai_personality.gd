# AIPersonality — the data behind a skirmish AI's strategic flavour (Part 12 v2).
#
# This is the roadmap's "data-driven BuildList / TeamTemplate Resources": the
# build list, the per-factory unit composition rotations, the upgrade order and
# a few pacing modifiers live here as data. AIPlayer consumes a personality and
# never hard-codes content; adding a new AI flavour is a new entry in
# sim/ai/ai_personalities.gd (or a .tres), no code changes.

class_name AIPersonality
extends Resource

@export var id: StringName
@export var display_name: String = ""

# Build list entries: [structure id (StringName), desired total count (int),
# minimum own tech tier (int)]. Walked in order by the construction manager.
@export var build_list: Array = []

# Unit composition rotations per producing structure.
@export var barracks_mix: Array[StringName] = []
@export var factory_mix: Array[StringName] = []
@export var air_mix: Array[StringName] = []
@export var naval_mix: Array[StringName] = []
@export var navy_cap: int = 3

# Research Centre upgrade order.
@export var upgrade_order: Array[StringName] = []

# Attack team templates: preferred squad compositions, each a Dictionary of
# unit id -> count. The attack manager fills the first satisfiable template
# from idle units; an empty list falls back to a generic wave.
@export var attack_team_templates: Array = []

# Pacing modifiers applied on top of the difficulty preset.
@export var attack_wave_size_bonus: int = 0          # added to the difficulty wave size (min 4)
@export var attack_cooldown_scale_fx: int = 65536    # 16.16 multiplier on the wave cooldown
@export var defend_radius_bonus_cells: int = 0       # added to the defense radius