# TestAIAdvanced — AI personalities, fog-aware scouting/targeting, squad
# retreat thresholds and harvester flee (Part 12 follow-ups).

class_name TestAIAdvanced
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_personalities() and ok
    ok = _test_scouting_and_fog_targeting() and ok
    ok = _test_squad_retreat() and ok
    ok = _test_harvester_flee() and ok
    if ok:
        print("[ai_adv]       PASS")
    else:
        print("[ai_adv]       FAIL")
    return ok


static func _flat_map(size: int) -> MapData:
    var m := MapData.new()
    m.setup(size, size)
    m.biome_id = &"plains"
    m.players = 2
    return m


# ---- 1. Personalities are data and actually differ ------------------------------

static func _test_personalities() -> bool:
    var ok: bool = true
    var ids: Array = AIPersonalities.all_ids()
    for required in [&"balanced", &"rusher", &"turtle"]:
        if not ids.has(required):
            push_error("[ai_adv] missing AI personality '%s'" % required); ok = false
    var balanced: AIPersonality = AIPersonalities.get_personality(&"balanced")
    var rusher: AIPersonality = AIPersonalities.get_personality(&"rusher")
    var turtle: AIPersonality = AIPersonalities.get_personality(&"turtle")
    if balanced.build_list.is_empty() or balanced.barracks_mix.is_empty():
        push_error("[ai_adv] the balanced personality must define a build list and unit mixes"); ok = false
    if rusher.build_list == balanced.build_list and rusher.factory_mix == balanced.factory_mix:
        push_error("[ai_adv] the rusher personality should differ from balanced"); ok = false
    if turtle.attack_cooldown_scale_fx <= balanced.attack_cooldown_scale_fx:
        push_error("[ai_adv] the turtle personality should attack less often than balanced"); ok = false

    # Personality pacing modifiers must reach the brain's parameters.
    var brain_balanced := AIPlayer.new(2, AIDifficulty.NORMAL, &"balanced")
    var brain_turtle := AIPlayer.new(2, AIDifficulty.NORMAL, &"turtle")
    if int(brain_turtle.p["attack_wave_size"]) <= int(brain_balanced.p["attack_wave_size"]):
        push_error("[ai_adv] turtle waves should be larger than balanced waves"); ok = false
    if int(brain_turtle.p["attack_cooldown_ticks"]) <= int(brain_balanced.p["attack_cooldown_ticks"]):
        push_error("[ai_adv] turtle waves should come less often than balanced waves"); ok = false
    var unknown := AIPlayer.new(2, AIDifficulty.NORMAL, &"no_such_personality")
    if unknown.personality == null or unknown.personality.id != &"balanced":
        push_error("[ai_adv] unknown personalities should fall back to balanced"); ok = false
    return ok


# ---- 2. Fog-aware targeting + scouting --------------------------------------------

static func _test_scouting_and_fog_targeting() -> bool:
    var ok: bool = true
    var m := _flat_map(64)
    var sim := SimulationServer.new(0x5C007)
    sim.register_player(1, 0, "Human")
    sim.register_player(2, 5000, "AI")
    sim.setup_pathfinding(m)
    sim.setup_visibility(m)
    var brain: AIPlayer = sim.register_ai_player(2, AIDifficulty.NORMAL)

    # Enemy (human) base far away in the unexplored corner; AI base + one unit.
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(8), Fx.from_int(8), 1)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(54), Fx.from_int(54), 2)
    var ai_unit: Entity = sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(50), Fx.from_int(50), 2)

    # Step past the Normal AI's first decision pass (tick 31 for player 2).
    for _i in 50:
        sim.step()

    # The human HQ is unexplored by the AI: it must not be a valid attack target.
    if brain._pick_attack_target(sim) != null:
        push_error("[ai_adv] the AI must not target structures it has never seen"); ok = false
    # The scouting manager should have put the only idle unit to work.
    if brain.scout_id != ai_unit.id:
        push_error("[ai_adv] the AI should assign its idle unit as a scout"); ok = false
    if not ai_unit.has_target and ai_unit.order_type == Entity.ORDER_NONE:
        push_error("[ai_adv] the scout should have received a move order"); ok = false

    # Reveal the human base to the AI: targeting should now work.
    sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(9), Fx.from_int(9), 2)
    for _i in 10:
        sim.step()
    var target: Entity = brain._pick_attack_target(sim)
    if target == null or target.owner_player != 1:
        push_error("[ai_adv] once explored, the enemy base should be a valid attack target"); ok = false
    return ok


