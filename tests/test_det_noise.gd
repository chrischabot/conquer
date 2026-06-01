# TestDetNoise — determinism and range checks for the integer noise used by
# the map generator.

class_name TestDetNoise
extends RefCounted

const GRID: int = 24


static func run() -> bool:
    var ok: bool = true

    var a := DetNoise.new(1234567)
    var b := DetNoise.new(1234567)
    var c := DetNoise.new(7654321)
    var warp_a := DetNoise.make(1234567, 7)
    var warp_b := DetNoise.make(1234567, 7)

    var diverged: bool = false
    for y in GRID:
        for x in GRID:
            var cx: int = x * 3
            var cy: int = y * 3
            var va: int = a.fbm(cx, cy, 4, 24)
            var vb: int = b.fbm(cx, cy, 4, 24)
            if va != vb:
                push_error("[noise] fbm not deterministic at (%d,%d)" % [cx, cy]); ok = false
            if va < 0 or va > 65536:
                push_error("[noise] fbm out of range: %d" % va); ok = false
            var ra: int = a.ridged_fbm(cx, cy, 3, 20)
            var rb: int = b.ridged_fbm(cx, cy, 3, 20)
            if ra != rb:
                push_error("[noise] ridged not deterministic"); ok = false
            if ra < 0 or ra > 65536:
                push_error("[noise] ridged out of range: %d" % ra); ok = false
            var wa: int = a.warped_fbm(cx, cy, 4, 24, warp_a, 6, 30)
            var wb: int = b.warped_fbm(cx, cy, 4, 24, warp_b, 6, 30)
            if wa != wb:
                push_error("[noise] warped fbm not deterministic"); ok = false
            if wa < 0 or wa > 65536:
                push_error("[noise] warped fbm out of range: %d" % wa); ok = false
            if va != c.fbm(cx, cy, 4, 24):
                diverged = true

    if not diverged:
        push_error("[noise] different seeds produced identical fields"); ok = false

    if ok:
        print("[noise]        PASS")
    else:
        print("[noise]        FAIL")
    return ok