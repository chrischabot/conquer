# TestRng — deterministic-RNG sanity checks.

class_name TestRng
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # 1. Same seed → identical 1000-value stream.
    var a := DetRng.new(42)
    var b := DetRng.new(42)
    for i in 1000:
        if a.next_u64() != b.next_u64():
            push_error("[rng] divergence at step %d" % i); ok = false; break

    # 2. Different seeds → different first output.
    var c1 := DetRng.new(42)
    var c2 := DetRng.new(43)
    if c1.next_u64() == c2.next_u64():
        push_error("[rng] seeds 42 and 43 produced the same first value"); ok = false

    # 3. next_int range bounds.
    var d := DetRng.new(7)
    for i in 100:
        var v: int = d.next_int(10, 20)
        if v < 10 or v >= 20:
            push_error("[rng] next_int produced %d outside [10,20)" % v); ok = false; break

    if ok:
        print("[rng]          PASS")
    else:
        print("[rng]          FAIL")
    return ok