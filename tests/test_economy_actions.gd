# TestEconomyActions — sell, repair, footprint freeing and unit-occupancy
# placement checks (Phase 1 follow-ups).

class_name TestEconomyActions
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    var m := MapData.new()
    m.setup(24, 24)
    m.biome_id = &"plains"
    m.players = 2

    var sim := SimulationServer.new(0x5E11)
    sim.register_player(1, 1000, "P1")
    sim.setup_pathfinding(m)
    var p1: Player = sim.get_player(1)

    var pp: Entity = sim.spawn(Templates.get_template(&"building_power_plant"), Fx.from_int(10), Fx.from_int(10), 1)
    var turret: Entity = sim.spawn(Templates.get_template(&"building_turret_av"), Fx.from_int(15), Fx.from_int(15), 1)

    if sim.path_grid.is_passable_cell(10, 10) or sim.path_grid.is_passable_cell(15, 15):
        push_error("[economy] building footprints should be blocked after spawning"); ok = false

    # ---- Sell: 50% refund and footprint freed.
    sim.queue_command({"type": Commands.CMD_SELL_BUILDING, "execution_tick": 1, "sort_id": 1,
        "building_id": pp.id})
    for _i in 3:
        sim.step()
    if p1.credits != 1150:
        push_error("[economy] selling a $300 structure should refund $150 (credits=%d)" % p1.credits); ok = false
    if sim.find_entity(pp.id) != null:
        push_error("[economy] sold structure should be removed"); ok = false
    if not sim.path_grid.is_passable_cell(10, 10):
        push_error("[economy] sold structure should free its footprint"); ok = false

    # ---- Destroyed structures also free their footprint.
    turret.health = 0
    turret.active = false
    for _i in 2:
        sim.step()
    if not sim.path_grid.is_passable_cell(15, 15):
        push_error("[economy] destroyed structure should free its footprint"); ok = false

    # ---- Repair: restores health at a credit cost.
    var hq: Entity = sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(8), Fx.from_int(16), 1)
    hq.health = 500   # 300 below max (800)
    var credits_before: int = p1.credits
    sim.queue_command({"type": Commands.CMD_REPAIR_BUILDING, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "building_id": hq.id})
    for _i in 400:
        sim.step()
    if hq.health != 800:
        push_error("[economy] repair should restore the structure to full health (health=%d)" % hq.health); ok = false
    if hq.repairing:
        push_error("[economy] repair flag should clear at full health"); ok = false
    if p1.credits >= credits_before:
        push_error("[economy] repair should cost credits"); ok = false

    # ---- Unit occupancy blocks placement.
    var rifleman: Entity = sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(14), Fx.from_int(10), 1)
    var pp_tmpl: UnitTemplate = Templates.get_template(&"building_power_plant")
    if sim.can_place_building(1, pp_tmpl, 14, 10):
        push_error("[economy] placement should be blocked while a unit stands on the footprint"); ok = false
    rifleman.pos_x = Fx.from_int(20)
    rifleman.pos_y = Fx.from_int(20)
    if not sim.can_place_building(1, pp_tmpl, 14, 10):
        push_error("[economy] placement should succeed once the unit has moved away"); ok = false

    if ok:
        print("[economy]      PASS")
    else:
        print("[economy]      FAIL")
    return ok