# ---- 3. Squad retreat threshold -----------------------------------------------------

static func _test_squad_retreat() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x4E74EA7)
    sim.register_player(2, 0, "AI")
    var members: Array = []
    var entities: Array = []
    for i in 6:
        var e: Entity = sim.spawn(Templates.get_template(&"light_tank"),
            Fx.from_int(10 + i), Fx.from_int(10), 2)
        members.append(e.id)
        entities.append(e)

    var squad := AISquad.new()
    squad.member_ids = members.duplicate()
    squad.initial_count = members.size()
    squad.target_x = Fx.from_int(40)
    squad.target_y = Fx.from_int(40)
    squad.retreat_x = Fx.from_int(5)
    squad.retreat_y = Fx.from_int(5)
    squad.has_retreat_point = true

    # Kill four of the six members: 33% survivors < 35% retreat threshold.
    for i in 4:
        entities[i].health = 0
        entities[i].active = false
    sim.step()
    squad.tick(sim)

    if squad.state != AISquad.STATE_DONE:
        push_error("[ai_adv] a mauled squad should disband after retreating"); ok = false
    var survivor: Entity = entities[5]
    if survivor.order_type != Entity.ORDER_MOVE:
        push_error("[ai_adv] surviving members should receive a retreat move order"); ok = false
    else:
        var dx: int = (survivor.order_x >> 16) - 5
        var dy: int = (survivor.order_y >> 16) - 5
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if (dx if dx > dy else dy) > 3:
            push_error("[ai_adv] the retreat order should head back to the retreat point"); ok = false
    return ok


# ---- 4. Harvester flee ---------------------------------------------------------------

static func _test_harvester_flee() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0xF1EE)
    sim.register_player(1, 0, "Economy")
    sim.register_player(2, 0, "Raider")

    sim.spawn(Templates.get_template(&"building_refinery"), Fx.from_int(5), Fx.from_int(5), 1)
    var harvester: Entity = sim.spawn(Templates.get_template(&"harvester"), Fx.from_int(6), Fx.from_int(5), 1)
    sim.spawn(Templates.get_template(&"resource_field"), Fx.from_int(20), Fx.from_int(5), 0)

    # Let the harvester head out and start gathering.
    for _i in 600:
        sim.step()

    # A raider arrives at the field. The raider holds fire so the harvester
    # survives long enough to demonstrate the flee behaviour.
    var raider: Entity = sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(21), Fx.from_int(6), 2)
    sim.queue_command({"type": Commands.CMD_SET_STANCE, "execution_tick": sim.tick_count, "sort_id": 1,
        "entity_ids": [raider.id], "stance": Entity.STANCE_HOLD_FIRE})

    var fled: bool = false
    for _i in 400:
        sim.step()
        if not harvester.active:
            break
        var hm = null
        for mod in harvester.all_modules:
            if mod is HarvesterUpdate:
                hm = mod
        if hm != null and (hm.state == HarvesterUpdate.STATE_TRAVEL_TO_REFINERY \
                or hm.state == HarvesterUpdate.STATE_DELIVERING):
            fled = true
            break
    if not harvester.active:
        push_error("[ai_adv] the harvester should have survived the hold-fire raider"); ok = false
    if not fled:
        push_error("[ai_adv] a threatened harvester should break off toward its refinery"); ok = false
    return ok