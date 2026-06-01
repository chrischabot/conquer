# ArmorDef — damage-type × multiplier matrix.
#
# Direct mirror of SAGE's `ArmorTemplate::m_damageCoefficient[DAMAGE_NUM_TYPES]`.
# Multipliers are stored in 16.16 fixed-point so `Fx.mul` keeps the math integer.
#
# Authoring: as Godot inspector fields, or as a .tres file under data/templates/.
# Hot-reload "just works" because Godot reloads Resources on save.

class_name ArmorDef
extends Resource

# Per-damage-type multiplier in 16.16 fixed-point. 65536 = 1.0 = full damage.
# Missing keys fall through to `default_coefficient`.
@export var coefficients: Dictionary = {}

# Fallback for any DamageType not listed in `coefficients`.
@export var default_coefficient: int = Fx.ONE  # 65536 = 1.0 = full damage


# Apply this armor to incoming damage. Mirrors `ArmorTemplate::adjustDamage`.
func adjust(damage_type: int, raw_damage: int) -> int:
    if damage_type == DamageType.UNRESISTABLE:
        return raw_damage
    var coef: int = coefficients.get(damage_type, default_coefficient)
    var out: int = (raw_damage * coef) >> Fx.SHIFT
    return 0 if out < 0 else out