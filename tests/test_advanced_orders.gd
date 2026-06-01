# TestAdvancedOrders — stances, patrol, queued waypoints and idle pursuit
# (Part 10 follow-ups).

class_name TestAdvancedOrders
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_hold_fire() and ok
    ok = _test_patrol() and ok
    ok = _test_queued_waypoints() and ok
    ok = _test_pursuit_and_return() and ok
    if ok:
        print("[adv_orders]   PASS")
    else:
        print("[adv_orders]   FAIL")
    return ok


# ---- 1. Hold fire ---------------------------------------------------------------

static func _test_hold_fire() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x57A4CE)
    sim.register_player(1, 0, "A")
    sim.register_player(2, 0, "B")
    var rifle: Entity = sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(5), Fx.from_int(5), 1)
    var victim: Entity = sim.spawn(Templates.get_template(&"engineer"), Fx.from_int(6), Fx.from_int(5), 2)

    sim.queue_command({"type": Commands.CMD_SET_STANCE, "execution_tick": 0, "sort_id": 1,
        "entity_ids": [rifle.id], "stance": Entity.STANCE_HOLD_FIRE})
    for _i in 200:
        sim.step()
    if not victim.active or victim.health < victim.template.max_health:
        push_error("[adv_orders] hold-fire unit must not damage anything"); ok = false

    # Lift the stance: the engineer should die quickly.
    sim.queue_command({"type": Commands.CMD_SET_STANCE, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "entity_ids": [rifle.id], "stance": Entity.STANCE_AGGRESSIVE})
    for _i in 300:
        sim.step()
    if victim.active:
        push_error("[adv_orders] aggressive unit should have destroyed the adjacent engineer"); ok = false
    return ok


# ---- 2. Patrol --------------------------------------------------------------------

static func _test_patrol() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0xA7901)
    sim.register_player(1, 0, "Patroller")
    sim.register_player(2, 0, "Intruder")
    var buggy: Entity = sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(5), Fx.from_int(5), 1)
    var intruder: Entity = sim.spawn(Templates.get_template(&"engineer"), Fx.from_int(12), Fx.from_int(6), 2)

    sim.queue_command({"type": Commands.CMD_PATROL, "execution_tick": 1, "sort_id": 1,
        "entity_ids": [buggy.id], "target_x": Fx.from_int(20), "target_y": Fx.from_int(5)})

    var reached_far: bool = false
    var returned_home: bool = false
    for i in 1800:
        sim.step()
        if (i % 10) != 0:
            continue
        var cx: int = buggy.pos_x >> 16
        if cx >= 19:
            reached_far = true
        if reached_far and cx <= 6:
            returned_home = true
    if not reached_far:
        push_error("[adv_orders] patrol never reached the far endpoint"); ok = false
    if not returned_home:
        push_error("[adv_orders] patrol never bounced back to the start"); ok = false
    if intruder.active:
        push_error("[adv_orders] patrol should have engaged the intruder along the route"); ok = false
    if buggy.order_type != Entity.ORDER_PATROL:
        push_error("[adv_orders] patrol order should persist indefinitely"); ok = false
    return ok


# ---- 3. Shift-queued waypoints ------------------------------------------------------

static func _test_queued_waypoints() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x0E0E5)
    sim.register_player(1, 0, "Mover")
    var buggy: Entity = sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(5), Fx.from_int(5), 1)

    sim.queue_command({"type": Commands.CMD_MOVE, "execution_tick": 1, "sort_id": 1,
        "entity_ids": [buggy.id], "target_x": Fx.from_int(15), "target_y": Fx.from_int(5)})
    sim.queue_command({"type": Commands.CMD_MOVE, "execution_tick": 2, "sort_id": 1,
        "entity_ids": [buggy.id], "target_x": Fx.from_int(15), "target_y": Fx.from_int(15), "queued": true})
    sim.queue_command({"type": Commands.CMD_MOVE, "execution_tick": 3, "sort_id": 1,
        "entity_ids": [buggy.id], "target_x": Fx.from_int(5), "target_y": Fx.from_int(15), "queued": true})

    var visited_w1: bool = false
    var visited_w2: bool = false
    for i in 1500:
        sim.step()
        if (i % 5) != 0:
            continue
        var cx: int = buggy.pos_x >> 16
        var cy: int = buggy.pos_y >> 16
        if cx >= 14 and cy <= 6:
            visited_w1 = true
        if cx >= 14 and cy >= 14:
            visited_w2 = true
    if not visited_w1 or not visited_w2:
        push_error("[adv_orders] queued waypoints were not visited in order"); ok = false
    var end_cx: int = buggy.pos_x >> 16
    var end_cy: int = buggy.pos_y >> 16
    if end_cx > 6 or end_cy < 14:
        push_error("[adv_orders] unit did not finish at the final queued waypoint (%d,%d)" % [end_cx, end_cy]); ok = false
    if not buggy.order_queue.is_empty():
        push_error("[adv_orders] order queue should be empty after the chain completes"); ok = false
    return ok


# ---- 4. Pursuit within the leash and return to anchor --------------------------------

static func _pursuit_run() -> Dictionary:
    var sim := SimulationServer.new(0x9C4A5E)
    sim.register_player(1, 0, "Guard")
    sim.register_player(2, 0, "Bait")
    var guard: Entity = sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(10), Fx.from_int(10), 1)
    var bait: Entity = sim.spawn(Templates.get_template(&"engineer"), Fx.from_int(15), Fx.from_int(10), 2)

    var bait_killed: bool = false
    for _i in 1200:
        sim.step()
        if not bait.active:
            bait_killed = true
    var dx: int = (guard.pos_x >> 16) - 10
    var dy: int = (guard.pos_y >> 16) - 10
    if dx < 0: dx = -dx
    if dy < 0: dy = -dy
    return {
        "crc": sim.state_crc32(),
        "bait_killed": bait_killed,
        "back_at_anchor": (dx if dx > dy else dy) <= 2,
    }


static func _test_pursuit_and_return() -> bool:
    var a: Dictionary = _pursuit_run()
    var b: Dictionary = _pursuit_run()
    var ok: bool = true
    if not bool(a["bait_killed"]):
        push_error("[adv_orders] idle aggressive unit should pursue and destroy the nearby enemy"); ok = false
    if not bool(a["back_at_anchor"]):
        push_error("[adv_orders] after the pursuit the unit should return to its guard anchor"); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[adv_orders] pursuit scenario diverged between identical runs"); ok = false
    return ok