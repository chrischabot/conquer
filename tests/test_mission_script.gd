# TestMissionScript — the deterministic mission script / trigger engine (Part 14).

class_name TestMissionScript
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_rules_and_victory() and ok
    ok = _test_area_trigger_and_defeat() and ok
    if ok:
        print("[mission]      PASS")
    else:
        print("[mission]      FAIL")
    return ok


# ---- Scenario A: objectives, timed tagged wave, counters, victory ----------------

static func _scenario_a() -> Dictionary:
    var sim := SimulationServer.new(0x5C81B7)
    sim.register_player(1, 2000, "Player")
    sim.register_player(2, 2000, "Enemy")

    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(12), 1)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(12), Fx.from_int(14), 1)
    # The enemy outpost the mission asks the player to destroy.
    var outpost: Entity = sim.spawn(Templates.get_template(&"building_power_plant"),
        Fx.from_int(40), Fx.from_int(40), 2)

    var script := ScriptEngine.new()
    # Manually tag the pre-placed outpost so TAGGED_DESTROYED can watch it.
    script.tags["outpost"] = [outpost.id]
    script.add_rules([
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "destroy", "text": "Destroy the outpost"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Commander, destroy the enemy outpost."},
                {"type": ScriptEngine.ACT_SET_FLAG, "flag": "briefed", "value": true},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 60}],
            "actions": [
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rifleman", "count": 3,
                    "cx": 30, "cy": 30, "owner": 2, "tag": "raiders",
                    "order": "attack_move", "order_cx": 12, "order_cy": 12},
                {"type": ScriptEngine.ACT_ADD_COUNTER, "counter": "waves", "amount": 1},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Raiders inbound!"},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_COUNTER_AT_LEAST, "counter": "waves", "value": 1},
                {"type": ScriptEngine.COND_FLAG_IS, "flag": "briefed", "value": true}],
            "actions": [{"type": ScriptEngine.ACT_GIVE_CREDITS, "player": 1, "amount": 500}],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "outpost"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "destroy"},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
    ])
    sim.attach_mission(script)

    # Run for a while: briefing + wave should fire.
    for _i in 200:
        sim.step()

    var raiders_spawned: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == 2 and e.template != null and e.template.id == &"rifleman":
            raiders_spawned += 1

    var messages: Array = script.take_messages()

    # Destroy the outpost: the tagged-destroyed rule should declare victory.
    outpost.health = 0
    outpost.active = false
    for _i in 40:
        sim.step()

    return {
        "crc": sim.state_crc32(),
        "raiders": raiders_spawned,
        "messages": messages.size(),
        "objectives": script.objectives.size(),
        "objective_complete": script._objective_state("destroy") == ScriptEngine.OBJECTIVE_COMPLETE,
        "credits": sim.get_player(1).credits,
        "winner": sim.winner_player,
    }


static func _test_rules_and_victory() -> bool:
    var a: Dictionary = _scenario_a()
    var b: Dictionary = _scenario_a()
    var ok: bool = true
    if int(a["raiders"]) < 3:
        push_error("[mission] the timed wave should have spawned 3 raiders"); ok = false
    if int(a["messages"]) < 2:
        push_error("[mission] briefing and raid messages should have been queued"); ok = false
    if int(a["objectives"]) != 1:
        push_error("[mission] one objective should exist"); ok = false
    if int(a["credits"]) != 2500:
        push_error("[mission] the counter+flag rule should have granted 500 credits (got %d)" % int(a["credits"])); ok = false
    if not bool(a["objective_complete"]):
        push_error("[mission] destroying the outpost should complete the objective"); ok = false
    if int(a["winner"]) != 1:
        push_error("[mission] the victory action should declare player 1 the winner"); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[mission] identical mission runs diverged"); ok = false
    return ok


# ---- Scenario B: area trigger and scripted defeat --------------------------------

static func _test_area_trigger_and_defeat() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x5C81B8)
    sim.register_player(1, 0, "Player")
    sim.register_player(2, 0, "Enemy")
    # Scripted mission: the default structures rule is off; the script decides.
    sim.victory_rule_enabled = false

    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(8), Fx.from_int(8), 1)
    var runner: Entity = sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(8), Fx.from_int(12), 1)

    var script := ScriptEngine.new()
    script.add_rules([
        {
            "conditions": [{"type": ScriptEngine.COND_AREA_HAS_PLAYER_UNITS,
                "player": 1, "cx": 30, "cy": 12, "radius": 3, "count": 1}],
            "actions": [{"type": ScriptEngine.ACT_SET_FLAG, "flag": "reached", "value": true},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Checkpoint reached."}],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ])
    sim.attach_mission(script)

    # The area trigger must not fire before the unit arrives.
    for _i in 30:
        sim.step()
    if bool(script.flags.get("reached", false)):
        push_error("[mission] the area trigger fired before any unit reached the area"); ok = false

    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "entity_ids": [runner.id], "target_x": Fx.from_int(30), "target_y": Fx.from_int(12),
    })
    for _i in 400:
        sim.step()
    if not bool(script.flags.get("reached", false)):
        push_error("[mission] the area trigger should fire once the unit arrives"); ok = false
    if sim.winner_player != 0:
        push_error("[mission] no result should be declared yet"); ok = false

    # Losing the only structure triggers the scripted defeat (player 2 wins).
    for e in sim.entities:
        if e.template != null and e.template.id == &"building_hq":
            e.health = 0
            e.active = false
    for _i in 30:
        sim.step()
    if sim.winner_player != 2:
        push_error("[mission] scripted defeat should hand the win to player 2 (got %d)" % sim.winner_player); ok = false
    return ok