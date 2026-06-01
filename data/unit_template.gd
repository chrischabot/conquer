# UnitTemplate — the immutable blueprint for a unit type. SAGE's `ThingTemplate`.
#
# A live `Entity` carries a reference to one of these (never mutated at runtime);
# its modules are reconstructed by ModuleFactory from `modules`.
#
# Designers author these as `.tres` files (or, in early phases, programmatically
# via sim/templates.gd). A whole new unit is added by writing one of these +
# referenced WeaponDef / ArmorDef + ModuleConfig — no recompile, which is
# exactly why the originals are still modded today.

class_name UnitTemplate
extends Resource

@export var id: StringName
@export var display_name: String = ""

@export var max_health: int = 100

@export var armor: ArmorDef
@export var primary_weapon: WeaponDef

# Ordered list of modules. ORDER MATTERS — modules tick in the order listed,
# which is part of the determinism contract.
@export var modules: Array[ModuleConfig] = []

# Locomotor speed in 16.16 fixed-point per logic tick. Default 4096 = 0.0625
# cells per tick = 1.875 cells/sec at 30 Hz. Buildings set this to 0.
@export var locomotor_speed_fx: int = 4096

# ---- Combat / balance model (05_Balance_Model.md §2) -------------------------
# Armor class — indexes the warhead-vs-armor matrix in sim/balance.gd.
# 0=INFANTRY, 1=LIGHT, 2=HEAVY, 3=STRUCTURE, 4=WALL (see data/armor_class.gd).
@export var armor_class: int = 0
# Sight range in cells (target acquisition cap; future fog of war).
@export var sight_range_cells: int = 4
# Aircraft flag — only weapons with targets_air can hit this unit.
@export var is_aircraft: bool = false
# Naval flag — vessels move only on water (naval path domain) and naval
# structures (the Shipyard) must be placed on water cells.
@export var is_naval: bool = false
# Stealth flag — undetected stealthy units cannot be targeted and are hidden
# from enemies (Part 9 follow-up).
@export var is_stealthy: bool = false
# Detector flag — reveals stealthy enemies within this unit's sight range.
@export var is_detector: bool = false

# Turret / hull facing constraint (TD TURRET.CPP analog): facing steps (of 8)
# this unit may rotate per tick while aiming. 0 = instant (no constraint —
# infantry, aircraft and legacy scenarios). Armed entities with a non-zero
# value must face their target before firing.
@export var turn_rate_per_tick: int = 0

# ---- Economy / production ---------------------------------------------------
# Cost to build (in player credits).
@export var cost: int = 0
# Time to build (logic ticks at 30 Hz).
@export var build_time_ticks: int = 0
# Tech tier required (1=basic, 2=Research-Center unlock, 3=fully upgraded).
@export var tech_level_required: int = 1

# For factories: list of unit_type ids this building can produce.
@export var produces: Array[StringName] = []

# Power-plant accounting (positive on power plants, negative-meaning drain on
# consumers). The sim totals these per player on every tick.
@export var power_generated: int = 0
@export var power_drain: int = 0

# Credit storage this structure contributes (TD silo mechanic). The sim totals
# these per player every tick; harvester deposits are clamped at the total.
@export var storage_capacity: int = 0

# Building footprint: square side length in cells (buildings only). Stamped
# into the PathGrid on spawn and used by placement validation. Default 2;
# HQ uses 3, walls/gates/silos/turrets use 1.
@export var footprint: int = 2

# Garrison capacity: how many infantry this structure can hold.
# 0 = not garrisonable. Garrisoned structures fire at nearby enemies and are
# controlled by the garrisoning player until emptied.
@export var garrison_capacity: int = 0

# For resource-field entities: starting credits available to harvesters.
@export var initial_resources: int = 0