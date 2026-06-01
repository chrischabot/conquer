# Player — per-faction economy + tech + upgrade state on the SimulationServer.
#
# One Player per faction id. SimulationServer.get_player(id) returns the
# Player for that faction or null. All mutations happen in the sim during
# its fixed tick, so determinism is preserved.

class_name Player
extends RefCounted

var id: int = 0
var credits: int = 0
var power_generated: int = 0
var power_drain: int = 0
# Total credit storage from owned structures (TD silo mechanic). Harvester
# deposits above this are lost ("silos needed"). Recomputed every tick.
var credit_capacity: int = 0
var tech_level: int = 1   # 1 = basic, 2 = research-centre unlock, 3 = upgraded
var name: String = ""

# Set of researched upgrade ids → true. ResearchUpdate writes to this on
# upgrade completion. Modules consult it (or, more efficiently, the precomputed
# bonus_fx multipliers below) on each relevant tick.
var researched_upgrades: Dictionary = {}

# Composed multiplicative bonuses (Fx.ONE = no change). Updated by
# ResearchUpdate when an upgrade completes:
#   speed_bonus_fx  *= upgrade.speed_mult
#   damage_bonus_fx *= upgrade.damage_mult
#   armor_bonus_fx  *= upgrade.armor_mult
const FX_ONE: int = 65536
var speed_bonus_fx: int = FX_ONE
var damage_bonus_fx: int = FX_ONE
var armor_bonus_fx: int = FX_ONE

# Income multiplier applied to harvester deposits (the "brutal" AI tier's
# resource cheat; 1.0 = fair play).
var income_bonus_fx: int = FX_ONE

# Combat scoreboard (incremented by CombatUpdate).
var kills: int = 0
var losses: int = 0

# Match statistics for the end-of-game score screen (stat-only; not in the CRC).
var units_built: int = 0
var structures_built: int = 0
var credits_harvested: int = 0

# Faction (Part 15). Empty = no faction (all units available, no doctrine
# modifiers) so existing scenarios and tests are unaffected.
var faction_id: StringName = &""

# Special-power charge state: power_id -> accumulated charge ticks.
var power_charges: Dictionary = {}


func _init(id_in: int = 0, starting_credits: int = 0, display_name: String = "") -> void:
    id = id_in
    credits = starting_credits
    name = display_name


# Convenience: total available power (generated minus drained).
func power_surplus() -> int:
    return power_generated - power_drain


# True if this player currently has enough power to run all consumers.
func has_sufficient_power() -> bool:
    return power_generated >= power_drain