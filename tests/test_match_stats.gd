# TestMatchStats — per-player match statistics for the score screen (Part 14).

class_name TestMatchStats
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # ---- Units built ---------------------------------------------------------
    var sim := SimulationServer.new(0x57A75)
    var p1: Player = sim.register_player(1, 1000, "Builder")
    sim.spawn(Templates.get_template(&"building_power_plant"), Fx.from_int(6), Fx.from_int(10), 1)
    var barracks: Entity = sim.spawn(Templates.get_template(&"building_barracks"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.queue_command({"type": Commands.CMD_QUEUE_UNIT, "execution_tick": 1, "sort_id": 1,
        "building_id": barracks.id, "unit_type": &"rifleman"})
    for _i in 200:
        sim.step()
    if p1.units_built != 1:
        push_error("[stats] completing a unit should increment units_built (got %d)" % p1.units_built); ok = false

    # ---- Structures built ------------------------------------------------------
    var sim2 := SimulationServer.new(0x57A76)
    var p2: Player = sim2.register_player(1, 5000, "Architect")
    var hq: Entity = sim2.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim2.spawn(Templates.get_template(&"building_power_plant"), Fx.from_int(6), Fx.from_int(10), 1)
    sim2.queue_command({"type": Commands.CMD_QUEUE_BUILDING, "execution_tick": 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_silo"})
    for _i in 200:
        sim2.step()
    sim2.queue_command({"type": Commands.CMD_PLACE_BUILDING, "execution_tick": sim2.tick_count + 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_silo", "cx": 14, "cy": 10})
    for _i in 5:
        sim2.step()
    if p2.structures_built != 1:
        push_error("[stats] placing a structure should increment structures_built (got %d)" % p2.structures_built); ok = false

    # ---- Credits harvested -------------------------------------------------------
    var sim3 := SimulationServer.new(0x57A77)
    var p3: Player = sim3.register_player(1, 0, "Prospector")
    sim3.spawn(Templates.get_template(&"building_refinery"), Fx.from_int(10), Fx.from_int(10), 1)
    sim3.spawn(Templates.get_template(&"harvester"), Fx.from_int(12), Fx.from_int(10), 1)
    sim3.spawn(Templates.get_template(&"resource_field"), Fx.from_int(16), Fx.from_int(10), 0)
    for _i in 1200:
        sim3.step()
    if p3.credits_harvested <= 0:
        push_error("[stats] harvester deposits should accumulate credits_harvested"); ok = false
    if p3.credits_harvested != p3.credits:
        push_error("[stats] with no other income, harvested credits should equal the credit balance"); ok = false

    if ok:
        print("[stats]        PASS")
    else:
        print("[stats]        FAIL")
    return ok