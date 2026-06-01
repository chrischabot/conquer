# TestNavalAdvanced — Part 20: submarines (sonar detection) and naval transports.

class_name TestNavalAdvanced
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_submarine_stealth() and ok
    ok = _test_naval_transport() and ok
    if ok:
        print("[naval_adv]    PASS  (submarine hidden until sonar contact, naval transport ferries infantry across)")
    else:
        print("[naval_adv]    FAIL")
    return ok


# A 64x64 map with a lake on the east side (same shape as the naval suite).
static func _make_map() -> MapData:
    var map := MapData.new()
    map.setup(64, 64)
    map.seed_value = 7800
    map.biome_id = &"plains"
    for cy in range(10, 31):
        for cx in range(30, 51):
            map.set_terrain(cx, cy, MapData.CELL_WATER)
    return map


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _test_submarine_stealth() -> bool:
    var map: MapData = _make_map()
    var sim := SimulationServer.new(0x50B0001)
    sim.register_player(1, 2000, "Sub")
    sim.register_player(2, 2000, "Patrol")
    sim.setup_pathfinding(map)

    var sub: Entity = _spawn(sim, &"submarine", 40, 20, 1)
    sub.stance = Entity.STANCE_HOLD_FIRE
    var patrol: Entity = _spawn(sim, &"gunboat", 43, 20, 2)
    var full: int = sub.health

    for _i in 150:
        sim.step()
    if sub.health < full:
        push_error("[naval_adv] an undetected submarine must not be targetable")
        return false

    # A destroyer (sonar) joins the patrol: the submarine is revealed and hit.
    _spawn(sim, &"destroyer", 44, 22, 2)
    var damaged: bool = false
    for _j in 400:
        sim.step()
        if sub.health < full:
            damaged = true
            break
    if not damaged:
        push_error("[naval_adv] a destroyer's sonar should reveal the submarine to the patrol")
        return false
    return true


static func _test_naval_transport() -> bool:
    var map: MapData = _make_map()
    var sim := SimulationServer.new(0x50B0002)
    sim.register_player(1, 2000, "Ferry")
    sim.setup_pathfinding(map)

    var ferry: Entity = _spawn(sim, &"naval_transport", 31, 20, 1)
    var r1: Entity = _spawn(sim, &"rifleman", 29, 20, 1)
    var r2: Entity = _spawn(sim, &"rifleman", 29, 21, 1)

    var tu: TransportUpdate = null
    for m in ferry.all_modules:
        if m is TransportUpdate:
            tu = m
    assert(tu != null)

    sim.queue_command({
        "type": Commands.CMD_LOAD_TRANSPORT,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "transport_id": ferry.id,
        "entity_ids": [r1.id, r2.id],
    })
    for _i in 240:
        sim.step()
        if tu.passenger_count() >= 2:
            break
    if tu.passenger_count() != 2:
        push_error("[naval_adv] both riflemen should board the naval transport (got %d)" % tu.passenger_count())
        return false

    # Ferry across the lake to the eastern shoreline and unload onto the beach.
    sim.queue_command({
        "type": Commands.CMD_MOVE,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "entity_ids": [ferry.id],
        "target_x": MapData.cell_to_fx(50),
        "target_y": MapData.cell_to_fx(20),
        "spread": false,
    })
    var arrived: bool = false
    for _j in 800:
        sim.step()
        var fcx: int = ferry.pos_x >> 16
        var fcy: int = ferry.pos_y >> 16
        if fcx >= 50 and absi(fcy - 20) <= 1:
            arrived = true
            break
    if not arrived:
        push_error("[naval_adv] the naval transport should reach the far shoreline")
        return false

    sim.queue_command({
        "type": Commands.CMD_UNLOAD_TRANSPORT,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "transport_id": ferry.id,
    })
    for _k in 10:
        sim.step()
    var landed: int = 0
    for e in sim.entities:
        if not e.active or e.owner_player != 1 or e.template == null or e.template.id != &"rifleman":
            continue
        var cx: int = e.pos_x >> 16
        var cy: int = e.pos_y >> 16
        if map.is_passable(cx, cy) and map.get_terrain(cx, cy) != MapData.CELL_WATER and cx >= 49:
            landed += 1
    if landed != 2:
        push_error("[naval_adv] both riflemen should disembark on the far shore (got %d)" % landed)
        return false
    return true