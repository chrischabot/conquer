# FactionDef — one playable faction as data (Part 15).
#
# A faction is a doctrine (multiplicative speed/damage/armor modifiers composed
# into the owning player's bonus pipeline at match setup), a set of unit and
# structure exclusions (asymmetry: what this faction cannot build), and its
# signature special powers. An empty/absent faction means "no faction": every
# unit available, no modifiers — which keeps all pre-faction scenarios intact.

class_name FactionDef
extends Resource

@export var id: StringName
@export var display_name: String = ""
@export var description: String = ""

# Faction colour for UI accents (presentation only).
@export var color: Color = Color(0.7, 0.7, 0.7)

# Doctrine multipliers in 16.16 fixed-point (65536 = 1.0 = no change).
# armor_mult below 1.0 means the faction takes LESS damage.
@export var speed_mult_fx: int = 65536
@export var damage_mult_fx: int = 65536
@export var armor_mult_fx: int = 65536

# Roster asymmetry: units / structures this faction cannot build.
@export var excluded_units: Array[StringName] = []
@export var excluded_structures: Array[StringName] = []

# Signature special powers (empty = all generic powers available).
@export var powers: Array[StringName] = []