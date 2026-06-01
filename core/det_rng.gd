# DetRng — deterministic 64-bit xorshift RNG.
#
# Drop-in replacement for GDScript's RandomNumberGenerator that:
#   - never uses any float internally,
#   - produces bit-identical sequences for identical seeds on any platform,
#   - has its full state visible in `state` so it can be included in the CRC of
#     simulation state (mandatory for cross-peer desync detection).
#
# GDScript int constraint: GDScript ints are *signed* 64-bit. Hex literals must
# fit in [-2^63, 2^63 - 1] — i.e. the high bit (bit 63) must be 0 when written
# as a positive literal. Our default-state constants below have that high bit
# cleared. The xorshift recurrence itself relies on two's-complement wraparound
# for the `<<` ops, which GDScript provides on all supported platforms.
#
# Lineage: SAGE's RNG is also a small integer LCG/xorshift fed into game logic.
# Determinism here is the same discipline.

class_name DetRng
extends RefCounted

var state: int = 0x1E3779B97F4A7C15


func _init(seed_value: int = 0xC0FFEE12345678) -> void:
    # xorshift requires a non-zero state. The fallback is a fixed-int64-safe
    # high-entropy constant (see top of file for the signed-range constraint).
    state = seed_value if seed_value != 0 else 0x1E3779B97F4A7C15


# Next 64-bit pseudo-random integer (treat as bit pattern; may be signed in GDScript).
func next_u64() -> int:
    var x: int = state
    x = x ^ (x << 13)
    x = x ^ (x >> 7)
    x = x ^ (x << 17)
    state = x
    return x


# Next integer uniformly in [lo, hi). Returns `lo` if hi <= lo.
func next_int(lo: int, hi: int) -> int:
    if hi <= lo:
        return lo
    var span: int = hi - lo
    # Clear top bit to guarantee non-negative before modulo.
    var r: int = next_u64() & 0x7FFFFFFFFFFFFFFF
    return lo + (r % span)