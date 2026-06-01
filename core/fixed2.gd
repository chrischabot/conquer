# Fx2 — 2D fixed-point vector helpers. Components are 16.16 ints (see fixed.gd).
# Note: we don't define a "vector" struct because GDScript would force RefCounted
# allocations per op. Instead, helpers take (x, y) pairs and return packed Arrays
# or pairs. This keeps the sim allocation-free in the hot path.

class_name Fx2
extends RefCounted


# Squared length in raw fixed^2 units. Use only for relative comparisons.
static func length_sq(x: int, y: int) -> int:
    return x * x + y * y


# True length in 16.16 fixed-point. Implemented via isqrt of (x² + y²):
#   length(real_x, real_y) * ONE = isqrt((real_x*ONE)² + (real_y*ONE)²)
static func length(x: int, y: int) -> int:
    return Fx.isqrt(x * x + y * y)


# Returns (step_x, step_y) such that adding it to a position moves up to `speed`
# fixed units toward (tx, ty) from (px, py). If the remaining distance is less
# than or equal to `speed`, returns the exact remainder (caller snaps).
#
# All inputs/outputs in 16.16 fixed-point.
static func step_toward(px: int, py: int, tx: int, ty: int, speed: int) -> Array:
    var dx: int = tx - px
    var dy: int = ty - py
    if dx == 0 and dy == 0:
        return [0, 0]
    var dist: int = Fx.isqrt(dx * dx + dy * dy)
    if dist <= speed:
        return [dx, dy]
    # Proportional step. dx*speed fits in int64 for realistic game-coordinate scales.
    return [(dx * speed) / dist, (dy * speed) / dist]