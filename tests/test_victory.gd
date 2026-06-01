# TestVictory — last-player-with-structures-standing victory rule.

class_name TestVictory
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # ---- Two players with HQs: in progress, then player 2 loses their last building.
    var sim := SimulationServer.new(0x71C702)
    sim.register_player(1, 0, "P1")
    sim.register_player(2, 0, "P2")
    var hq: UnitTemplate = Templates.get_template(&"building_hq")
    var tank: UnitTemplate = Templates.get_template(&"light_tank")
    sim.spawn(hq, Fx.from_int(10), Fx.from_int(10), 1)
    var hq2: Entity = sim.spawn(hq, Fx.from_int(40), Fx.from_int(40), 2)
    sim.spawn(tank, Fx.from_int(12), Fx.from_int(12), 1)

    for _i in 35:
        sim.step()
    if sim.winner_player != 0:
        push_error("[victory] match should still be in progress"); ok = false

    # Destroy player 2's last structure.
    hq2.health = 0
    hq2.active = false
    for _i in 35:
        sim.step()
    if sim.winner_player != 1:
        push_error("[victory] player 1 should have won (got %d)" % sim.winner_player); ok = false

    # ---- Unit-only scenario: never declares a result.
    var sim2 := SimulationServer.new(0x71C703)
    sim2.register_player(1, 0, "A")
    sim2.register_player(2, 0, "B")
    sim2.spawn(tank, Fx.from_int(5), Fx.from_int(5), 1)
    sim2.spawn(tank, Fx.from_int(8), Fx.from_int(8), 2)
    for _i in 65:
        sim2.step()
    if sim2.winner_player != 0:
        push_error("[victory] unit-only scenario should never declare a winner"); ok = false

    if ok:
        print("[victory]      PASS")
    else:
        print("[victory]      FAIL")
    return ok