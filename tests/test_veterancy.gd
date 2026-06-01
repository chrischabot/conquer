# TestVeterancy — unit experience/rank gain and the brutal-tier income multiplier.

class_name TestVeterancy
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_rank_gain() and ok
    ok = _test_brutal_income() and ok
    if ok:
        print("[veterancy]    PASS")
    else:
        print("[veterancy]    FAIL")
    return ok


# A sniper (cost 400) kills two engineers (cost 500 each): 1000 experience
# crosses the 2x-cost veteran threshold.
static func _test_rank_gain() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x7E7E)
    sim.register_player(1, 0, "Marksman")
    sim.register_player(2, 0, "Targets")

    var sniper: Entity = sim.spawn(Templates.get_template(&"sniper"), Fx.from_int(5), Fx.from_int(5), 1)
    sim.spawn(Templates.get_template(&"engineer"), Fx.from_int(9), Fx.from_int(5), 2)
    sim.spawn(Templates.get_template(&"engineer"), Fx.from_int(9), Fx.from_int(6), 2)

    for _i in 400:
        sim.step()

    if sniper.experience < 1000:
        push_error("[veterancy] sniper should have gained experience from its kills (xp=%d)" % sniper.experience); ok = false
    if sniper.rank < 1:
        push_error("[veterancy] sniper should have reached veteran rank (rank=%d)" % sniper.rank); ok = false
    var p1: Player = sim.get_player(1)
    if p1.kills < 2:
        push_error("[veterancy] both kills should be recorded"); ok = false
    return ok


# With the brutal income multiplier (2x), a single 700-credit harvester load
# deposits 1400 credits.
static func _test_brutal_income() -> bool:
    var ok: bool = true

    if int(AIDifficulty.params(AIDifficulty.BRUTAL).get("income_multiplier_fx", 0)) != 131072:
        push_error("[veterancy] brutal difficulty should carry a 2x income multiplier"); ok = false

    var sim := SimulationServer.new(0xB4071)
    var p1: Player = sim.register_player(1, 0, "Cheater")
    p1.income_bonus_fx = 131072

    sim.spawn(Templates.get_template(&"building_refinery"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"harvester"), Fx.from_int(12), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"resource_field"), Fx.from_int(16), Fx.from_int(10), 0)

    for _i in 1200:
        sim.step()

    if p1.credits != 1400:
        push_error("[veterancy] brutal income should double the 700-credit load (credits=%d)" % p1.credits); ok = false
    return ok