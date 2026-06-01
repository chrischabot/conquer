# TestFogOfWar — sight stamping, elevation rule, and explored persistence.

class_name TestFogOfWar
extends RefCounted


static func run() -> bool:
    var ok: bool = true

    # Synthetic 32x32 flat map with a level-2 plateau at x 20..27, y 10..17.
    var m := MapData.new()
    m.setup(32, 32)
    m.biome_id = &"plains"
    m.players = 2
    for y in range(10, 18):
        for x in range(20, 28):
            m.set_elevation(x, y, 2)

    var sim := SimulationServer.new(777)
    sim.setup_visibility(m)
    var rifleman: UnitTemplate = Templates.get_template(&"rifleman")     # sight 3, ground
    var helo: UnitTemplate = Templates.get_template(&"recon_helo")       # sight 6, aircraft

    # Unit A on flat ground at (10,10).
    var a: Entity = sim.spawn(rifleman, MapData.cell_to_fx(10), MapData.cell_to_fx(10), 1)
    sim.step()   # tick 0 -> vision recompute

    if not sim.vision.is_visible(1, 10, 10):
        push_error("[fog] own cell should be visible"); ok = false
    if not sim.vision.is_visible(1, 12, 10):
        push_error("[fog] cell within sight radius should be visible"); ok = false
    if sim.vision.is_visible(1, 14, 10):
        push_error("[fog] cell beyond sight radius should not be visible"); ok = false
    if sim.vision.is_visible(1, 25, 25):
        push_error("[fog] far cell should not be visible"); ok = false
    if sim.vision.is_explored(1, 25, 25):
        push_error("[fog] far cell should not be explored"); ok = false

    # Elevation rule: ground unit at (18,13) (level 0) cannot see plateau cell (21,13).
    sim.spawn(rifleman, MapData.cell_to_fx(18), MapData.cell_to_fx(13), 1)
    for _i in 6:
        sim.step()
    if sim.vision.is_visible(1, 21, 13):
        push_error("[fog] low ground should not see onto the plateau"); ok = false

    # A unit standing on the plateau sees plateau cells.
    sim.spawn(rifleman, MapData.cell_to_fx(22), MapData.cell_to_fx(13), 1)
    for _i in 6:
        sim.step()
    if not sim.vision.is_visible(1, 24, 13):
        push_error("[fog] a unit on the plateau should see the plateau"); ok = false

    # Aircraft ignore the elevation rule.
    sim.spawn(helo, MapData.cell_to_fx(2), MapData.cell_to_fx(13), 2)
    for _i in 6:
        sim.step()
    # The helo (owner 2, at level 0, x=2) is 6+ cells from the plateau edge, so
    # check a plateau-adjacent rule directly for player 2 by spawning closer.
    sim.spawn(helo, MapData.cell_to_fx(18), MapData.cell_to_fx(13), 2)
    for _i in 6:
        sim.step()
    if not sim.vision.is_visible(2, 21, 13):
        push_error("[fog] aircraft should see onto the plateau"); ok = false

    # Explored persistence: move unit A far away; its old cells stay explored
    # but are no longer visible.
    a.pos_x = MapData.cell_to_fx(4)
    a.pos_y = MapData.cell_to_fx(28)
    for _i in 6:
        sim.step()
    if sim.vision.is_visible(1, 12, 10):
        push_error("[fog] old position should no longer be visible"); ok = false
    if not sim.vision.is_explored(1, 12, 10):
        push_error("[fog] old position should remain explored"); ok = false

    if ok:
        print("[fog]          PASS")
    else:
        print("[fog]          FAIL")
    return ok