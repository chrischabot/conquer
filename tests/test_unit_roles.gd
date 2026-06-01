# TestUnitRoles — Part 17 mechanics backlog: medic healing, engineer capture,
# elite self-heal, aircraft ammo/rearm, production cancel refunds and
# multi-factory acceleration, plus run-vs-run CRC determinism of a scenario
# exercising all of them.

class_name TestUnitRoles
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_medic_heal() and ok
    ok = _test_engineer_capture() and ok
    ok = _test_elite_self_heal() and ok
    ok = _test_aircraft_rearm() and ok
    ok = _test_cancel_unit_refund() and ok
    ok = _test_multi_factory_bonus() and ok
    ok = _test_determinism() and ok
    if ok:
        print("[unit_roles]   PASS")
    else:
        print("[unit_roles]   FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), Fx.from_int(cx), Fx.from_int(cy), owner_id)


# ---- 1. Medic healing -------------------------------------------------------------

static func _test_medic_heal() -> bool:
    var sim := SimulationServer.new(0x11AA)
    sim.register_player(1, 1000, "P1")
    var wounded: Entity = _spawn(sim, &"rifleman", 10, 10, 1)
    wounded.health = 10
    _spawn(sim, &"medic", 11, 10, 1)
    for _i in 120:
        sim.step()
    if wounded.health <= 10:
        push_error("[unit_roles] the medic should heal a wounded friendly infantryman")
        return false
    return true


# ---- 2. Engineer capture ----------------------------------------------------------

static func _test_engineer_capture() -> bool:
    var sim := SimulationServer.new(0x22BB)
    sim.register_player(1, 1000, "P1")
    sim.register_player(2, 1000, "P2")
    var plant: Entity = _spawn(sim, &"building_power_plant", 20, 20, 2)
    var engineer: Entity = _spawn(sim, &"engineer", 21, 20, 1)
    for _i in 60:
        sim.step()
    var ok: bool = true
    if plant.owner_player != 1:
        push_error("[unit_roles] the engineer should capture the adjacent enemy structure")
        ok = false
    if engineer.active:
        push_error("[unit_roles] the engineer should be consumed by the capture")
        ok = false
    return ok


# ---- 3. Elite self-heal -----------------------------------------------------------

static func _test_elite_self_heal() -> bool:
    var sim := SimulationServer.new(0x33CC)
    sim.register_player(1, 1000, "P1")
    var tank: Entity = _spawn(sim, &"light_tank", 10, 10, 1)
    tank.rank = 2
    tank.health = 100
    for _i in 120:
        sim.step()
    if tank.health <= 100:
        push_error("[unit_roles] elite (rank 2) units should slowly self-heal")
        return false
    return true


# ---- 4. Aircraft ammo / rearm cycle ------------------------------------------------

static func _test_aircraft_rearm() -> bool:
    var sim := SimulationServer.new(0x44DD)
    sim.register_player(1, 1000, "P1")
    sim.register_player(2, 1000, "P2")
    var airfield: Entity = _spawn(sim, &"building_airfield", 10, 10, 1)
    var helo: Entity = _spawn(sim, &"recon_helo", 14, 10, 1)
    var victim: Entity = _spawn(sim, &"rifleman", 15, 10, 2)
    if helo.combat == null or helo.combat.weapon == null or helo.combat.weapon.ammo_capacity <= 0:
        push_error("[unit_roles] the recon helo should carry a finite ammo magazine")
        return false
    helo.combat.ammo = 1

    var ok: bool = true
    for _i in 60:
        sim.step()
    if victim.active and victim.health >= victim.template.max_health:
        push_error("[unit_roles] the helo should fire its last shot before rearming")
        ok = false
    if not helo.combat.rearming:
        push_error("[unit_roles] an empty aircraft should enter the rearming state")
        ok = false

    # Remove the practice target so nothing distracts the rearm trip, then give
    # the helo time to fly home and reload at the airfield.
    victim.health = 0
    victim.active = false
    for _i in 600:
        sim.step()
    if helo.combat.ammo != helo.combat.weapon.ammo_capacity or helo.combat.rearming:
        push_error("[unit_roles] the aircraft should reload to full ammo at its airfield (ammo=%d rearming=%s)"
            % [helo.combat.ammo, str(helo.combat.rearming)])
        ok = false
    var dx: int = (helo.pos_x - airfield.pos_x) >> 16
    var dy: int = (helo.pos_y - airfield.pos_y) >> 16
    if absi(dx) > 4 or absi(dy) > 4:
        push_error("[unit_roles] the rearming aircraft should have flown back near its airfield")
        ok = false
    return ok


# ---- 5. Cancel-unit refund ----------------------------------------------------------

static func _test_cancel_unit_refund() -> bool:
    var sim := SimulationServer.new(0x55EE)
    sim.register_player(1, 1000, "P1")
    var barracks: Entity = _spawn(sim, &"building_barracks", 10, 10, 1)
    sim.queue_command({
        "type": Commands.CMD_QUEUE_UNIT, "execution_tick": 0, "sort_id": 1,
        "building_id": barracks.id, "unit_type": &"rifleman",
    })
    sim.step()
    var p: Player = sim.get_player(1)
    var ok: bool = true
    if p.credits != 900:
        push_error("[unit_roles] queueing a rifleman should cost 100 credits")
        ok = false
    sim.queue_command({
        "type": Commands.CMD_CANCEL_UNIT, "execution_tick": 1, "sort_id": 1,
        "building_id": barracks.id,
    })
    sim.step()
    if p.credits != 1000:
        push_error("[unit_roles] cancelling the queued unit should refund its full cost (credits=%d)" % p.credits)
        ok = false
    var pm: ProductionUpdate = null
    for m in barracks.all_modules:
        if m is ProductionUpdate:
            pm = m
    if pm == null or not pm.queue.is_empty():
        push_error("[unit_roles] the cancelled unit should leave the production queue")
        ok = false
    return ok


# ---- 6. Multi-factory acceleration ----------------------------------------------------

static func _test_multi_factory_bonus() -> bool:
    var single := SimulationServer.new(0x66FF)
    single.register_player(1, 5000, "P1")
    var b1: Entity = _spawn(single, &"building_barracks", 10, 10, 1)
    single.queue_command({
        "type": Commands.CMD_QUEUE_UNIT, "execution_tick": 0, "sort_id": 1,
        "building_id": b1.id, "unit_type": &"rifleman",
    })

    var twin := SimulationServer.new(0x66FF)
    twin.register_player(1, 5000, "P1")
    var b2: Entity = _spawn(twin, &"building_barracks", 10, 10, 1)
    _spawn(twin, &"building_barracks", 16, 10, 1)
    twin.queue_command({
        "type": Commands.CMD_QUEUE_UNIT, "execution_tick": 0, "sort_id": 1,
        "building_id": b2.id, "unit_type": &"rifleman",
    })

    for _i in 40:
        single.step()
        twin.step()

    var single_remaining: int = _head_remaining(b1)
    var twin_remaining: int = _head_remaining(b2)
    if twin_remaining < 0 or single_remaining < 0:
        push_error("[unit_roles] both factories should still be building after 40 ticks")
        return false
    if twin_remaining >= single_remaining:
        push_error("[unit_roles] a second factory of the same kind should accelerate production (%d vs %d)"
            % [twin_remaining, single_remaining])
        return false
    return true


static func _head_remaining(factory: Entity) -> int:
    for m in factory.all_modules:
        if m is ProductionUpdate:
            if m.queue.is_empty():
                return -1
            return int(m.queue[0]["remaining_quarters"])
    return -1


# ---- 7. Run-vs-run determinism with the new mechanics ---------------------------------

static func _test_determinism() -> bool:
    var a: int = _scenario_crc()
    var b: int = _scenario_crc()
    if a != b:
        push_error("[unit_roles] identical runs with the new mechanics diverged: 0x%08X vs 0x%08X" % [a, b])
        return false
    return true


static func _scenario_crc() -> int:
    var sim := SimulationServer.new(0xABCD01)
    sim.register_player(1, 3000, "P1")
    sim.register_player(2, 3000, "P2")
    _spawn(sim, &"building_airfield", 8, 8, 1)
    _spawn(sim, &"building_barracks", 12, 8, 1)
    _spawn(sim, &"building_power_plant", 8, 12, 2)
    _spawn(sim, &"building_turret_av", 14, 14, 2)
    var helo: Entity = _spawn(sim, &"recon_helo", 10, 12, 1)
    helo.combat.ammo = 2
    var medic_target: Entity = _spawn(sim, &"rifleman", 9, 9, 1)
    medic_target.health = 12
    _spawn(sim, &"medic", 10, 9, 1)
    _spawn(sim, &"engineer", 9, 12, 1)
    var elite: Entity = _spawn(sim, &"light_tank", 11, 10, 1)
    elite.rank = 2
    elite.health = 120
    for i in 4:
        _spawn(sim, &"rifleman", 13 + i, 13, 2)
    for _i in 600:
        sim.step()
    return sim.state_crc32()