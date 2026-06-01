# TestFogAdvanced — team vision, ghost building memory, stealth/detection and
# fog-aware target acquisition (Part 9 follow-ups).

class_name TestFogAdvanced
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_team_vision() and ok
    ok = _test_ghost_memory() and ok
    ok = _test_stealth_detection() and ok
    ok = _test_fog_aware_acquisition() and ok
    if ok:
        print("[fog_adv]      PASS")
    else:
        print("[fog_adv]      FAIL")
    return ok


static func _flat_map(size: int) -> MapData:
    var m := MapData.new()
    m.setup(size, size)
    m.biome_id = &"plains"
    m.players = 2
    return m


# ---- 1. Team vision ---------------------------------------------------------------

static func _test_team_vision() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x7EA1)
    sim.register_player(1, 0, "A")
    sim.register_player(2, 0, "B")
    sim.register_player(3, 0, "C")
    sim.set_alliance(1, 3)
    sim.setup_visibility(_flat_map(32))

    sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(20), Fx.from_int(20), 3)
    for _i in 6:
        sim.step()

    if not sim.vision.is_visible(1, 20, 20):
        push_error("[fog_adv] ally vision should be shared with player 1"); ok = false
    if sim.vision.is_visible(2, 20, 20):
        push_error("[fog_adv] non-allied player 2 should not see the ally's unit"); ok = false
    if not sim.vision.is_explored(1, 20, 20):
        push_error("[fog_adv] explored state should also be shared with allies"); ok = false
    return ok


# ---- 2. Ghost memory of enemy buildings ---------------------------------------------

static func _test_ghost_memory() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x6057)
    sim.register_player(1, 0, "Scout")
    sim.register_player(2, 0, "Owner")
    sim.setup_visibility(_flat_map(40))

    var enemy_pp: Entity = sim.spawn(Templates.get_template(&"building_power_plant"),
        Fx.from_int(20), Fx.from_int(20), 2)
    var scout: Entity = sim.spawn(Templates.get_template(&"scout_buggy"),
        Fx.from_int(18), Fx.from_int(20), 1)
    for _i in 6:
        sim.step()
    if not sim.vision.is_ghost_known(1, enemy_pp.id):
        push_error("[fog_adv] visible enemy building should be recorded as a ghost"); ok = false

    # Move the scout far away: the cell falls back to fog but the ghost persists.
    scout.pos_x = Fx.from_int(2)
    scout.pos_y = Fx.from_int(2)
    for _i in 6:
        sim.step()
    if sim.vision.is_visible(1, 20, 20):
        push_error("[fog_adv] the building cell should no longer be visible"); ok = false
    if not sim.vision.is_ghost_known(1, enemy_pp.id):
        push_error("[fog_adv] the ghost should persist while the cell is fogged"); ok = false

    # Destroy the building while unseen: the ghost still persists...
    enemy_pp.health = 0
    enemy_pp.active = false
    for _i in 6:
        sim.step()
    if not sim.vision.is_ghost_known(1, enemy_pp.id):
        push_error("[fog_adv] the ghost should persist until the player revisits the cell"); ok = false

    # ...until the player sees the cell again.
    scout.pos_x = Fx.from_int(18)
    scout.pos_y = Fx.from_int(20)
    for _i in 6:
        sim.step()
    if sim.vision.is_ghost_known(1, enemy_pp.id):
        push_error("[fog_adv] revisiting the cell should clear the stale ghost"); ok = false
    return ok


# ---- 3. Stealth + detectors ----------------------------------------------------------

static func _test_stealth_detection() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x57EA17)
    sim.register_player(1, 0, "Defender")
    sim.register_player(2, 0, "Sneak")

    var rocket: Entity = sim.spawn(Templates.get_template(&"rocket_soldier"),
        Fx.from_int(10), Fx.from_int(10), 1)
    var sneak: Entity = sim.spawn(Templates.get_template(&"stealth"),
        Fx.from_int(12), Fx.from_int(10), 2)
    # Keep the stealth fighter passive so it doesn't shoot back.
    sim.queue_command({"type": Commands.CMD_SET_STANCE, "execution_tick": 0, "sort_id": 1,
        "entity_ids": [sneak.id], "stance": Entity.STANCE_HOLD_FIRE})

    if sim.is_detected(sneak, 1):
        push_error("[fog_adv] a stealth unit with no detector nearby should be undetected"); ok = false
    for _i in 240:
        sim.step()
    if sneak.health < sneak.template.max_health:
        push_error("[fog_adv] an undetected stealth unit must not be engaged"); ok = false

    # A detector (recon helo) arrives: the stealth fighter becomes targetable.
    sim.spawn(Templates.get_template(&"recon_helo"), Fx.from_int(11), Fx.from_int(11), 1)
    if not sim.is_detected(sneak, 1):
        push_error("[fog_adv] a detector within sight range should reveal the stealth unit"); ok = false
    for _i in 600:
        sim.step()
    if sneak.active and sneak.health >= sneak.template.max_health:
        push_error("[fog_adv] a detected stealth unit should be engaged"); ok = false
    if rocket == null:
        ok = false
    return ok


# ---- 4. Fog-aware acquisition ----------------------------------------------------------

static func _test_fog_aware_acquisition() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0xF06A)
    sim.register_player(1, 0, "Gunner")
    sim.register_player(2, 0, "Hidden")
    sim.setup_visibility(_flat_map(40))

    # Artillery: weapon range 6 cells, sight only 5 — the target sits in weapon
    # range but outside the gunner's own vision.
    var arty: Entity = sim.spawn(Templates.get_template(&"artillery"),
        Fx.from_int(10), Fx.from_int(10), 1)
    var victim: Entity = sim.spawn(Templates.get_template(&"rifleman"),
        Fx.from_int(16), Fx.from_int(10), 2)
    sim.queue_command({"type": Commands.CMD_SET_STANCE, "execution_tick": 0, "sort_id": 1,
        "entity_ids": [victim.id], "stance": Entity.STANCE_HOLD_FIRE})

    for _i in 240:
        sim.step()
    if victim.health < victim.template.max_health:
        push_error("[fog_adv] artillery must not engage a target its team cannot see"); ok = false

    # A spotter walks up next to the target: now the artillery may fire.
    sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(14), Fx.from_int(10), 1)
    for _i in 600:
        sim.step()
    if victim.active and victim.health >= victim.template.max_health:
        push_error("[fog_adv] artillery should engage once a spotter reveals the target"); ok = false
    if arty == null:
        ok = false
    return ok