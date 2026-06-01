# WeaponDef — weapon stat line (subset of SAGE's WeaponTemplate, with values
# scaled per CnC_Godot_Proposal/05_Balance_Model.md §2.6).
#
# A weapon is: damage per shot, a damage type (warhead) that indexes the
# Balance.MATRIX armor table, a range in cells, a rate of fire in 30 Hz ticks,
# and air/ground targeting masks. CombatUpdate consumes all of these.

class_name WeaponDef
extends Resource

@export var id: StringName

# Damage per shot (raw, before the warhead x armor matrix).
@export var primary_damage: int = 10
# Warhead — see data/damage_type.gd. Indexes Balance.MATRIX.
@export var damage_type: int = 0

# Range in *cells* (1 cell = Fx.ONE world units).
@export var attack_range_cells: int = 4

# Rate of fire: ticks between shots at 30 Hz (TD ROF x 2 keeps the same
# real-world cadence as the originals).
@export var reload_ticks: int = 30
@export var clip_size: int = 1

# Targeting masks (data-driven replacement for TD's hard-coded cases).
# Aircraft entities (UnitTemplate.is_aircraft) can only be hit by weapons
# with targets_air; ground entities only by weapons with targets_ground.
@export var targets_ground: bool = true
@export var targets_air: bool = false

# Warhead spread factor for area-damage falloff (TD SpreadFactor).
# Only consulted when damage is applied with a non-zero distance.
@export var spread_factor: int = 6

# Splash radius in cells (0 = single-target). Splash applies the warhead to
# every valid victim within the radius with distance falloff.
@export var splash_radius_cells: int = 0

# Projectile travel speed in 16.16 cells per tick (0 = instant hit). Non-zero
# weapons launch a delayed impact resolved by the sim's projectile pass.
@export var projectile_speed_fx: int = 0

# Shots carried before the unit must rearm (0 = unlimited). Used by aircraft:
# when the magazine empties, CombatUpdate sends the unit back to an own
# airfield to reload.
@export var ammo_capacity: int = 0


func attack_range_fx() -> int:
    return Fx.from_int(attack_range_cells)