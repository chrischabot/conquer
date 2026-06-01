# Crc32 — standard polynomial 0xEDB88320 CRC32, table-driven.
#
# We feed a list of int64 values (positions, healths, RNG state, tick number, ...)
# as 8 little-endian bytes each. The output is a stable 32-bit checksum that
# diverges on any state difference — exactly what SAGE uses to flag "out of sync".
#
# GDScript subtlety: `>>` on a signed int is arithmetic; masking each extracted
# byte with `& 0xFF` recovers the correct unsigned byte regardless of sign.

class_name Crc32
extends RefCounted

static var _table: Array[int] = []
static var _table_ready: bool = false


static func _ensure_table() -> void:
    if _table_ready:
        return
    _table.resize(256)
    for i in 256:
        var c: int = i
        for _j in 8:
            if (c & 1) != 0:
                c = (c >> 1) ^ 0xEDB88320
            else:
                c = c >> 1
            c = c & 0xFFFFFFFF
        _table[i] = c
    _table_ready = true


# Compute CRC32 over the little-endian byte sequence of all ints in `values`.
# Returns a value in [0, 0xFFFFFFFF].
static func of_ints(values: Array, seed_in: int = 0xFFFFFFFF) -> int:
    _ensure_table()
    var crc: int = seed_in & 0xFFFFFFFF
    for v in values:
        for b in 8:
            var byte_val: int = (int(v) >> (b * 8)) & 0xFF
            var idx: int = (crc ^ byte_val) & 0xFF
            crc = ((crc >> 8) & 0x00FFFFFF) ^ _table[idx]
            crc = crc & 0xFFFFFFFF
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF


# Deterministic FNV-1a hash of a string's UTF-8 bytes (32-bit).
#
# Used wherever string identifiers contribute to the lockstep state CRC
# (faction ids, special-power ids, mission counters/flags, map biome/prop ids):
# Godot's String.hash() is not contractually guaranteed to be stable across
# engine versions or platforms, while this byte-level FNV-1a is.
static func hash_string(s: String) -> int:
    var h: int = 0x811C9DC5
    for b in s.to_utf8_buffer():
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h