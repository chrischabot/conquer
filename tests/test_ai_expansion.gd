# TestAIExpansion — Part 17 AI/fog backlog: counter-composition, AI expansion
# via MCV, TeamType-style attack team templates and shroud regrowth.

class_name TestAIExpansion
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_counter_composition() and ok
    ok = _test_mcv_queued_when_rich() and ok
    ok = _test_mcv_expansion_deploy() and ok
    ok = _test_team_template_wave() and ok
    ok = _test_shroud_regrowth() and ok
    if ok:
        print("[ai_expand]    PASS")
    else:
        print("[ai_expand]    FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), Fx.from_int(cx), Fx.from_int(cy), owner_id)


# ---- 1. Counter-composition --------------------------------------------------------

static func _test_counter_composition() -> bool:
    var sim := SimulationServer.new(0xC0117E)
    sim.register_player(1, 3000, "Air player")
    sim.register_player(2, 6000, "AI")
    # AI base.
    _spawn(sim, &"building_hq", 20, 20, 2)
    _spawn(sim, &"building_power_plant", 15, 20, 2)
    _spawn(sim, &"building_barracks", 20, 25, 2)
    _spawn(sim, &"building_refinery", 25, 20, 2)
    _spawn(sim, &"harvester", 27, 22, 2)
    _spawn(sim, &"resource_field", 30, 30, 0)
    # A visible enemy air force parked far outside everyone's reach.
    for i in 4:
        var helo: Entity = _spawn(sim, &"attack_helo", 50 + i, 52, 1)
        helo.stance = Entity.STANCE_HOLD_FIRE
    sim.register_ai_player(2, AIDifficulty.NORMAL)

    for _i in 3600:
        sim.step()

    var rockets: int = 0
    var rifles: int = 0
    for e in sim.entities:
        if not e.active or e.owner_player != 2 or e.template == null:
            continue
        if e.template.id == &"rocket_soldier":
            rockets += 1
        elif e.template.id == &"rifleman":
            rifles += 1
    if rockets < 2 or rockets <= rifles:
        push_error("[ai_expand] facing an air force the AI should favour AA infantry (rockets=%d rifles=%d)"
            % [rockets, rifles])
        return false
    return true


# ---- 2. MCV queued when rich ---------------------------------------------------------

static func _test_mcv_queued_when_rich() -> bool:
    var sim := SimulationServer.new(0xC0117F)
    sim.register_player(1, 1000, "Other")
    sim.register_player(2, 12000, "AI")
    _spawn(sim, &"building_hq", 20, 20, 2)
    _spawn(sim, &"building_power_plant", 15, 20, 2)
    _spawn(sim, &"building_war_factory", 20, 26, 2)
    _spawn(sim, &"building_refinery", 25, 20, 2)
    _spawn(sim, &"harvester", 27, 22, 2)
    _spawn(sim, &"resource_field", 30, 30, 0)
    # A distant unworked field worth expanding toward.
    _spawn(sim, &"resource_field", 55, 55, 0)
    sim.register_ai_player(2, AIDifficulty.NORMAL)
    sim.get_player(2).tech_level = 3

    var war_factory: Entity = null
    for e in sim.entities:
        if e.template != null and e.template.id == &"building_war_factory":
            war_factory = e
    for _i in 300:
        sim.step()

    var queued_or_built: bool = false
    for m in war_factory.all_modules:
        if m is ProductionUpdate:
            for q in m.queue:
                if q.get("unit_type", &"") == &"mcv":
                    queued_or_built = true
    for e2 in sim.entities:
        if e2.active and e2.owner_player == 2 and e2.template != null and e2.template.id == &"mcv":
            queued_or_built = true
    if not queued_or_built:
        push_error("[ai_expand] a rich tech-3 AI with a distant free field should queue an MCV")
        return false
    return true


# ---- 3. MCV expansion deployment -------------------------------------------------------

static func _test_mcv_expansion_deploy() -> bool:
    var sim := SimulationServer.new(0xC01180)
    sim.register_player(1, 1000, "Other")
    sim.register_player(2, 4000, "AI")
    _spawn(sim, &"building_hq", 10, 10, 2)
    _spawn(sim, &"building_power_plant", 6, 10, 2)
    _spawn(sim, &"resource_field", 40, 40, 0)
    _spawn(sim, &"mcv", 30, 30, 2)
    sim.register_ai_player(2, AIDifficulty.NORMAL)

    for _i in 2000:
        sim.step()

    var hq_count: int = 0
    var mcv_left: int = 0
    for e in sim.entities:
        if not e.active or e.owner_player != 2 or e.template == null:
            continue
        if e.template.id == &"building_hq":
            hq_count += 1
        elif e.template.id == &"mcv":
            mcv_left += 1
    if hq_count < 2 or mcv_left > 0:
        push_error("[ai_expand] the AI should drive its MCV to the free field and deploy a second base (hq=%d mcv=%d)"
            % [hq_count, mcv_left])
        return false
    return true


# ---- 4. TeamType-style attack team templates ---------------------------------------------

static func _test_team_template_wave() -> bool:
    var sim := SimulationServer.new(0xC01181)
    sim.register_player(1, 1000, "Defender")
    sim.register_player(2, 4000, "AI")
    _spawn(sim, &"building_hq", 20, 20, 2)
    # Idle army big enough to trigger a wave (Normal wave size 9).
    for i in 4:
        _spawn(sim, &"light_tank", 22 + i, 24, 2)
    for i in 3:
        _spawn(sim, &"rocket_soldier", 22 + i, 26, 2)
    for i in 3:
        _spawn(sim, &"rifleman", 22 + i, 27, 2)
    for i in 2:
        _spawn(sim, &"scout_buggy", 22 + i, 28, 2)
    # Something to attack.
    _spawn(sim, &"building_power_plant", 50, 50, 1)
    var brain: AIPlayer = sim.register_ai_player(2, AIDifficulty.NORMAL)

    for _i in 120:
        sim.step()

    if brain.squads.is_empty():
        push_error("[ai_expand] the AI should have launched an attack squad")
        return false
    var first: AISquad = brain.squads[0]
    # The balanced personality's first template is 3 tanks + 2 rockets + 2 rifles = 7.
    if first.initial_count != 7:
        push_error("[ai_expand] the wave should follow the personality's team template (size=%d, expected 7)"
            % first.initial_count)
        return false
    return true


# ---- 5. Shroud regrowth -------------------------------------------------------------------

static func _test_shroud_regrowth() -> bool:
    var m := MapData.new()
    m.setup(48, 48)
    m.biome_id = &"plains"

    var sim := SimulationServer.new(0xC01182)
    sim.register_player(1, 1000, "P1")
    sim.setup_visibility(m)
    sim.vision.shroud_regrowth = true
    sim.vision.regrow_delay_ticks = 60

    var scout: Entity = _spawn(sim, &"rifleman", 10, 10, 1)
    for _i in 12:
        sim.step()
    if not sim.vision.is_explored(1, 10, 10):
        push_error("[ai_expand] the scout's own cell should be explored")
        return false
    scout.health = 0
    scout.active = false
    for _i in 240:
        sim.step()
    if sim.vision.is_explored(1, 10, 10):
        push_error("[ai_expand] with shroud regrowth enabled the abandoned area should re-shroud")
        return false
    return true