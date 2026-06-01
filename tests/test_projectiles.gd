# TestProjectiles — projectile travel time and splash damage (Part 7 §2.2 follow-up).

class_name TestProjectiles
extends RefCounted


static func run() -> bool:
    var a: Dictionary = _run_one()
    var b: Dictionary = _run_one()
    var ok: bool = true

    if not bool(a["no_early_damage"]):
        push_error("[projectiles] damage was applied before the shell could arrive"); ok = false
    if int(a["casualties"]) < 2:
        push_error("[projectiles] splash should hit multiple clustered targets (casualties=%d)" % int(a["casualties"])); ok = false
    if int(a["attacker_kills"]) < 2:
        push_error("[projectiles] kills from splash impacts should be credited"); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[projectiles] identical runs diverged: 0x%08X vs 0x%08X" % [int(a["crc"]), int(b["crc"])]); ok = false

    if ok:
        print("[projectiles]  PASS  (%d casualties from splash, no damage during flight)" % int(a["casualties"]))
    else:
        print("[projectiles]  FAIL")
    return ok


static func _run_one() -> Dictionary:
    var sim := SimulationServer.new(0xA771)
    sim.register_player(1, 0, "Gunner")
    sim.register_player(2, 0, "Targets")

    sim.spawn(Templates.get_template(&"artillery"), Fx.from_int(5), Fx.from_int(5), 1)
    var victims: Array = []
    victims.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(10), Fx.from_int(5), 2))
    victims.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(10), Fx.from_int(6), 2))
    victims.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(11), Fx.from_int(5), 2))

    # The shell needs ~25 ticks of flight (5 cells at 0.2 cells/tick); verify no
    # damage has landed shortly after the first shot is fired.
    var no_early_damage: bool = true
    for _i in 10:
        sim.step()
    for v in victims:
        if v.health < 50:
            no_early_damage = false

    for _i in 290:
        sim.step()

    var casualties: int = 0
    for v2 in victims:
        if not v2.active:
            casualties += 1

    var p1: Player = sim.get_player(1)
    return {
        "crc": sim.state_crc32(),
        "no_early_damage": no_early_damage,
        "casualties": casualties,
        "attacker_kills": p1.kills,
    }