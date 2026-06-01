# TestConstruction — Construction Yard queueing, placement legality, footprint
# stamping and refunds (Part 11).

class_name TestConstruction
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_queue_and_place() and ok
    ok = _test_map_legality_and_stamping() and ok
    if ok:
        print("[construction] PASS")
    else:
        print("[construction] FAIL")
    return ok


# ---- Helpers -------------------------------------------------------------------

static func _construction_module(yard: Entity) -> ConstructionUpdate:
    for m in yard.all_modules:
        if m is ConstructionUpdate:
            return m
    return null


static func _count_of(sim: SimulationServer, type_id: StringName, owner_id: int) -> int:
    var n: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == owner_id and e.template != null and e.template.id == type_id:
            n += 1
    return n


# ---- Scenario A: queue / gate / place / cancel (no map) -------------------------

static func _run_scenario_a() -> Dictionary:
    var sim := SimulationServer.new(0xB011D)
    sim.register_player(1, 5000, "Builder")
    var hq: Entity = sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    var cu: ConstructionUpdate = _construction_module(hq)
    var p1: Player = sim.get_player(1)
    var notes: Dictionary = {"ok": true}

    # Tech gating: Advanced Power needs tech 2; player is tech 1.
    sim.queue_command({"type": Commands.CMD_QUEUE_BUILDING, "execution_tick": 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_adv_power"})
    # Accepted build: Power Plant ($300).
    sim.queue_command({"type": Commands.CMD_QUEUE_BUILDING, "execution_tick": 2, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_power_plant"})
    for _i in 5:
        sim.step()
    if p1.credits != 4700:
        push_error("[construction] expected $4700 after queueing (tech-gated build must not charge), got %d" % p1.credits)
        notes["ok"] = false
    if cu == null or cu.current_type != &"building_power_plant":
        push_error("[construction] power plant should be under construction")
        notes["ok"] = false

    # Complete the build (cost 300 -> 300 ticks at full power).
    for _i in 320:
        sim.step()
    if cu.ready_type != &"building_power_plant":
        push_error("[construction] power plant should be READY after its build time")
        notes["ok"] = false

    # Placement too far from the base is rejected (adjacency rule).
    sim.queue_command({"type": Commands.CMD_PLACE_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_power_plant", "cx": 40, "cy": 40})
    for _i in 3:
        sim.step()
    if _count_of(sim, &"building_power_plant", 1) != 0:
        push_error("[construction] out-of-radius placement should be rejected")
        notes["ok"] = false
    if cu.ready_type != &"building_power_plant":
        push_error("[construction] rejected placement must keep the ready slot")
        notes["ok"] = false

    # Legal placement next to the HQ succeeds and clears the ready slot.
    sim.queue_command({"type": Commands.CMD_PLACE_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_power_plant", "cx": 14, "cy": 10})
    for _i in 3:
        sim.step()
    if _count_of(sim, &"building_power_plant", 1) != 1:
        push_error("[construction] legal placement should spawn the structure")
        notes["ok"] = false
    if cu.ready_type != &"":
        push_error("[construction] placement should clear the ready slot")
        notes["ok"] = false

    # Cancel refunds the full cost of an in-progress build.
    var before_cancel: int = p1.credits
    sim.queue_command({"type": Commands.CMD_QUEUE_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_power_plant"})
    for _i in 10:
        sim.step()
    sim.queue_command({"type": Commands.CMD_CANCEL_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id})
    for _i in 3:
        sim.step()
    if p1.credits != before_cancel:
        push_error("[construction] cancel should refund the full cost (had %d, now %d)" % [before_cancel, p1.credits])
        notes["ok"] = false
    if cu.is_busy():
        push_error("[construction] cancel should clear the build slot")
        notes["ok"] = false

    # Insufficient credits: a Refinery ($2000) with only $100 must be rejected.
    p1.credits = 100
    sim.queue_command({"type": Commands.CMD_QUEUE_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_refinery"})
    for _i in 3:
        sim.step()
    if p1.credits != 100 or cu.is_busy():
        push_error("[construction] unaffordable build must be rejected")
        notes["ok"] = false

    notes["crc"] = sim.state_crc32()
    return notes


static func _test_queue_and_place() -> bool:
    var a: Dictionary = _run_scenario_a()
    var b: Dictionary = _run_scenario_a()
    var ok: bool = bool(a["ok"])
    if int(a["crc"]) != int(b["crc"]):
        push_error("[construction] scenario diverged between identical runs")
        ok = false
    return ok


# ---- Scenario B: terrain legality + footprint stamping on a synthetic map -------

static func _test_map_legality_and_stamping() -> bool:
    var ok: bool = true
    var m := MapData.new()
    m.setup(24, 24)
    m.biome_id = &"plains"
    m.players = 2
    for y in 24:
        m.set_terrain(20, y, MapData.CELL_WATER)

    var sim := SimulationServer.new(0xB011E)
    sim.register_player(1, 5000, "Builder")
    sim.setup_pathfinding(m)
    var hq: Entity = sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)

    # The HQ footprint (3x3 centred on cell 10,10) must now block movement.
    if sim.path_grid.is_passable_cell(10, 10):
        push_error("[construction] HQ footprint should be stamped impassable"); ok = false

    var pp: UnitTemplate = Templates.get_template(&"building_power_plant")
    # Footprint touching water is illegal.
    if sim.can_place_building(1, pp, 19, 10):
        push_error("[construction] placement onto water should be illegal"); ok = false
    # Overlapping the HQ footprint is illegal.
    if sim.can_place_building(1, pp, 10, 10):
        push_error("[construction] placement over the HQ should be illegal"); ok = false
    # Clear ground beside the base is legal.
    if not sim.can_place_building(1, pp, 14, 10):
        push_error("[construction] clear ground beside the base should be legal"); ok = false

    # Build + place through the command stream, then verify the new footprint blocks cells.
    sim.queue_command({"type": Commands.CMD_QUEUE_BUILDING, "execution_tick": 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_power_plant"})
    for _i in 330:
        sim.step()
    sim.queue_command({"type": Commands.CMD_PLACE_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id, "building_type": &"building_power_plant", "cx": 14, "cy": 10})
    for _i in 3:
        sim.step()
    if _count_of(sim, &"building_power_plant", 1) != 1:
        push_error("[construction] map-scenario placement should spawn the structure"); ok = false
    if sim.path_grid.is_passable_cell(14, 10) or sim.path_grid.is_passable_cell(15, 11):
        push_error("[construction] placed building should stamp its footprint impassable"); ok = false
    return ok