# TestDeterminism — the Phase 0 exit-criterion test.
#
# Procedure (run twice with identical inputs):
#   1. Construct SimulationServer with a fixed seed.
#   2. Spawn 50 demo units in a 10x5 grid.
#   3. Queue MOVE commands at tick 30 (to (40,20)) and tick 150 (to (5,5)).
#   4. Step 300 ticks (10 seconds at 30 Hz).
#   5. Read state_crc32().
#
# Pass iff the two runs produce identical CRCs. This proves the sim is bit-for-bit
# deterministic and is the precondition for lockstep multiplayer.

class_name TestDeterminism
extends RefCounted

const SEED: int   = 0xC0FFEE12345678
const TICKS: int  = 300
const ROWS: int   = 5
const COLS: int   = 10
const UNIT_COUNT: int = ROWS * COLS


static func run() -> bool:
    var crc_a: int = _run_one()
    var crc_b: int = _run_one()
    var ok: bool = (crc_a == crc_b)
    if ok:
        print("[determinism]  PASS  CRC=0x%08X  (%d units, %d ticks, two identical runs)" \
            % [crc_a, UNIT_COUNT, TICKS])
    else:
        print("[determinism]  FAIL  CRC_A=0x%08X  CRC_B=0x%08X" % [crc_a, crc_b])
    return ok


static func _run_one() -> int:
    var sim := SimulationServer.new(SEED)
    var tmpl: UnitTemplate = DemoTemplate.make()

    for r in ROWS:
        for c in COLS:
            sim.spawn(tmpl, Fx.from_int(c * 2 + 1), Fx.from_int(r * 2 + 1), 0)

    var ids: Array = []
    for e in sim.entities:
        ids.append(e.id)

    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 30, "sort_id": 1,
        "entity_ids": ids,
        "target_x": Fx.from_int(40), "target_y": Fx.from_int(20),
    })
    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 150, "sort_id": 2,
        "entity_ids": ids,
        "target_x": Fx.from_int(5), "target_y": Fx.from_int(5),
    })

    for _i in TICKS:
        sim.step()

    return sim.state_crc32()