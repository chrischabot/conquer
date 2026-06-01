# TestLogistics — Part 17 economy/logistics backlog: silo storage caps, instant
# wall placement, infantry transports, and run-vs-run determinism.

class_name TestLogistics
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_silo_cap() and ok
    ok = _test_wall_placement() and ok
    ok = _test_transport_cycle() and ok
    ok = _test_determinism() and ok
    if ok:
        print("[logistics]    PASS")
    else:
        print("[logistics]    FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), Fx.from_int(cx), Fx.from_int(cy), owner_id)


# ---- 1. Silo storage cap -------------------------------------------------------------

static func _test_silo_cap() -> bool:
    var sim := SimulationServer.new(0x510C)
    var p: Player = sim.register_player(1, 1900, "Capped")
    _spawn(sim, &"building_refinery", 10, 10, 1)     # storage 2000
    _spawn(sim, &"harvester", 12, 10, 1)
    _spawn(sim, &"resource_field", 16, 10, 0)
    for _i in 1200:
        sim.step()
    if p.credit_capacity != 2000:
        push_error("[logistics] a lone refinery should give 2000 storage (got %d)" % p.credit_capacity)
        return false
    if p.credits != 2000:
        push_error("[logistics] deposits should clamp at the storage capacity (credits=%d)" % p.credits)
        return false
    if p.credits_harvested != 100:
        push_error("[logistics] only the stored share should count as harvested (got %d)" % p.credits_harvested)
        return false
    return true


# ---- 2. Instant wall placement ----------------------------------------------------------

static func _test_wall_placement() -> bool:
    var sim := SimulationServer.new(0x57AB)
    var p: Player = sim.register_player(1, 5000, "Mason")
    _spawn(sim, &"building_hq", 10, 10, 1)
    sim.queue_command({"type": Commands.CMD_PLACE_WALL, "execution_tick": 1, "sort_id": 1,
        "player_id": 1, "cx": 14, "cy": 10})
    # Far outside the base adjacency radius: must be rejected.
    sim.queue_command({"type": Commands.CMD_PLACE_WALL, "execution_tick": 1, "sort_id": 2,
        "player_id": 1, "cx": 40, "cy": 40})
    for _i in 3:
        sim.step()
    var ok: bool = true
    var walls: int = 0
    for e in sim.entities:
        if e.active and e.template != null and e.template.id == &"building_wall":
            walls += 1
            if (e.pos_x >> 16) > 30:
                push_error("[logistics] the out-of-radius wall segment should be rejected")
                ok = false
    if walls != 1:
        push_error("[logistics] exactly one wall segment should have been placed (got %d)" % walls)
        ok = false
    if p.credits != 4900:
        push_error("[logistics] one wall segment should cost 100 credits (credits=%d)" % p.credits)
        ok = false
    return ok


# ---- 3. Transport load / unload -----------------------------------------------------------

static func _test_transport_cycle() -> bool:
    var sim := SimulationServer.new(0x7841)
    var p: Player = sim.register_player(1, 1000, "Pilot")
    var transport: Entity = _spawn(sim, &"transport_helo", 10, 10, 1)
    var passengers: Array = []
    for i in 7:
        passengers.append(_spawn(sim, &"rifleman", 12, 9 + i, 1))
    passengers[0].health = 30   # preserved through the trip

    var ids: Array = []
    for e in passengers:
        ids.append(e.id)
    sim.queue_command({"type": Commands.CMD_LOAD_TRANSPORT, "execution_tick": 1, "sort_id": 1,
        "transport_id": transport.id, "entity_ids": ids})
    for _i in 600:
        sim.step()

    var module: TransportUpdate = null
    for m in transport.all_modules:
        if m is TransportUpdate:
            module = m
    var ok: bool = true
    if module == null:
        push_error("[logistics] the transport helo should carry a TransportUpdate module")
        return false
    if module.passenger_count() != TransportUpdate.CAPACITY:
        push_error("[logistics] the transport should fill to capacity (got %d)" % module.passenger_count())
        ok = false
    if module.boarding_ids.size() != 7 - TransportUpdate.CAPACITY:
        push_error("[logistics] excess boarding orders should be retained (got %d)" % module.boarding_ids.size())
        ok = false
    if p.losses != 0:
        push_error("[logistics] boarding must not count as losses")
        ok = false
    var aboard_missing: int = 0
    for e2 in passengers:
        if sim.find_entity(e2.id) == null:
            aboard_missing += 1
    if aboard_missing != TransportUpdate.CAPACITY:
        push_error("[logistics] boarded infantry should leave the world (missing=%d)" % aboard_missing)
        ok = false

    # Fly elsewhere and unload.
    transport.pos_x = Fx.from_int(30)
    transport.pos_y = Fx.from_int(30)
    sim.queue_command({"type": Commands.CMD_UNLOAD_TRANSPORT, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "transport_id": transport.id})
    for _i in 5:
        sim.step()
    if module.passenger_count() != 0:
        push_error("[logistics] unloading should empty the manifest")
        ok = false
    var unloaded: int = 0
    var preserved_health: bool = false
    for e3 in sim.entities:
        if not e3.active or e3.owner_player != 1 or e3.template == null or e3.template.id != &"rifleman":
            continue
        var cx: int = e3.pos_x >> 16
        var cy: int = e3.pos_y >> 16
        if absi(cx - 30) <= 4 and absi(cy - 30) <= 4:
            unloaded += 1
            if e3.health == 30:
                preserved_health = true
    if unloaded != TransportUpdate.CAPACITY:
        push_error("[logistics] unloading should respawn every passenger near the transport (got %d)" % unloaded)
        ok = false
    if not preserved_health:
        push_error("[logistics] passenger health should survive the trip")
        ok = false
    return ok


# ---- 4. Run-vs-run determinism ---------------------------------------------------------------

static func _test_determinism() -> bool:
    var a: int = _scenario_crc()
    var b: int = _scenario_crc()
    if a != b:
        push_error("[logistics] identical runs with walls/transports/caps diverged: 0x%08X vs 0x%08X" % [a, b])
        return false
    return true


static func _scenario_crc() -> int:
    var sim := SimulationServer.new(0x10615)
    sim.register_player(1, 2500, "P1")
    _spawn(sim, &"building_hq", 10, 10, 1)
    _spawn(sim, &"building_refinery", 16, 10, 1)
    _spawn(sim, &"harvester", 18, 12, 1)
    _spawn(sim, &"resource_field", 22, 10, 0)
    var transport: Entity = _spawn(sim, &"transport_helo", 8, 14, 1)
    var ids: Array = []
    for i in 3:
        ids.append(_spawn(sim, &"rifleman", 10, 14 + i, 1).id)
    sim.queue_command({"type": Commands.CMD_PLACE_WALL, "execution_tick": 2, "sort_id": 1,
        "player_id": 1, "cx": 13, "cy": 8})
    sim.queue_command({"type": Commands.CMD_LOAD_TRANSPORT, "execution_tick": 3, "sort_id": 1,
        "transport_id": transport.id, "entity_ids": ids})
    sim.queue_command({"type": Commands.CMD_UNLOAD_TRANSPORT, "execution_tick": 400, "sort_id": 1,
        "transport_id": transport.id})
    for _i in 600:
        sim.step()
    return sim.state_crc32()