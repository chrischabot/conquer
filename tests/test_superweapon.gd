# TestSuperweapon — Part 20: the Uplink Center and the Orbital Strike.

class_name TestSuperweapon
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    var sim := SimulationServer.new(0x0B17A100)
    sim.register_player(1, 5000, "Uplink")
    sim.register_player(2, 5000, "Targets")
    var p1: Player = sim.get_player(1)
    sim.spawn(Templates.get_template(&"building_uplink"),
        MapData.cell_to_fx(10), MapData.cell_to_fx(10), 1)

    # A clustered enemy squad at the strike point.
    var victims: Array = []
    for offset in [[0, 0], [1, 0], [0, 1], [2, 2]]:
        var v: Entity = sim.spawn(Templates.get_template(&"rifleman"),
            MapData.cell_to_fx(30 + int(offset[0])), MapData.cell_to_fx(30 + int(offset[1])), 2)
        v.stance = Entity.STANCE_HOLD_FIRE
        victims.append(v)

    # 1. Uncharged: the command must be ignored.
    sim.queue_command(_strike_cmd(sim.tick_count))
    for _i in 50:
        sim.step()
    for v2 in victims:
        if not v2.active:
            push_error("[superweapon] the strike must not fire before the charge is complete")
            ok = false
            break

    # 2. Fully charged: the launch is announced and the squad is annihilated.
    p1.power_charges[&"orbital_strike"] = 7200
    sim.queue_command(_strike_cmd(sim.tick_count))
    sim.step()
    var launch_announced: bool = false
    for ev in sim.frame_events:
        if ev.get("type") == SimulationServer.EVENT_SUPERWEAPON:
            launch_announced = true
    if not launch_announced:
        push_error("[superweapon] firing the orbital strike should emit the launch event")
        ok = false
    for _j in 80:
        sim.step()
    for v3 in victims:
        if v3.active:
            push_error("[superweapon] the orbital strike should annihilate the clustered squad")
            ok = false
            break
    if int(p1.power_charges.get(&"orbital_strike", -1)) >= 7200:
        push_error("[superweapon] firing should reset the charge")
        ok = false

    # 3. Both factions can field the superweapon alongside their signature power.
    var faction_player := Player.new(3, 0, "Vanguard")
    Factions.apply_to_player(faction_player, &"vanguard")
    if not SpecialPowers.available_for(faction_player).has(&"orbital_strike"):
        push_error("[superweapon] Vanguard Combine should have access to the Orbital Strike")
        ok = false
    var faction_player2 := Player.new(4, 0, "Crimson")
    Factions.apply_to_player(faction_player2, &"crimson")
    if not SpecialPowers.available_for(faction_player2).has(&"orbital_strike"):
        push_error("[superweapon] Crimson Pact should have access to the Orbital Strike")
        ok = false

    if ok:
        print("[superweapon]  PASS  (charge gating, launch event, area annihilation, faction availability)")
    else:
        print("[superweapon]  FAIL")
    return ok


static func _strike_cmd(tick: int) -> Dictionary:
    return {
        "type": Commands.CMD_USE_POWER,
        "execution_tick": tick,
        "sort_id": 1,
        "player_id": 1,
        "power_id": &"orbital_strike",
        "target_x": MapData.cell_to_fx(30),
        "target_y": MapData.cell_to_fx(30),
    }