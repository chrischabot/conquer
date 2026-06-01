# TestFixed — sanity checks on the fixed-point primitives.

class_name TestFixed
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # from_int / to_int_floor round-trip
    if Fx.to_int_floor(Fx.from_int(5)) != 5:
        push_error("[fixed] from_int/to_int_floor round-trip failed"); ok = false

    # Addition
    if Fx.from_int(3) + Fx.from_int(4) != Fx.from_int(7):
        push_error("[fixed] add failed"); ok = false

    # Multiplication, integer case
    if Fx.mul(Fx.from_int(3), Fx.from_int(4)) != Fx.from_int(12):
        push_error("[fixed] mul (int*int) failed"); ok = false

    # Multiplication, fractional case: 0.5 * 0.5 = 0.25
    if Fx.mul(Fx.HALF, Fx.HALF) != (Fx.ONE >> 2):
        push_error("[fixed] mul (frac*frac) failed"); ok = false

    # Division: 6 / 2 = 3
    if Fx.div(Fx.from_int(6), Fx.from_int(2)) != Fx.from_int(3):
        push_error("[fixed] div failed"); ok = false

    # Integer sqrt
    var isqrt_cases := [[0, 0], [1, 1], [16, 4], [99, 9], [100, 10], [1_000_000, 1000]]
    for c in isqrt_cases:
        var got: int = Fx.isqrt(c[0])
        if got != c[1]:
            push_error("[fixed] isqrt(%d) = %d, expected %d" % [c[0], got, c[1]]); ok = false

    # Fixed-point sqrt: sqrt(4.0) = 2.0
    if Fx.sqrt(Fx.from_int(4)) != Fx.from_int(2):
        push_error("[fixed] sqrt(4)≠2"); ok = false
    # sqrt(9.0) = 3.0
    if Fx.sqrt(Fx.from_int(9)) != Fx.from_int(3):
        push_error("[fixed] sqrt(9)≠3"); ok = false

    if ok:
        print("[fixed]        PASS")
    else:
        print("[fixed]        FAIL")
    return ok