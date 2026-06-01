# TestCampaign — the scripted campaign vertical slice (Part 14).

class_name TestCampaign
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_all_missions_build() and ok
    ok = _test_mission1_flow() and ok
    if ok:
        print("[campaign]     PASS")
    else:
        print("[campaign]     FAIL")
    return ok


# ---- Every mission generates its map and populates a playable sim -----------------

static func _test_all_missions_build() -> bool:
    var ok: bool = true
    var ids: Array = Campaign.all_ids()
    if ids.size() < 3:
        push_error("[campaign] expected at least 3 missions, found %d" % ids.size()); ok = false
    for mid in ids:
        var def: MissionDef = Campaign.get_mission(mid)
        if def == null:
            push_error("[campaign] missing mission def for %s" % mid); ok = false
            continue
        if def.briefing.strip_edges().is_empty() or def.title.strip_edges().is_empty():
            push_error("[campaign] %s should have a title and briefing" % mid); ok = false
        var map: MapData = def.generate_map()
        if map == null:
            push_error("[campaign] %s failed to generate its map" % mid); ok = false
            continue
        var sim := SimulationServer.new(0xCA111 + int(String(mid).hash() & 0xFFFF))
        sim.setup_pathfinding(map)
        var script: ScriptEngine = Campaign.setup_mission(mid, sim, map)
        if script == null:
            push_error("[campaign] %s failed to set up" % mid); ok = false
            continue
        if sim.get_player(1) == null or sim.get_player(2) == null:
            push_error("[campaign] %s should register both players" % mid); ok = false
        var player_hq: bool = false
        for e in sim.entities:
            if e.active and e.owner_player == 1 and e.template != null and e.template.id == &"building_hq":
                player_hq = true
        if not player_hq:
            push_error("[campaign] %s should give the player a Headquarters" % mid); ok = false
        # A few ticks in, the briefing rule must have produced objectives + a message.
        for _i in 20:
            sim.step()
        if script.objectives.is_empty():
            push_error("[campaign] %s should declare objectives" % mid); ok = false
        if script.take_messages().is_empty():
            push_error("[campaign] %s should show a briefing message" % mid); ok = false
    return ok


# ---- Mission 1 plays out deterministically -----------------------------------------

static func _mission1_run(destroy_outpost: bool) -> Dictionary:
    var def: MissionDef = Campaign.get_mission(&"m1_foothold")
    var map: MapData = def.generate_map()
    var sim := SimulationServer.new(0xF007)
    sim.setup_pathfinding(map)
    var script: ScriptEngine = Campaign.setup_mission(&"m1_foothold", sim, map)

    var enemy_units_initial: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == 2 and e.template != null \
                and not String(e.template.id).begins_with("building_"):
            enemy_units_initial += 1

    # Run past the first raid wave (tick 1800).
    for _i in 1900:
        sim.step()

    var enemy_units_after_wave: int = 0
    for e2 in sim.entities:
        if e2.active and e2.owner_player == 2 and e2.template != null \
                and not String(e2.template.id).begins_with("building_"):
            enemy_units_after_wave += 1

    if destroy_outpost:
        for e3 in sim.entities:
            if e3.active and e3.owner_player == 2 and e3.template != null \
                    and String(e3.template.id).begins_with("building_"):
                e3.health = 0
                e3.active = false
        for _i in 40:
            sim.step()

    return {
        "crc": sim.state_crc32(),
        "wave_spawned": enemy_units_after_wave > enemy_units_initial,
        "winner": sim.winner_player,
        "objectives": script.objectives.size(),
    }


static func _test_mission1_flow() -> bool:
    var ok: bool = true
    var a: Dictionary = _mission1_run(true)
    var b: Dictionary = _mission1_run(true)

    if not bool(a["wave_spawned"]):
        push_error("[campaign] mission 1's first raid wave should have spawned"); ok = false
    if int(a["objectives"]) < 2:
        push_error("[campaign] mission 1 should declare two objectives"); ok = false
    if int(a["winner"]) != 1:
        push_error("[campaign] destroying the outpost should win mission 1 (got %d)" % int(a["winner"])); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[campaign] identical mission 1 runs diverged"); ok = false

    # Defeat path: losing every structure ends the mission against the player.
    var def: MissionDef = Campaign.get_mission(&"m1_foothold")
    var map: MapData = def.generate_map()
    var sim := SimulationServer.new(0xF008)
    sim.setup_pathfinding(map)
    Campaign.setup_mission(&"m1_foothold", sim, map)
    for _i in 30:
        sim.step()
    for e in sim.entities:
        if e.active and e.owner_player == 1 and e.template != null \
                and String(e.template.id).begins_with("building_"):
            e.health = 0
            e.active = false
    for _i in 30:
        sim.step()
    if sim.winner_player != 2:
        push_error("[campaign] losing every structure should fail the mission (got %d)" % sim.winner_player); ok = false
    return ok