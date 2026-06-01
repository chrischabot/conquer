# DetNoise — deterministic integer value noise for map generation.
#
# Why not FastNoiseLite? It is float-based and only guaranteed deterministic
# per platform/build — not bit-identical across CPUs, which is what our
# lockstep sim requires (06_Map_Generation.md §5/§6.5). DetNoise is pure
# int64 / 16.16 fixed-point and therefore reproduces exactly everywhere.
#
# Coordinates are CELL coordinates (plain non-negative ints); `spacing` is the
# lattice feature size in cells. All outputs are in [0, Fx.ONE].
#
# Channels: create separate instances with channel-mixed seeds (see make())
# so elevation / moisture / warp fields are independent.

class_name DetNoise
extends RefCounted

const ONE: int = 65536          # Fx.ONE
const MASK32: int = 0xFFFFFFFF

var seed_value: int = 1


func _init(seed_in: int = 1) -> void:
    seed_value = seed_in & 0x7FFFFFFFFFFFFFFF
    if seed_value == 0:
        seed_value = 1


# Derive an independent channel from a base seed (elevation / moisture / warp...).
static func make(base_seed: int, channel: int) -> DetNoise:
    var mixed: int = base_seed ^ (channel * 0x9E3779B1)
    mixed = mixed ^ ((mixed << 17) & 0x7FFFFFFFFFFFFFFF) ^ (mixed >> 9)
    return DetNoise.new(mixed)


# ---- Lattice hash ------------------------------------------------------------
# Returns a pseudo-random value in [0, ONE) for an integer lattice point.

func lattice(ix: int, iy: int) -> int:
    var h: int = (ix * 73856093) ^ (iy * 19349663) ^ (seed_value * 83492791)
    h = h & MASK32
    h = ((h ^ (h >> 13)) * 1274126177) & MASK32
    h = h ^ (h >> 16)
    return h & 0xFFFF


# ---- Smoothstep fade (16.16) ---------------------------------------------------

static func _fade(t: int) -> int:
    # t in [0, ONE] -> 3t^2 - 2t^3, clamped to [0, ONE].
    var t2: int = (t * t) >> 16
    var f: int = (t2 * (3 * ONE - 2 * t)) >> 16
    if f < 0:
        return 0
    if f > ONE:
        return ONE
    return f


# ---- Single-octave value noise -------------------------------------------------
# Bilinear interpolation of lattice values with smoothstep fade.

func value_2d(cx: int, cy: int, spacing: int) -> int:
    if spacing < 1:
        spacing = 1
    if cx < 0:
        cx = 0
    if cy < 0:
        cy = 0
    var ix: int = cx / spacing
    var iy: int = cy / spacing
    var fx: int = ((cx - ix * spacing) * ONE) / spacing
    var fy: int = ((cy - iy * spacing) * ONE) / spacing

    var v00: int = lattice(ix, iy)
    var v10: int = lattice(ix + 1, iy)
    var v01: int = lattice(ix, iy + 1)
    var v11: int = lattice(ix + 1, iy + 1)

    var u: int = _fade(fx)
    var w: int = _fade(fy)

    var a: int = v00 + (((v10 - v00) * u) >> 16)
    var b: int = v01 + (((v11 - v01) * u) >> 16)
    return a + (((b - a) * w) >> 16)


# ---- Fractional Brownian motion -------------------------------------------------
# `octaves` layers, spacing halving and amplitude halving per octave.
# Output normalized to [0, ONE].

func fbm(cx: int, cy: int, octaves: int, base_spacing: int) -> int:
    var total: int = 0
    var amp: int = ONE
    var amp_sum: int = 0
    var spacing: int = base_spacing
    for _i in octaves:
        if spacing < 1:
            spacing = 1
        total += (value_2d(cx, cy, spacing) * amp) >> 16
        amp_sum += amp
        amp = amp >> 1
        spacing = spacing >> 1
    if amp_sum <= 0:
        return 0
    return (total * ONE) / amp_sum


# ---- Ridged fBm ------------------------------------------------------------------
# Each octave folds the value into a ridge: 1 - |2v - 1|. Sharp crests, used for
# mountain chains and mesa edges.

func ridged_fbm(cx: int, cy: int, octaves: int, base_spacing: int) -> int:
    var total: int = 0
    var amp: int = ONE
    var amp_sum: int = 0
    var spacing: int = base_spacing
    for _i in octaves:
        if spacing < 1:
            spacing = 1
        var v: int = value_2d(cx, cy, spacing)
        var folded: int = 2 * v - ONE
        if folded < 0:
            folded = -folded
        var ridge: int = ONE - folded
        if ridge < 0:
            ridge = 0
        total += (ridge * amp) >> 16
        amp_sum += amp
        amp = amp >> 1
        spacing = spacing >> 1
    if amp_sum <= 0:
        return 0
    return (total * ONE) / amp_sum


# ---- Domain-warped fBm ------------------------------------------------------------
# Offsets the sample position by two independent low-frequency noise fields
# before sampling, breaking up the axis-aligned look of plain lattice noise.
# warp_amp_cells is the maximum offset in cells.

func warped_fbm(
    cx: int, cy: int, octaves: int, base_spacing: int,
    warp: DetNoise, warp_amp_cells: int, warp_spacing: int
) -> int:
    if warp == null or warp_amp_cells <= 0:
        return fbm(cx, cy, octaves, base_spacing)
    var wx_n: int = warp.value_2d(cx, cy, warp_spacing)
    var wy_n: int = warp.value_2d(cx + 7919, cy + 104729, warp_spacing)
    var wx: int = ((wx_n - 32768) * warp_amp_cells) >> 15
    var wy: int = ((wy_n - 32768) * warp_amp_cells) >> 15
    var sx: int = cx + wx
    var sy: int = cy + wy
    if sx < 0:
        sx = 0
    if sy < 0:
        sy = 0
    return fbm(sx, sy, octaves, base_spacing)