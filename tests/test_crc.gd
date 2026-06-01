# TestCrc — CRC32 sanity checks.

class_name TestCrc
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # 1. Determinism: same input → same output, every time.
    var v: Array = [1, 2, 3, 4, 5]
    var c1: int = Crc32.of_ints(v)
    var c2: int = Crc32.of_ints(v)
    if c1 != c2:
        push_error("[crc] non-deterministic on identical input"); ok = false

    # 2. Sensitivity: change one int → CRC must change (with very high probability).
    var c3: int = Crc32.of_ints([1, 2, 3, 4, 6])
    if c3 == c1:
        push_error("[crc] CRC unchanged by 1-bit input mutation"); ok = false

    # 3. Empty input.
    var c_empty: int = Crc32.of_ints([])
    # Standard CRC32 of empty is 0 (seed 0xFFFFFFFF, no data, XOR-out 0xFFFFFFFF → 0).
    if c_empty != 0:
        push_error("[crc] empty CRC was 0x%X, expected 0" % c_empty); ok = false

    if ok:
        print("[crc]          PASS")
    else:
        print("[crc]          FAIL")
    return ok