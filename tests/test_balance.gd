# TestBalance — unit tests for sim/balance.gd (the damage matrix, the damage
# formula, production timing and the economy constants). Values cross-checked
# against CnC_Godot_Proposal/05_Balance_Model.md §2.

class_name TestBalance
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # ---- Matrix coefficients -------------------------------------------------
    if Balance.matrix_coef(DamageType.KINETIC, ArmorClass.HEAVY) != Fx.ONE:
        push_error("[balance] AP vs HEAVY should be 100%"); ok = false
    if Balance.matrix_coef(DamageType.DEFAULT, ArmorClass.HEAVY) != 16384:
        push_error("[balance] small arms vs HEAVY should be 25%"); ok = false
    if Balance.matrix_coef(DamageType.PIERCING, ArmorClass.LIGHT) != 2048:
        push_error("[balance] sniper vs LIGHT should be 3.125%"); ok = false
    if Balance.matrix_coef(DamageType.EXPLOSION, ArmorClass.WALL) != Fx.ONE:
        push_error("[balance] HE vs WALL should be 100%"); ok = false
    if Balance.matrix_coef(DamageType.FLAME, ArmorClass.STRUCTURE) != Fx.ONE:
        push_error("[balance] flame vs STRUCTURE should be 100%"); ok = false

    # ---- Damage formula --------------------------------------------------------
    # Tank shell (25 AP) vs heavy armor: full damage.
    if Balance.modify_damage(25, DamageType.KINETIC, ArmorClass.HEAVY) != 25:
        push_error("[balance] 25 AP vs HEAVY != 25"); ok = false
    # Rifle (15 SA) vs heavy armor: 25% -> 3.
    if Balance.modify_damage(15, DamageType.DEFAULT, ArmorClass.HEAVY) != 3:
        push_error("[balance] 15 SA vs HEAVY != 3"); ok = false
    # Sniper round (125 PIERCING) vs heavy armor: 3.125% -> 3.
    if Balance.modify_damage(125, DamageType.PIERCING, ArmorClass.HEAVY) != 3:
        push_error("[balance] 125 PIERCING vs HEAVY != 3"); ok = false
    # Minimum damage clamp (RA MinDamage = 1).
    if Balance.modify_damage(1, DamageType.DEFAULT, ArmorClass.HEAVY) != 1:
        push_error("[balance] min damage clamp failed"); ok = false
    # Maximum damage clamp (RA MaxDamage = 1000).
    if Balance.modify_damage(2000, DamageType.UNRESISTABLE, ArmorClass.INFANTRY) != 1000:
        push_error("[balance] max damage clamp failed"); ok = false
    # Unresistable bypasses armor entirely.
    if Balance.modify_damage(40, DamageType.UNRESISTABLE, ArmorClass.WALL) != 40:
        push_error("[balance] unresistable bypass failed"); ok = false
    # Attacker firepower bonus 1.25x: 25 -> 31.
    if Balance.modify_damage(25, DamageType.KINETIC, ArmorClass.HEAVY, 81920) != 31:
        push_error("[balance] +25% firepower bonus failed"); ok = false
    # Defender armor bonus 0.75x (stronger armor): 25 -> 18.
    if Balance.modify_damage(25, DamageType.KINETIC, ArmorClass.HEAVY, Fx.ONE, 49152) != 18:
        push_error("[balance] -25% armor bonus failed"); ok = false
    # Zero raw damage stays zero.
    if Balance.modify_damage(0, DamageType.KINETIC, ArmorClass.HEAVY) != 0:
        push_error("[balance] zero damage should stay zero"); ok = false

    # ---- Production -------------------------------------------------------------
    if Balance.build_ticks_for_cost(600) != 600:
        push_error("[balance] build_ticks_for_cost(600) != 600"); ok = false
    if Balance.build_ticks_for_cost(0) != 1:
        push_error("[balance] build_ticks_for_cost(0) != 1"); ok = false
    if Balance.production_rate(400, 200) != 4:
        push_error("[balance] full power should produce at full rate"); ok = false
    if Balance.production_rate(300, 400) != 3:
        push_error("[balance] 75% power should produce at rate 3"); ok = false
    if Balance.production_rate(50, 400) != 1:
        push_error("[balance] starved power should clamp at rate 1"); ok = false
    if Balance.production_rate(0, 100) != 1:
        push_error("[balance] zero power should clamp at rate 1"); ok = false
    if Balance.production_rate(100, 0) != 4:
        push_error("[balance] zero drain should produce at full rate"); ok = false

    # ---- Economy constants --------------------------------------------------------
    if Balance.HARVESTER_FULL_LOAD != 700:
        push_error("[balance] full load should be 700 credits (28 bails x 25)"); ok = false
    if Balance.BAIL_COUNT != 28 or Balance.BAIL_VALUE_CREDITS != 25:
        push_error("[balance] bail constants drifted from the model"); ok = false

    if ok:
        print("[balance]      PASS")
    else:
        print("[balance]      FAIL")
    return ok