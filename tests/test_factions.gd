# TestFactions — faction registry, doctrine modifiers and roster gates (Part 15).

class_name TestFactions
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_registry() and ok
    ok = _test_doctrine_and_roster() and ok
    ok = _test_determinism() and ok
    if ok:
        print("[factions]     PASS")
    else:
        print("[factions]     FAIL")
    return ok


# ---- 1. Registry ----------------------------------------------------------------

static func _test_registry() -> bool:
    var ok: bool = true
    var ids: Array = Factions.all_ids()
    for required in [&"vanguard", &"crimson"]:
        if not ids.has(required):
            push_error("[factions] missing faction '%s'" % required); ok = false
    var vanguard: FactionDef = Factions.get_faction(&"vanguard")
    var crimson: FactionDef = Factions.get_faction(&"crimson")
    if vanguard == null or crimson == null:
        push_error("[factions] registry lookup failed"); return false
    if vanguard.excluded_units.is_empty() or crimson.excluded_units.is_empty():
        push_error("[factions] both factions should exclude some units (asymmetry)"); ok = false
    if vanguard.powers.is_empty() or crimson.powers.is_empty():
        push_error("[factions] both factions should have a signature power"); ok = false
    if Factions.from_string("CRIMSON") != &"crimson":
        push_error("[factions] from_string should be case-insensitive"); ok = false
    if Factions.from_string("no_such_faction") != &"":
        push_error("[factions] unknown faction names should map to no faction"); ok = false
    # A factionless player may build everything.
    var p_free := Player.new(1, 0, "Free")
    if not Factions.can_build_unit(p_free, &"heavy_tank") \
            or not Factions.can_build_structure(p_free, &"building_turret_arty"):
        push_error("[factions] a factionless player must have the full roster"); ok = false
    return ok


# ---- 2. Doctrine + roster gates ----------------------------------------------------

static func _test_doctrine_and_roster() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0xFAC710)
    var p1: Player = sim.register_player(1, 100000, "Crimson")
    var p2: Player = sim.register_player(2, 100000, "Vanguard")
    sim.set_player_faction(1, &"crimson")
    sim.set_player_faction(2, &"vanguard")
    p1.tech_level = 3
    p2.tech_level = 3

    # Doctrine multipliers composed into the bonus pipeline.
    if p1.faction_id != &"crimson" or p2.faction_id != &"vanguard":
        push_error("[factions] faction_id should be recorded on the player"); ok = false
    if p1.speed_bonus_fx <= Fx.ONE:
        push_error("[factions] Crimson Pact should be faster than baseline"); ok = false
    if p1.armor_bonus_fx <= Fx.ONE:
        push_error("[factions] Crimson Pact should take more damage than baseline"); ok = false
    if p2.speed_bonus_fx >= Fx.ONE:
        push_error("[factions] Vanguard Combine should be slower than baseline"); ok = false
    if p2.armor_bonus_fx >= Fx.ONE:
        push_error("[factions] Vanguard Combine should take less damage than baseline"); ok = false

    # Roster gates: Crimson cannot field heavy tanks or artillery turrets.
    var wf: Entity = sim.spawn(Templates.get_template(&"building_war_factory"), Fx.from_int(10), Fx.from_int(10), 1)
    var wf_prod: ProductionUpdate = null
    for m in wf.all_modules:
        if m is ProductionUpdate:
            wf_prod = m
    if wf_prod.queue_unit(sim, 1, &"heavy_tank"):
        push_error("[factions] Crimson Pact must not build heavy tanks"); ok = false
    if not wf_prod.queue_unit(sim, 1, &"light_tank"):
        push_error("[factions] Crimson Pact should still build light tanks"); ok = false

    var hq1: Entity = sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(20), Fx.from_int(10), 1)
    var hq1_con: ConstructionUpdate = null
    for m2 in hq1.all_modules:
        if m2 is ConstructionUpdate:
            hq1_con = m2
    if hq1_con.queue_building(sim, 1, &"building_turret_arty"):
        push_error("[factions] Crimson Pact must not build the Artillery Turret"); ok = false
    if not hq1_con.queue_building(sim, 1, &"building_power_plant"):
        push_error("[factions] Crimson Pact should still build power plants"); ok = false

    # Roster gates: Vanguard cannot field commandos.
    var barracks: Entity = sim.spawn(Templates.get_template(&"building_barracks"), Fx.from_int(10), Fx.from_int(20), 2)
    var b_prod: ProductionUpdate = null
    for m3 in barracks.all_modules:
        if m3 is ProductionUpdate:
            b_prod = m3
    if b_prod.queue_unit(sim, 2, &"commando"):
        push_error("[factions] Vanguard Combine must not build commandos"); ok = false
    if not b_prod.queue_unit(sim, 2, &"rifleman"):
        push_error("[factions] Vanguard Combine should still build riflemen"); ok = false
    return ok


# ---- 3. Run-vs-run determinism with factions in play --------------------------------

static func _faction_battle() -> int:
    var sim := SimulationServer.new(0xFAC711)
    sim.register_player(1, 2000, "Crimson")
    sim.register_player(2, 2000, "Vanguard")
    sim.set_player_faction(1, &"crimson")
    sim.set_player_faction(2, &"vanguard")

    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(8), Fx.from_int(8), 1)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(40), Fx.from_int(40), 2)
    var ids_a: Array = []
    var ids_b: Array = []
    for i in 4:
        ids_a.append(sim.spawn(Templates.get_template(&"light_tank"),
            Fx.from_int(12 + i), Fx.from_int(12), 1).id)
        ids_b.append(sim.spawn(Templates.get_template(&"light_tank"),
            Fx.from_int(36 - i), Fx.from_int(36), 2).id)

    sim.queue_command({
        "type": Commands.CMD_ATTACK_MOVE, "execution_tick": 5, "sort_id": 1,
        "entity_ids": ids_a, "target_x": Fx.from_int(36), "target_y": Fx.from_int(36), "spread": true,
    })
    sim.queue_command({
        "type": Commands.CMD_ATTACK_MOVE, "execution_tick": 5, "sort_id": 2,
        "entity_ids": ids_b, "target_x": Fx.from_int(12), "target_y": Fx.from_int(12), "spread": true,
    })
    for _i in 600:
        sim.step()
    return sim.state_crc32()


static func _test_determinism() -> bool:
    var a: int = _faction_battle()
    var b: int = _faction_battle()
    if a != b:
        push_error("[factions] identical faction battles diverged: 0x%08X vs 0x%08X" % [a, b])
        return false
    return true