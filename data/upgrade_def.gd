# UpgradeDef — research-completable stat upgrade.
#
# Each upgrade applies three multiplicative modifiers to the owning player's
# global bonus state when it completes:
#
#   player.speed_bonus_fx  *= speed_mult
#   player.damage_bonus_fx *= damage_mult
#   player.armor_bonus_fx  *= armor_mult
#
# All multipliers are in 16.16 fixed-point (65536 = 1.0 = no change).
# Modules that read these bonuses (LocomotorUpdate consults speed_bonus_fx;
# weapons/armor will consult their counterparts in Phase 1 combat) honour the
# multiplier via Fx.mul on every relevant tick.

class_name UpgradeDef
extends Resource

@export var id: StringName
@export var display_name: String = ""

@export var cost: int = 1000
@export var research_time_ticks: int = 600    # 20 s at 30 Hz
@export var tech_level_required: int = 1

@export var speed_mult: int = 65536    # Fx.ONE = 1.0
@export var damage_mult: int = 65536
@export var armor_mult: int = 65536    # <1.0 means stronger armor (less damage taken)