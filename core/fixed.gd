# Fx — deterministic 16.16 fixed-point math.
#
# Layout: a 64-bit signed GDScript int where the low 16 bits are the fractional part.
# Integer part range: about ±2^47 (1.4e14) — vastly more than any RTS world needs.
#
# All sim-side arithmetic that involves real-valued quantities (positions, velocities,
# ranges, multipliers) goes through this type. The sim never uses GDScript `float`.
#
# Cross-platform guarantee: GDScript's `int` is `int64_t` on every Godot 4 platform,
# and integer ops (+ - * / % << >> & |) are bit-identical across CPUs/compilers.

class_name Fx
extends RefCounted

const SHIFT: int = 16
const ONE: int   = 1 << SHIFT        # 65536
const HALF: int  = ONE >> 1          # 32768
const MASK_FRAC: int = ONE - 1


# ---- Constructors ------------------------------------------------------------

static func from_int(n: int) -> int:
    return n << SHIFT


# ---- Conversions -------------------------------------------------------------

static func to_int_floor(a: int) -> int:
    # Arithmetic right shift; for negative values this floors toward -∞.
    return a >> SHIFT


static func to_int_round(a: int) -> int:
    # Round half toward +∞ (consistent and deterministic).
    return (a + HALF) >> SHIFT


# ---- Arithmetic --------------------------------------------------------------
#
# Multiplication: (a*b) >> SHIFT. With 16.16, operands up to ~±2^31 keep the
# intermediate product within int64 range. World coordinates stay well inside.

static func mul(a: int, b: int) -> int:
    return (a * b) >> SHIFT


static func div(a: int, b: int) -> int:
    # Returns a/b where both are fixed; result is fixed.
    if b == 0:
        push_error("Fx.div: divide by zero (a=%d)" % a)
        return 0
    return (a << SHIFT) / b


# ---- Integer square root (Newton's method) -----------------------------------
#
# Returns floor(sqrt(n)) for n >= 0. Deterministic on any platform with int64.

static func isqrt(n: int) -> int:
    if n < 0:
        return 0
    if n < 2:
        return n
    var x: int = n
    var y: int = (x + 1) >> 1
    while y < x:
        x = y
        y = (x + n / x) >> 1
    return x


# ---- Fixed-point square root -------------------------------------------------
#
# Given a 16.16 value a (raw int = real * ONE), return sqrt(a) in 16.16.
# Identity: sqrt(real) * ONE = sqrt(real * ONE^2) = isqrt(a) * sqrt(ONE) = isqrt(a) << (SHIFT/2).

static func sqrt(a: int) -> int:
    if a <= 0:
        return 0
    return isqrt(a) << (SHIFT >> 1)