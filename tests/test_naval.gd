# TestNaval — Part 19: the naval warfare domain.
#
# A synthetic map with a lake proves: the Shipyard may only be placed on water
# adjacent to the base, vessels produced by the Shipyard enter the world on
# water, vessels move across the lake without ever leaving water (the naval
# path domain), a gunboat sinks/destroys a shore target, and the whole
# scenario is bit-for-bit deterministic across runs.

class_name TestNaval
extends RefCounted

const TICKS_PRODUCTION: int = 700
const TICKS_MOVE: int = 700
const TICKS_COMBAT: int = 400


static func run() -> bool:
    var a: Dictionary = _run_scenario()
    var b: Dictionary = _run_scenario()
    var ok: bool = true

    if not bool(a["place_water_ok"]):
        push_error("[naval] shipyard placement on water beside the base should be legal")
        ok = false
    if bool(a["place_land_ok"]):
        push_error("[naval] shipyard placement on land must be rejected")
        ok = false
    if bool(a["place_far_ok"]):
        push_error("[naval] shipyard placement far from the base must be rejected (adjacency)")
        ok = false
    if not bool(a["vessel_built"]):
        push_error("[naval] the shipyard should produce a gunboat")
        ok = false
    if not bool(a["spawned_on_water"]):
        push_error("[naval] the produced vessel must enter the world on a water cell")
        ok = false
    if not bool(a["arrived"]):
        push_error("[naval] the vessel should reach its water destination")
        ok = false
    if not bool(a["stayed_on_water"]):
        push_error("[naval] the vessel must never leave water while moving")
        ok = false
    if not bool(a["shore_target_destroyed"]):
        push_error("[naval] the gunboat should destroy the shore target")
        ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[naval] identical naval scenarios diverged: 0x%08X vs 0x%08X"
            % [int(a["crc"]), int(b["crc"])])
        ok = false

    if ok:
        print("[naval]        PASS  (water placement, naval production, water-only movement, shore combat, CRC equality)")
    else:
        print("[naval]        FAIL")
    return ok


# A 64x64 clear map with a rectangular lake on the east side.
static func _make_map() -> MapData:
    var map := MapData.new()
    map.setup(64, 64)
    map.seed_value = 7700
    map.biome_id = &"plains"
    for cy in range(10, 31):
        for cx in range(30, 51):
            map.set_terrain(cx, cy, MapData.CELL_WATER)
    return map


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _run_scenario() -> Dictionary:
    var map: MapData = _make_map()
    var sim := SimulationServer.new(0x0A0B0C0D)
    sim.map_crc_value = map.map_crc()
    sim.register_player(1, 8000, "Navy")
    sim.register_player(2, 8000, "Shore")
    sim.setup_pathfinding(map)

    var p1: Player = sim.get_player(1)
    p1.tech_level = 2

    # Land base near the shore.
    var hq: Entity = _spawn(sim, &"building_hq", 26, 20, 1)
    _spawn(sim, &"building_power_plant", 24, 14, 1)
    assert(hq != null)

    var shipyard_tmpl: UnitTemplate = Templates.get_template(&"building_shipyard")
    var place_water_ok: bool = sim.can_place_building(1, shipyard_tmpl, 31, 18)
    var place_land_ok: bool = sim.can_place_building(1, shipyard_tmpl, 18, 18)
    var place_far_ok: bool = sim.can_place_building(1, shipyard_tmpl, 45, 26)

    # Shipyard on the water beside the base; queue a gunboat.
    var yard: Entity = _spawn(sim, &"building_shipyard", 32, 19, 1)
    var pm: ProductionUpdate = null
    for m in yard.all_modules:
        if m is ProductionUpdate:
            pm = m
    assert(pm != null)
    pm.queue_unit(sim, 1, &"gunboat")

    var boat: Entity = null
    for _i in TICKS_PRODUCTION:
        sim.step()
        if boat == null:
            for e in sim.entities:
                if e.active and e.owner_player == 1 and e.template != null and e.template.id == &"gunboat":
                    boat = e
                    break
        if boat != null:
            break
    var vessel_built: bool = boat != null
    var spawned_on_water: bool = false
    if vessel_built:
        spawned_on_water = map.get_terrain(boat.pos_x >> 16, boat.pos_y >> 16) == MapData.CELL_WATER

    # Send the boat across the lake; it must stay on water the whole way.
    var stayed_on_water: bool = true
    var arrived: bool = false
    if vessel_built:
        sim.queue_command({
            "type": Commands.CMD_MOVE,
            "execution_tick": sim.tick_count + 1,
            "sort_id": 1,
            "entity_ids": [boat.id],
            "target_x": MapData.cell_to_fx(46),
            "target_y": MapData.cell_to_fx(26),
            "spread": false,
        })
        for _j in TICKS_MOVE:
            sim.step()
            var t: int = map.get_terrain(boat.pos_x >> 16, boat.pos_y >> 16)
            if t != MapData.CELL_WATER:
                stayed_on_water = false
            var dx: int = (boat.pos_x >> 16) - 46
            var dy: int = (boat.pos_y >> 16) - 26
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            if dx <= 1 and dy <= 1:
                arrived = true
                break

    # A shore target within gun range of the lake's edge: the gunboat engages it.
    var victim: Entity = _spawn(sim, &"rifleman", 48, 32, 2)
    var shore_target_destroyed: bool = false
    if vessel_built:
        sim.queue_command({
            "type": Commands.CMD_ATTACK_MOVE,
            "execution_tick": sim.tick_count + 1,
            "sort_id": 1,
            "entity_ids": [boat.id],
            "target_x": MapData.cell_to_fx(48),
            "target_y": MapData.cell_to_fx(29),
            "spread": false,
        })
        for _k in TICKS_COMBAT:
            sim.step()
            if not victim.active:
                shore_target_destroyed = true
                break

    return {
        "place_water_ok": place_water_ok,
        "place_land_ok": place_land_ok,
        "place_far_ok": place_far_ok,
        "vessel_built": vessel_built,
        "spawned_on_water": spawned_on_water,
        "arrived": arrived,
        "stayed_on_water": stayed_on_water,
        "shore_target_destroyed": shore_target_destroyed,
        "crc": sim.state_crc32(),
    }