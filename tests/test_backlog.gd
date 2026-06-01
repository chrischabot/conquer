# TestBacklog — Part 21 / 1.4: the backlog-completion features.
#
#   * Aegis Shield halves incoming damage for shielded units.
#   * Firing from high ground adds +25% damage.
#   * Destroyed vehicles leave a neutral husk that decays away.
#   * CMD_ASSIGN_HARVEST sends harvesters to the chosen field.
#   * The AI queues a Shipyard near water, places it on water and queues a
#     vessel; the AI garrisons a nearby neutral outpost.
#   * The timed crate-respawn rule keeps crates on the map.
#   * Mod enable overrides persist and runtime template registration works.

class_name TestBacklog
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_aegis_shield() and ok
    ok = _test_high_ground() and ok
    ok = _test_husk() and ok
    ok = _test_harvester_assignment() and ok
    ok = _test_ai_navy() and ok
    ok = _test_ai_garrison() and ok
    ok = _test_crate_respawn() and ok
    ok = _test_mod_registry() and ok
    if ok:
        print("[backlog]      PASS  (aegis shield, high ground, husks, harvester orders, AI navy/garrison, crate respawn, mod registry)")
    else:
        print("[backlog]      FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _flat_map(w: int, h: int, seed_v: int) -> MapData:
    var map := MapData.new()
    map.setup(w, h)
    map.seed_value = seed_v
    map.biome_id = &"plains"
    return map


static func _lake_map() -> MapData:
    var map: MapData = _flat_map(64, 64, 8800)
    for cy in range(10, 31):
        for cx in range(30, 51):
            map.set_terrain(cx, cy, MapData.CELL_WATER)
    return map


# ---- Aegis Shield -----------------------------------------------------------------

static func _test_aegis_shield() -> bool:
    var sim := SimulationServer.new(0xAE6150001)
    sim.register_player(1, 3000, "Attacker")
    sim.register_player(2, 3000, "Defender")
    var tank: Entity = _spawn(sim, &"heavy_tank", 10, 10, 1)
    tank.facing16 = 4
    var victim: Entity = _spawn(sim, &"rifleman", 10, 13, 2)
    victim.stance = Entity.STANCE_HOLD_FIRE
    _spawn(sim, &"building_research", 30, 30, 2)
    var p2: Player = sim.get_player(2)
    p2.power_charges[&"aegis_shield"] = 3000

    sim.queue_command({
        "type": Commands.CMD_USE_POWER,
        "execution_tick": sim.tick_count,
        "sort_id": 1,
        "player_id": 2,
        "power_id": &"aegis_shield",
        "target_x": victim.pos_x,
        "target_y": victim.pos_y,
    })
    for _i in 40:
        sim.step()
        if victim.health < 50:
            break
    if victim.shield_until_tick <= 0:
        push_error("[backlog] the Aegis Shield should mark friendly units as shielded")
        return false
    # Heavy tank vs infantry normally deals 10; the shield halves it to 5.
    if victim.health != 45:
        push_error("[backlog] a shielded rifleman should take half damage (health %d, expected 45)" % victim.health)
        return false
    return true


# ---- High ground ---------------------------------------------------------------------

static func _test_high_ground() -> bool:
    var map: MapData = _flat_map(30, 30, 8801)
    map.set_elevation(10, 10, 2)
    var sim := SimulationServer.new(0xAE6150002)
    sim.register_player(1, 3000, "Attacker")
    sim.register_player(2, 3000, "Defender")
    sim.setup_pathfinding(map)
    var tank: Entity = _spawn(sim, &"heavy_tank", 10, 10, 1)
    tank.facing16 = 4
    var victim: Entity = _spawn(sim, &"rifleman", 10, 13, 2)
    victim.stance = Entity.STANCE_HOLD_FIRE
    for _i in 40:
        sim.step()
        if victim.health < 50:
            break
    # 40 KINETIC vs infantry is 10; +25% high-ground bonus makes the shot 12.
    if victim.health != 38:
        push_error("[backlog] high ground should add +25%% damage (health %d, expected 38)" % victim.health)
        return false
    return true


# ---- Husks --------------------------------------------------------------------------

static func _test_husk() -> bool:
    var sim := SimulationServer.new(0xAE6150003)
    sim.register_player(1, 1000, "Owner")
    var tank: Entity = _spawn(sim, &"light_tank", 12, 12, 1)
    tank.health = 0
    tank.active = false
    for _i in 3:
        sim.step()
    var husk: Entity = null
    for e in sim.entities:
        if e.active and e.template != null and e.template.id == &"husk":
            husk = e
    if husk == null or husk.owner_player != 0:
        push_error("[backlog] a destroyed vehicle should leave a neutral husk")
        return false
    husk.health = 40
    for _j in 320:
        sim.step()
    for e2 in sim.entities:
        if e2.active and e2.template != null and e2.template.id == &"husk":
            push_error("[backlog] husks should decay away over time")
            return false
    return true


# ---- Harvester assignment --------------------------------------------------------------

static func _test_harvester_assignment() -> bool:
    var map: MapData = _flat_map(40, 40, 8802)
    var sim := SimulationServer.new(0xAE6150004)
    sim.register_player(1, 2000, "Miner")
    sim.setup_pathfinding(map)
    _spawn(sim, &"building_refinery", 10, 10, 1)
    var harvester: Entity = _spawn(sim, &"harvester", 12, 10, 1)
    var near_field: Entity = _spawn(sim, &"resource_field", 14, 10, 0)
    var far_field: Entity = _spawn(sim, &"resource_field", 32, 32, 0)
    sim.set_resource_field_credits(near_field.id, 2000)
    sim.set_resource_field_credits(far_field.id, 2000)

    sim.queue_command({
        "type": Commands.CMD_ASSIGN_HARVEST,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "entity_ids": [harvester.id],
        "field_id": far_field.id,
    })
    for _i in 30:
        sim.step()
    var hu: HarvesterUpdate = null
    for m in harvester.all_modules:
        if m is HarvesterUpdate:
            hu = m
    if hu == null or hu.target_field_id != far_field.id:
        push_error("[backlog] CMD_ASSIGN_HARVEST should retarget the harvester to the chosen field")
        return false
    return true


# ---- AI navy ------------------------------------------------------------------------------

static func _test_ai_navy() -> bool:
    var map: MapData = _lake_map()
    var sim := SimulationServer.new(0xAE6150005)
    sim.register_player(1, 1000, "Human")
    sim.register_player(2, 9000, "AI")
    sim.setup_pathfinding(map)
    _spawn(sim, &"building_power_plant", 6, 50, 1)
    var hq: Entity = _spawn(sim, &"building_hq", 24, 20, 2)
    _spawn(sim, &"building_power_plant", 20, 16, 2)
    var brain: AIPlayer = sim.register_ai_player(2, AIDifficulty.NORMAL, &"balanced")
    var p2: Player = sim.get_player(2)
    p2.tech_level = 2

    # The navy manager queues a Shipyard at the idle Construction Yard.
    brain._manage_navy(sim, p2)
    var cu: ConstructionUpdate = null
    for m in hq.all_modules:
        if m is ConstructionUpdate:
            cu = m
    if cu == null or cu.current_type != &"building_shipyard":
        push_error("[backlog] the AI should queue a Shipyard when water is near its base")
        return false

    # Force the build to completion and let the construction manager place it
    # (the ring search must find a legal water spot).
    cu.current_type = &""
    cu.ready_type = &"building_shipyard"
    brain._manage_construction(sim, p2)
    var shipyard: Entity = null
    for e in sim.entities:
        if e.active and e.owner_player == 2 and e.template != null and e.template.id == &"building_shipyard":
            shipyard = e
    if shipyard == null:
        push_error("[backlog] the AI should place its Shipyard on the water beside its base")
        return false
    if map.get_terrain(shipyard.pos_x >> 16, shipyard.pos_y >> 16) != MapData.CELL_WATER:
        push_error("[backlog] the AI Shipyard must stand on water")
        return false

    # The next navy pass queues a vessel from the personality's naval mix.
    brain._manage_navy(sim, p2)
    var pm: ProductionUpdate = null
    for m2 in shipyard.all_modules:
        if m2 is ProductionUpdate:
            pm = m2
    if pm == null or pm.queue.is_empty():
        push_error("[backlog] the AI should queue a vessel at its Shipyard")
        return false
    return true


# ---- AI garrison ----------------------------------------------------------------------------

static func _test_ai_garrison() -> bool:
    var map: MapData = _flat_map(60, 60, 8803)
    var sim := SimulationServer.new(0xAE6150006)
    sim.register_player(2, 4000, "AI")
    sim.setup_pathfinding(map)
    _spawn(sim, &"building_hq", 20, 20, 2)
    var outpost: Entity = _spawn(sim, &"building_outpost", 32, 20, 0)
    _spawn(sim, &"rifleman", 22, 22, 2)
    _spawn(sim, &"rifleman", 22, 24, 2)
    var brain: AIPlayer = sim.register_ai_player(2, AIDifficulty.NORMAL, &"balanced")

    brain._manage_garrisons(sim)
    var gu: GarrisonUpdate = null
    for m in outpost.all_modules:
        if m is GarrisonUpdate:
            gu = m
    if gu == null or gu.boarding_ids.size() < 2:
        push_error("[backlog] the AI should send riflemen to garrison the nearby outpost")
        return false
    for _i in 600:
        sim.step()
        if gu.occupant_count() >= 2:
            break
    if gu.occupant_count() < 2 or outpost.owner_player != 2:
        push_error("[backlog] the AI's riflemen should occupy and claim the outpost")
        return false
    return true


# ---- Crate respawn -----------------------------------------------------------------------------

static func _test_crate_respawn() -> bool:
    var map: MapData = _flat_map(40, 40, 8804)
    var sim := SimulationServer.new(0xAE6150007)
    sim.register_player(1, 1000, "Solo")
    sim.setup_pathfinding(map)
    sim.crate_respawn_enabled = true
    for _i in SimulationServer.CRATE_RESPAWN_INTERVAL + 5:
        sim.step()
    for e in sim.entities:
        if e.active and e.template != null and e.template.id == &"crate":
            return true
    push_error("[backlog] the crate-respawn rule should keep crates on the map")
    return false


# ---- Mod registry ---------------------------------------------------------------------------------

static func _test_mod_registry() -> bool:
    # Per-user enable overrides take precedence over the manifest flag.
    ModLoader.set_enabled("Backlog Test Mod", true)
    if not ModLoader.is_enabled({"name": "Backlog Test Mod", "enabled": false}):
        push_error("[backlog] a user enable override should switch a disabled mod on")
        return false
    ModLoader.set_enabled("Backlog Test Mod", false)
    if ModLoader.is_enabled({"name": "Backlog Test Mod", "enabled": true}):
        push_error("[backlog] a user disable override should switch an enabled mod off")
        return false

    # Runtime template registration (the .tres data-pack path).
    var custom := UnitTemplate.new()
    custom.id = &"backlog_test_tank"
    custom.display_name = "Backlog Test Tank"
    custom.max_health = 777
    custom.cost = 1234
    custom.armor = ArmorDef.new()
    custom.primary_weapon = WeaponDef.new()
    if not Templates.register_template(custom):
        push_error("[backlog] runtime template registration should accept a valid template")
        return false
    var fetched: UnitTemplate = Templates.get_template(&"backlog_test_tank")
    if fetched == null or fetched.max_health != 777 or fetched.build_time_ticks != 1234:
        push_error("[backlog] the registered template should be retrievable with derived build time")
        return false
    return true