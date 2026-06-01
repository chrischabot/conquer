# TestSpecialPowers — superweapon charging/firing and crate pickups (Part 15).

class_name TestSpecialPowers
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_registry_and_availability() and ok
    ok = _test_charging() and ok
    ok = _test_barrage() and ok
    ok = _test_radar_scan() and ok
    ok = _test_crates() and ok
    if ok:
        print("[powers]       PASS")
    else:
        print("[powers]       FAIL")
    return ok


# ---- 1. Registry + faction availability -----------------------------------------

static func _test_registry_and_availability() -> bool:
    var ok: bool = true
    for required in [&"artillery_barrage", &"radar_scan", &"airstrike"]:
        if SpecialPowers.get_power(required).is_empty():
            push_error("[powers] missing power '%s'" % required); ok = false

    var free := Player.new(1, 0, "Free")
    if SpecialPowers.available_for(free).size() < 2:
        push_error("[powers] a factionless player should have every power"); ok = false

    var vanguard := Player.new(2, 0, "V")
    Factions.apply_to_player(vanguard, &"vanguard")
    var v_powers: Array = SpecialPowers.available_for(vanguard)
    if not v_powers.has(&"artillery_barrage") or v_powers.has(&"radar_scan"):
        push_error("[powers] Vanguard should have exactly its signature barrage"); ok = false

    var crimson := Player.new(3, 0, "C")
    Factions.apply_to_player(crimson, &"crimson")
    var c_powers: Array = SpecialPowers.available_for(crimson)
    if not c_powers.has(&"radar_scan") or c_powers.has(&"artillery_barrage"):
        push_error("[powers] Crimson should have exactly its signature scan"); ok = false
    return ok


# ---- 2. Charging requires the power's structure -----------------------------------

static func _test_charging() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x70AE4)
    var p1: Player = sim.register_player(1, 0, "Charger")
    var p2: Player = sim.register_player(2, 0, "Idle")
    sim.spawn(Templates.get_template(&"building_research"), Fx.from_int(10), Fx.from_int(10), 1)

    for _i in 120:
        sim.step()

    if int(p1.power_charges.get(&"artillery_barrage", 0)) <= 0:
        push_error("[powers] owning a Research Center should charge the barrage"); ok = false
    if int(p1.power_charges.get(&"radar_scan", 0)) != 0:
        push_error("[powers] without an HQ the radar scan must not charge"); ok = false
    if int(p2.power_charges.get(&"artillery_barrage", 0)) != 0:
        push_error("[powers] a player without the structure must not charge"); ok = false
    return ok


# ---- 3. Artillery barrage ------------------------------------------------------------

static func _test_barrage() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x8A44A6E)
    var p1: Player = sim.register_player(1, 0, "Gunner")
    sim.register_player(2, 0, "Targets")
    sim.spawn(Templates.get_template(&"building_research"), Fx.from_int(8), Fx.from_int(8), 1)
    var victims: Array = []
    victims.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(30), Fx.from_int(30), 2))
    victims.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(31), Fx.from_int(30), 2))
    victims.append(sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(30), Fx.from_int(31), 2))

    # Not charged yet: firing must do nothing.
    sim.queue_command({
        "type": Commands.CMD_USE_POWER, "execution_tick": 1, "sort_id": 1,
        "player_id": 1, "power_id": &"artillery_barrage",
        "target_x": Fx.from_int(30), "target_y": Fx.from_int(30),
    })
    for _i in 60:
        sim.step()
    var alive_before: int = 0
    for v in victims:
        if v.active:
            alive_before += 1
    if alive_before != victims.size():
        push_error("[powers] an uncharged power must not fire"); ok = false

    # Fully charged: the barrage saturates the cluster.
    var def: Dictionary = SpecialPowers.get_power(&"artillery_barrage")
    p1.power_charges[&"artillery_barrage"] = int(def.get("charge_ticks", 3600))
    sim.queue_command({
        "type": Commands.CMD_USE_POWER, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "player_id": 1, "power_id": &"artillery_barrage",
        "target_x": Fx.from_int(30), "target_y": Fx.from_int(30),
    })
    for _i in 5:
        sim.step()
    if int(p1.power_charges.get(&"artillery_barrage", -1)) > sim.POWER_CHARGE_INTERVAL:
        push_error("[powers] firing should reset the charge before it re-accrues"); ok = false
    for _i in 85:
        sim.step()

    var casualties: int = 0
    for v2 in victims:
        if not v2.active:
            casualties += 1
    if casualties < 2:
        push_error("[powers] the barrage should destroy the clustered infantry (casualties=%d)" % casualties); ok = false
    if int(p1.power_charges.get(&"artillery_barrage", -1)) >= int(def.get("charge_ticks", 3600)):
        push_error("[powers] the consumed charge must not still be full"); ok = false
    if p1.kills < 2:
        push_error("[powers] barrage kills should be credited to the firing player"); ok = false
    return ok


