# TestCombatPolish — Part 19: gates, turret facing, terrain line of fire and
# the paratroopers support power.

class_name TestCombatPolish
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_gate() and ok
    ok = _test_turret_facing() and ok
    ok = _test_line_of_fire() and ok
    ok = _test_paradrop() and ok
    if ok:
        print("[polish]       PASS  (gate auto-open, turret facing delay, ridge blocks fire, paradrop)")
    else:
        print("[polish]       FAIL")
    return ok


static func _flat_map(w: int, h: int) -> MapData:
    var map := MapData.new()
    map.setup(w, h)
    map.seed_value = 9100
    map.biome_id = &"plains"
    return map


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


# Gates: closed (impassable) by default, open while an owner unit is adjacent,
# closed again when it leaves, and an enemy unit alone never opens them.
static func _test_gate() -> bool:
    var map: MapData = _flat_map(40, 40)
    var sim := SimulationServer.new(0x6A7E0001)
    sim.register_player(1, 1000, "Owner")
    sim.register_player(2, 1000, "Enemy")
    sim.setup_pathfinding(map)

    var gate: Entity = _spawn(sim, &"building_gate", 20, 20, 1)
    assert(gate != null)
    if sim.path_grid.is_passable_cell(20, 20):
        push_error("[polish] a freshly placed gate should block its cell")
        return false

    # Own rifleman walks up next to the gate -> it opens.
    var guard: Entity = _spawn(sim, &"rifleman", 19, 20, 1)
    for _i in 30:
        sim.step()
    if not sim.path_grid.is_passable_cell(20, 20):
        push_error("[polish] the gate should open for an adjacent owner unit")
        return false

    # The owner walks away -> the gate closes again.
    guard.pos_x = MapData.cell_to_fx(8)
    guard.pos_y = MapData.cell_to_fx(20)
    for _j in 30:
        sim.step()
    if sim.path_grid.is_passable_cell(20, 20):
        push_error("[polish] the gate should close once no friendly unit is near")
        return false

    # An enemy unit alone keeps it closed.
    var intruder: Entity = _spawn(sim, &"rifleman", 21, 20, 2)
    intruder.stance = Entity.STANCE_HOLD_FIRE
    for _k in 30:
        sim.step()
    if sim.path_grid.is_passable_cell(20, 20):
        push_error("[polish] an enemy unit must not open the gate")
        return false
    return true


# Turret facing: a heavy tank facing away from its target must rotate before
# its first shot lands, so the target is untouched for the first few ticks.
static func _test_turret_facing() -> bool:
    var sim := SimulationServer.new(0x6A7E0002)
    sim.register_player(1, 1000, "Tanks")
    sim.register_player(2, 1000, "Targets")
    var tank: Entity = _spawn(sim, &"heavy_tank", 10, 10, 1)
    tank.facing16 = 0   # facing north; the target stands south
    var victim: Entity = _spawn(sim, &"rifleman", 10, 14, 2)
    victim.stance = Entity.STANCE_HOLD_FIRE
    var full_health: int = victim.health

    for _i in 2:
        sim.step()
    if victim.health < full_health:
        push_error("[polish] the tank fired before it could have rotated to face its target")
        return false
    for _j in 40:
        sim.step()
    if victim.health >= full_health:
        push_error("[polish] the tank should fire once it has rotated onto the target")
        return false
    return true


# Terrain line of fire: a ridge between attacker and target blocks direct fire;
# flattening the ridge lets the attack proceed.
static func _test_line_of_fire() -> bool:
    var map: MapData = _flat_map(30, 30)
    for y in range(13, 18):
        map.set_elevation(15, y, 2)
    var sim := SimulationServer.new(0x6A7E0003)
    sim.register_player(1, 1000, "Attacker")
    sim.register_player(2, 1000, "Defender")
    sim.setup_pathfinding(map)

    var tank: Entity = _spawn(sim, &"heavy_tank", 13, 15, 1)
    tank.facing16 = 2   # already facing east toward the target
    var bunker: Entity = _spawn(sim, &"building_power_plant", 17, 15, 2)
    var full_health: int = bunker.health

    for _i in 90:
        sim.step()
    if bunker.health < full_health:
        push_error("[polish] fire across a higher ridge should be blocked")
        return false

    for y2 in range(13, 18):
        map.set_elevation(15, y2, 0)
    for _j in 240:
        sim.step()
    if bunker.health >= full_health:
        push_error("[polish] fire should land once the ridge no longer blocks line of sight")
        return false
    return true


# Paratroopers: a fully charged drop spawns riflemen around the target point.
static func _test_paradrop() -> bool:
    var map: MapData = _flat_map(40, 40)
    var sim := SimulationServer.new(0x6A7E0004)
    sim.register_player(1, 1000, "Airborne")
    sim.setup_pathfinding(map)
    _spawn(sim, &"building_airfield", 10, 10, 1)
    var p: Player = sim.get_player(1)
    p.power_charges[&"paratroopers"] = 2700

    sim.queue_command({
        "type": Commands.CMD_USE_POWER,
        "execution_tick": sim.tick_count,
        "sort_id": 1,
        "player_id": 1,
        "power_id": &"paratroopers",
        "target_x": MapData.cell_to_fx(25),
        "target_y": MapData.cell_to_fx(25),
    })
    sim.step()

    var troopers: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == 1 and e.template != null and e.template.id == &"rifleman":
            var dx: int = (e.pos_x >> 16) - 25
            var dy: int = (e.pos_y >> 16) - 25
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            if dx <= 3 and dy <= 3:
                troopers += 1
    if troopers < 5:
        push_error("[polish] the paradrop should land 5 riflemen near the target (got %d)" % troopers)
        return false
    if int(p.power_charges.get(&"paratroopers", -1)) >= 2700:
        push_error("[polish] firing the paradrop should reset its charge")
        return false
    return true