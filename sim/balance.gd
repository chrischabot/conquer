# Balance — the single source of truth for gameplay numbers and formulas.
#
# Everything here is derived from the original C&C source data documented in
# CnC_Godot_Proposal/05_Balance_Model.md:
#   * Damage matrix + formula  : TD COMBAT.CPP::Modify_Damage + CONST.CPP Warheads[]
#   * Min/Max damage clamps    : RA RULES.CPP (MinDamage=1, MaxDamage=1000)
#   * Build time = cost        : TD TECHNO.CPP::Time_To_Build (cost ticks)
#   * Power-scaled production  : TD FACTORY.CPP::Start (power fraction clamp),
#                                softened from a 16x worst case to 4x
#   * Harvester economics      : TD UNIT.CPP harvest logic + RA RULES.CPP
#                                (BailCount=28, bail value 25)
#   * Refund / repair          : RA RULES.CPP (RefundPercent=50%, RepairStep=5,
#                                RepairPercent=25%)
#
# All values are plain ints or 16.16 fixed-point (Fx.ONE = 65536 = 1.0).
# The sim never uses floats; designers re-balance the game by editing this file
# and sim/templates.gd only.

class_name Balance
extends RefCounted

# ---------------------------------------------------------------------------
# Damage clamps (RA RULES.CPP)
# ---------------------------------------------------------------------------

const MIN_DAMAGE: int = 1
const MAX_DAMAGE: int = 1000

# ---------------------------------------------------------------------------
# Warhead x armor matrix.
#
# Rows are DamageType (DEFAULT=small arms, EXPLOSION=HE, FLAME, KINETIC=AP,
# PIERCING=sniper, UNRESISTABLE), columns are ArmorClass
# (INFANTRY, LIGHT, HEAVY, STRUCTURE, WALL).
#
# Coefficients are 16.16 fixed-point and use TD's exact byte fractions
# (0xFF~=100% -> 65536, 0xE0=87.5% -> 57344, 0xC0=75% -> 49152,
#  0xB0=68.75% -> 45056, 0x90=56.25% -> 36864, 0x80=50% -> 32768,
#  0x40=25% -> 16384, 0x08=3.125% -> 2048).
# ---------------------------------------------------------------------------

const MATRIX: Array = [
    # DEFAULT (small arms — TD WARHEAD_SA)
    #  INFANTRY  LIGHT   HEAVY   STRUCTURE  WALL
    [   65536,   36864,  16384,  32768,     16384 ],
    # EXPLOSION (high explosive — TD WARHEAD_HE)
    [   57344,   36864,  16384,  49152,     65536 ],
    # FLAME (TD WARHEAD_FIRE)
    [   57344,   45056,  16384,  65536,     32768 ],
    # KINETIC (armor piercing — TD WARHEAD_AP)
    [   16384,   49152,  65536,  49152,     32768 ],
    # PIERCING (sniper / hollow point — TD WARHEAD_HOLLOW_POINT)
    [   65536,    2048,   2048,   2048,      2048 ],
    # UNRESISTABLE (TD WARHEAD_LASER generalised — bypasses armor)
    [   65536,   65536,  65536,  65536,     65536 ],
]


static func matrix_coef(damage_type: int, armor_class: int) -> int:
    if damage_type < 0 or damage_type >= MATRIX.size():
        return Fx.ONE
    var row: Array = MATRIX[damage_type]
    if armor_class < 0 or armor_class >= row.size():
        return Fx.ONE
    return int(row[armor_class])


# ---------------------------------------------------------------------------
# The damage formula.
#
# Mirrors TD Modify_Damage:
#   damage = raw * Modifier[armor]            (warhead x armor)
#   damage >>= clamp(distance >> spread, 0, 16)  (area falloff; 0 for direct fire)
# plus the RA MinDamage/MaxDamage clamps and the player-level firepower /
# armor multipliers (RA difficulty biases / Generals veterancy & upgrades).
#
#   raw_damage             plain int (weapon damage, e.g. 25)
#   damage_type            DamageType constant
#   armor_class            ArmorClass constant
#   attacker_damage_bonus  16.16 multiplier (player.damage_bonus_fx), 65536 = x1
#   defender_armor_bonus   16.16 multiplier (player.armor_bonus_fx), <65536 = tougher
#   distance_cells_fx      16.16 distance from impact centre (0 for a direct hit)
#   spread_factor          warhead spread (TD SpreadFactor); larger = gentler falloff
# ---------------------------------------------------------------------------