# ---- 4. Radar scan -----------------------------------------------------------------------

static func _test_radar_scan() -> bool:
    var ok: bool = true
    var m := MapData.new()
    m.setup(48, 48)
    m.biome_id = &"plains"
    m.players = 2

    var sim := SimulationServer.new(0x5CA9)
    var p1: Player = sim.register_player(1, 0, "Scanner")
    sim.setup_visibility(m)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(8), Fx.from_int(8), 1)

    for _i in 10:
        sim.step()
    if sim.vision.is_explored(1, 40, 40):
        push_error("[powers] the far corner should start unexplored"); ok = false

    var def: Dictionary = SpecialPowers.get_power(&"radar_scan")
    p1.power_charges[&"radar_scan"] = int(def.get("charge_ticks", 1800))
    sim.queue_command({
        "type": Commands.CMD_USE_POWER, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "player_id": 1, "power_id": &"radar_scan",
        "target_x": Fx.from_int(40), "target_y": Fx.from_int(40),
    })
    for _i in 5:
        sim.step()

    if not sim.vision.is_explored(1, 40, 40):
        push_error("[powers] the radar scan should reveal the target area"); ok = false
    if int(p1.power_charges.get(&"radar_scan", -1)) > sim.POWER_CHARGE_INTERVAL:
        push_error("[powers] firing the scan should reset its charge before it re-accrues"); ok = false
    return ok


# ---- 5. Crates -------------------------------------------------------------------------

static func _test_crates() -> bool:
    var ok: bool = true
    var m := MapData.new()
    m.setup(48, 48)
    m.biome_id = &"plains"

    var sim := SimulationServer.new(0xC4A7E)
    var p1: Player = sim.register_player(1, 0, "Scavenger")
    sim.setup_visibility(m)

    var rifleman: Entity = sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(5), Fx.from_int(5), 1)
    var crate_rank: Entity = sim.spawn(Templates.get_template(&"crate"), Fx.from_int(5), Fx.from_int(5), 0)
    var crate_reveal: Entity = sim.spawn(Templates.get_template(&"crate"), Fx.from_int(5), Fx.from_int(6), 0)
    var crate_unit: Entity = sim.spawn(Templates.get_template(&"crate"), Fx.from_int(6), Fx.from_int(5), 0)
    var crate_credits: Entity = sim.spawn(Templates.get_template(&"crate"), Fx.from_int(6), Fx.from_int(6), 0)
    var crate_heal: Entity = sim.spawn(Templates.get_template(&"crate"), Fx.from_int(4), Fx.from_int(5), 0)
    rifleman.health = 10

    for _i in 30:
        sim.step()

    if crate_rank.active or crate_reveal.active or crate_unit.active \
            or crate_credits.active or crate_heal.active:
        push_error("[powers] adjacent crates should be picked up"); ok = false
    if rifleman.rank < 1:
        push_error("[powers] the rank-up crate should promote the collector"); ok = false
    if p1.credits != sim.CRATE_CREDITS_REWARD:
        push_error("[powers] the credits crate should grant %d credits (got %d)"
            % [sim.CRATE_CREDITS_REWARD, p1.credits]); ok = false
    if rifleman.health != rifleman.template.max_health:
        push_error("[powers] the heal crate should restore the collector to full health"); ok = false
    if not sim.vision.is_explored(1, 14, 5):
        push_error("[powers] the reveal crate should uncover the area around the collector"); ok = false
    var own_riflemen: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == 1 and e.template != null and e.template.id == &"rifleman":
            own_riflemen += 1
    if own_riflemen < 2:
        push_error("[powers] the reinforcement crate should spawn a free rifleman (got %d)" % own_riflemen); ok = false
    return ok