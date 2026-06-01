# DamageType — discriminated tag for the damage-type × armor-type matrix
# (the SAGE ArmorTemplate / Generals DamageType analog).
#
# Phase 0 ships the minimum to validate the architecture. Adding new types in
# later phases is one-line edits here + new ArmorDef rows in data.

class_name DamageType
extends RefCounted

const DEFAULT: int      = 0
const EXPLOSION: int    = 1
const FLAME: int        = 2
const KINETIC: int      = 3
const PIERCING: int     = 4
const UNRESISTABLE: int = 5   # bypasses armor entirely (SAGE: DAMAGE_UNRESISTABLE)

const COUNT: int = 6


static func name_of(t: int) -> String:
    match t:
        DEFAULT:      return "DEFAULT"
        EXPLOSION:    return "EXPLOSION"
        FLAME:        return "FLAME"
        KINETIC:      return "KINETIC"
        PIERCING:     return "PIERCING"
        UNRESISTABLE: return "UNRESISTABLE"
    return "UNKNOWN"