static func modify_damage(
    raw_damage: int,
    damage_type: int,
    armor_class: int,
    attacker_damage_bonus_fx: int = Fx.ONE,
    defender_armor_bonus_fx: int = Fx.ONE,
    distance_cells_fx: int = 0,
    spread_factor: int = 6
) -> int:
    if raw_damage <= 0:
        return 0
    var coef: int = Fx.ONE
    if damage_type != DamageType.UNRESISTABLE:
        coef = matrix_coef(damage_type, armor_class)
    if coef <= 0:
        return 0

    # Firepower bonus, then warhead-vs-armor, then defender armor bonus.
    var dmg: int = (raw_damage * attacker_damage_bonus_fx) >> Fx.SHIFT
    dmg = (dmg * coef) >> Fx.SHIFT
    dmg = (dmg * defender_armor_bonus_fx) >> Fx.SHIFT

    # Distance falloff (TD: distance is in leptons = cells/256).
    if distance_cells_fx > 0:
        var distance_leptons: int = distance_cells_fx >> 8
        var shift: int = distance_leptons >> spread_factor
        if shift > 16:
            shift = 16
        if shift > 0:
            dmg = dmg >> shift

    # RA clamps. raw>0 and coef>0 here, so the floor applies.
    if dmg < MIN_DAMAGE:
        dmg = MIN_DAMAGE
    if dmg > MAX_DAMAGE:
        dmg = MAX_DAMAGE
    return dmg


# ---------------------------------------------------------------------------
# Production (TD TECHNO.CPP::Time_To_Build + FACTORY.CPP::Start)
# ---------------------------------------------------------------------------

# TD: build time in ticks equals the credit cost (at 15 Hz). We keep the
# cost-proportional shape at 30 Hz, i.e. twice the original pacing:
# a 600-credit Light Tank builds in 20 s, a 100-credit Rifleman in 3.3 s.
static func build_ticks_for_cost(cost: int) -> int:
    return cost if cost > 1 else 1


# Production progresses in quarter-tick units so low power slows the factory
# without floats. Full power -> 4 units/tick. Starved power scales down
# proportionally and clamps at 1 unit/tick (4x slower; TD's clamp allowed a
# brutal 16x — see 05_Balance_Model.md §2.4 for why we soften it).
const PRODUCTION_FULL_RATE: int = 4
const PRODUCTION_MIN_RATE: int  = 1


static func production_rate(power_generated: int, power_drain: int) -> int:
    if power_drain <= 0 or power_generated >= power_drain:
        return PRODUCTION_FULL_RATE
    if power_generated <= 0:
        return PRODUCTION_MIN_RATE
    var rate: int = (PRODUCTION_FULL_RATE * power_generated) / power_drain
    if rate < PRODUCTION_MIN_RATE:
        rate = PRODUCTION_MIN_RATE
    if rate > PRODUCTION_FULL_RATE:
        rate = PRODUCTION_FULL_RATE
    return rate


# Refund fraction when selling / cancelling (RA RefundPercent = 50%).
const REFUND_PERCENT_FX: int = 32768

# Repair model (RA): 5 HP per repair step at 25% of proportional cost.
# Reserved for the repair feature in a later phase.
const REPAIR_STEP_HP: int = 5
const REPAIR_PERCENT_FX: int = 16384


# ---------------------------------------------------------------------------
# Harvesting economy (TD UNIT.CPP + RA RULES.CPP)
# ---------------------------------------------------------------------------

const BAIL_VALUE_CREDITS: int = 25          # TD Tiberium bail value
const BAIL_COUNT: int = 28                  # RA BailCount — bails per full load
const HARVESTER_FULL_LOAD: int = BAIL_VALUE_CREDITS * BAIL_COUNT   # 700 credits

const GATHER_TICKS_PER_BAIL: int = 10       # 1 bail / 10 ticks -> full load ~9.3 s
const UNLOAD_TICKS: int = 60                # 2 s docked at the refinery

const RESOURCE_FIELD_CREDITS: int = 3000    # ~4 full loads per field