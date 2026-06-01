# TestGarrison — Part 20: garrisonable neutral structures.

class_name TestGarrison
extends RefCounted

const TICKS_BOARD: int = 240
const TICKS_FIGHT: int = 300


static func run() -> bool:
    var a: Dictionary = _run_scenario()
    var b: Dictionary = _run_scenario()
    var ok: bool = true
    if not bool(a["captured"]):
        push_error("[garrison] garrisoning infantry should give the player control of the outpost")
        ok = false
    if int(a["occupants"]) != 2:
        push_error("[garrison] both riflemen should be inside the outpost (got %d)" % int(a["occupants"]))
        ok = false
    if not bool(a["intruder_killed"]):
        push_error("[garrison] the garrison should gun down the nearby enemy")
        ok = false
    if not bool(a["released"]):
        push_error("[garrison] ungarrisoning should release both riflemen and return the outpost to neutral")
        ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[garrison] identical garrison scenarios diverged: 0x%08X vs 0x%08X"
            % [int(a["crc"]), int(b["crc"])])
        ok = false
    if ok:
        print("[garrison]     PASS  (capture by garrison, garrison fire, release to neutral, CRC equality)")
    else:
        print("[garrison]     FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), owner_id)


static func _run_scenario() -> Dictionary:
    var map := MapData.new()
    map.setup(40, 40)
    map.seed_value = 5500
    map.biome_id = &"plains"
    var sim := SimulationServer.new(0x6A221501)
    sim.map_crc_value = map.map_crc()
    sim.register_player(1, 2000, "Squad")
    sim.register_player(2, 2000, "Raiders")
    sim.setup_pathfinding(map)

    var outpost: Entity = _spawn(sim, &"building_outpost", 20, 20, 0)
    var r1: Entity = _spawn(sim, &"rifleman", 17, 20, 1)
    var r2: Entity = _spawn(sim, &"rifleman", 17, 21, 1)

    sim.queue_command({
        "type": Commands.CMD_GARRISON,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "structure_id": outpost.id,
        "entity_ids": [r1.id, r2.id],
    })
    var gu: GarrisonUpdate = null
    for m in outpost.all_modules:
        if m is GarrisonUpdate:
            gu = m
    assert(gu != null)

    for _i in TICKS_BOARD:
        sim.step()
        if gu.occupant_count() >= 2:
            break
    var captured: bool = outpost.owner_player == 1
    var occupants: int = gu.occupant_count()

    # An enemy wanders into range: the garrison opens fire.
    var intruder: Entity = _spawn(sim, &"rifleman", 24, 20, 2)
    intruder.stance = Entity.STANCE_HOLD_FIRE
    var intruder_killed: bool = false
    for _j in TICKS_FIGHT:
        sim.step()
        if not intruder.active:
            intruder_killed = true
            break

    # Release the squad: the outpost returns to neutral.
    sim.queue_command({
        "type": Commands.CMD_UNGARRISON,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "structure_id": outpost.id,
    })
    for _k in 10:
        sim.step()
    var released_count: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == 1 and e.template != null and e.template.id == &"rifleman":
            released_count += 1
    var released: bool = released_count == 2 and outpost.owner_player == 0 and gu.occupant_count() == 0

    return {
        "captured": captured,
        "occupants": occupants,
        "intruder_killed": intruder_killed,
        "released": released,
        "crc": sim.state_crc32(),
    }