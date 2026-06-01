# ArmorClass — the armor-class axis of the damage matrix.
#
# Mapped from Tiberian Dawn's ArmorType enum (CONST.CPP / DEFINES.H):
#   none      -> INFANTRY   (unarmored people)
#   aluminum  -> LIGHT      (light vehicles, aircraft)
#   steel     -> HEAVY      (tanks, hardened turrets)
#   wood      -> STRUCTURE  (standard buildings)
#   concrete  -> WALL       (walls / hardened fortifications)
#
# The matrix itself (DamageType x ArmorClass -> coefficient) lives in
# sim/balance.gd. See CnC_Godot_Proposal/05_Balance_Model.md §2.2.

class_name ArmorClass
extends RefCounted

const INFANTRY: int  = 0
const LIGHT: int     = 1
const HEAVY: int     = 2
const STRUCTURE: int = 3
const WALL: int      = 4

const COUNT: int = 5


static func name_of(c: int) -> String:
    match c:
        INFANTRY:  return "INFANTRY"
        LIGHT:     return "LIGHT"
        HEAVY:     return "HEAVY"
        STRUCTURE: return "STRUCTURE"
        WALL:      return "WALL"
    return "UNKNOWN"