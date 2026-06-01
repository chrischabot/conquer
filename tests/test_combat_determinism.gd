# TestCombatDeterminism — proves the new combat path (target acquisition, ROF,
# damage matrix, deaths, kill tracking) is bit-for-bit deterministic.
#
# Two opposing mixed forces (built from the real Templates registry) converge
# and fight for 1200 ticks. The test asserts:
#   1. Two identical runs produce identical state CRCs.
#   2. Casualties occurred (entities were destroyed) — combat actually ran.
#   3. Kills were recorded on the players' scoreboards.
#
# Note: this scenario registers players, so its CRC differs from the legacy
# Phase 0 gate (0xAF506D26) by design; the assertion here is run-vs-run
# equality, not a pinned constant.

class_name TestCombatDeterminism
extends RefCounted

const SEED: int = 0xBA771E5EED
const TICKS: int = 1200

const ROSTER: Array[StringName] = [
    &"light_tank", &"light_tank", &"light_tank", &"heavy_tank",
    &"rifleman", &"rifleman", &"rocket_soldier", &"scout_buggy",
]


static func run() -> bool:
    var a: Dictionary = _run_one()
    var b: Dictionary = _run_one()
    var ok: bool = true

    if int(a["crc"]) != int(b["crc"]):
        push_error("[combat] CRC mismatch between identical runs: 0x%08X vs 0x%08X"
            % [int(a["crc"]), int(b["crc"])])
        ok = false
    if int(a["casualties"]) <= 0:
        push_error("[combat] no casualties — combat did not occur"); ok = false
    if int(a["kills"]) <= 0:
        push_error("[combat] no kills recorded on player scoreboards"); ok = false

    if ok:
        print("[combat]       PASS  CRC=0x%08X  casualties=%d kills=%d (%d ticks, two identical runs)"
            % [int(a["crc"]), int(a["casualties"]), int(a["kills"]), TICKS])
    else:
        print("[combat]       FAIL")
    return ok


static func _run_one() -> Dictionary:
    var sim := SimulationServer.new(SEED)
    sim.register_player(1, 10000, "Force A")
    sim.register_player(2, 10000, "Force B")

    var ids_a: Array = []
    var ids_b: Array = []
    for i in ROSTER.size():
        var col: int = i & 3
        var row: int = i >> 2
        var ta: UnitTemplate = Templates.get_template(ROSTER[i])
        var ea: Entity = sim.spawn(ta, Fx.from_int(10 + col), Fx.from_int(10 + row * 2), 1)
        ids_a.append(ea.id)
        var tb: UnitTemplate = Templates.get_template(ROSTER[i])
        var eb: Entity = sim.spawn(tb, Fx.from_int(30 - col), Fx.from_int(10 + row * 2), 2)
        ids_b.append(eb.id)

    var initial_count: int = sim.entities.size()

    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 10, "sort_id": 1,
        "entity_ids": ids_a,
        "target_x": Fx.from_int(19), "target_y": Fx.from_int(11),
        "spread": true,
    })
    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 10, "sort_id": 2,
        "entity_ids": ids_b,
        "target_x": Fx.from_int(21), "target_y": Fx.from_int(11),
        "spread": true,
    })

    for _i in TICKS:
        sim.step()

    var p1: Player = sim.get_player(1)
    var p2: Player = sim.get_player(2)
    return {
        "crc": sim.state_crc32(),
        "casualties": initial_count - sim.entities.size(),
        "kills": p1.kills + p2.kills,
    }