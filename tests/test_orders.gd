# TestOrders — attack-move, stop, and rally-point behaviour (Part 10).

class_name TestOrders
extends RefCounted


static func run() -> bool:
    var ok: bool = true
    ok = _test_attack_move() and ok
    ok = _test_stop() and ok
    ok = _test_rally() and ok
    if ok:
        print("[orders]       PASS")
    else:
        print("[orders]       FAIL")
    return ok


# ---- Attack-move: engage on the way, then continue to the destination ---------

static func _attack_move_run() -> Dictionary:
    var sim := SimulationServer.new(0xA77ACC)
    sim.register_player(1, 0, "A")
    sim.register_player(2, 0, "B")
    var buggy: UnitTemplate = Templates.get_template(&"scout_buggy")
    var rifle: UnitTemplate = Templates.get_template(&"rifleman")

    var a1: Entity = sim.spawn(buggy, Fx.from_int(5), Fx.from_int(15), 1)
    var a2: Entity = sim.spawn(buggy, Fx.from_int(5), Fx.from_int(17), 1)
    var enemy: Entity = sim.spawn(rifle, Fx.from_int(15), Fx.from_int(16), 2)

    sim.queue_command({
        "type": Commands.CMD_ATTACK_MOVE, "execution_tick": 2, "sort_id": 1,
        "entity_ids": [a1.id, a2.id],
        "target_x": Fx.from_int(30), "target_y": Fx.from_int(16),
        "spread": false,
    })

    for _i in 900:
        sim.step()

    var enemy_alive: bool = false
    var max_dist_cells: int = 0
    var orders_done: bool = true
    for e in sim.entities:
        if e.id == enemy.id:
            enemy_alive = true
        if e.id == a1.id or e.id == a2.id:
            var dx: int = (e.pos_x - Fx.from_int(30)) >> 16
            var dy: int = (e.pos_y - Fx.from_int(16)) >> 16
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            var d: int = dx if dx > dy else dy
            if d > max_dist_cells:
                max_dist_cells = d
            if e.order_type != Entity.ORDER_NONE or e.has_target:
                orders_done = false
    return {
        "crc": sim.state_crc32(),
        "enemy_alive": enemy_alive,
        "max_dist_cells": max_dist_cells,
        "orders_done": orders_done,
    }


static func _test_attack_move() -> bool:
    var a: Dictionary = _attack_move_run()
    var b: Dictionary = _attack_move_run()
    var ok: bool = true
    if bool(a["enemy_alive"]):
        push_error("[orders] attack-move did not destroy the enemy on the way"); ok = false
    if int(a["max_dist_cells"]) > 2:
        push_error("[orders] attack-movers ended %d cells from the destination" % int(a["max_dist_cells"])); ok = false
    if not bool(a["orders_done"]):
        push_error("[orders] attack-move order did not complete"); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[orders] attack-move scenario diverged between identical runs"); ok = false
    return ok


# ---- Stop: halts movement and clears the order ---------------------------------

static func _test_stop() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x57093)
    var buggy: UnitTemplate = Templates.get_template(&"scout_buggy")
    var u: Entity = sim.spawn(buggy, Fx.from_int(5), Fx.from_int(5), 1)

    sim.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 1, "sort_id": 1,
        "entity_ids": [u.id],
        "target_x": Fx.from_int(40), "target_y": Fx.from_int(5),
    })
    for _i in 60:
        sim.step()
    if not u.has_target or u.pos_x == Fx.from_int(5):
        push_error("[orders] unit should be moving before the stop"); ok = false

    sim.queue_command({
        "type": Commands.CMD_STOP, "execution_tick": sim.tick_count + 1, "sort_id": 1,
        "entity_ids": [u.id],
    })
    for _i in 5:
        sim.step()
    var px: int = u.pos_x
    for _i in 60:
        sim.step()
    if u.pos_x != px or u.has_target or u.order_type != Entity.ORDER_NONE:
        push_error("[orders] stop did not halt the unit"); ok = false
    return ok


# ---- Rally point: produced units move to the rally location --------------------

static func _test_rally() -> bool:
    var ok: bool = true
    var sim := SimulationServer.new(0x9A11)
    sim.register_player(1, 5000, "P")
    var b: Entity = sim.spawn(Templates.get_template(&"building_barracks"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_power_plant"), Fx.from_int(6), Fx.from_int(10), 1)

    sim.queue_command({
        "type": Commands.CMD_SET_RALLY, "execution_tick": 1, "sort_id": 1,
        "building_id": b.id,
        "target_x": Fx.from_int(16), "target_y": Fx.from_int(10),
    })
    sim.queue_command({
        "type": Commands.CMD_QUEUE_UNIT, "execution_tick": 2, "sort_id": 2,
        "building_id": b.id, "unit_type": &"rifleman",
    })

    for _i in 600:
        sim.step()

    var found: bool = false
    for e in sim.entities:
        if e.template != null and e.template.id == &"rifleman" and e.owner_player == 1:
            found = true
            var dx: int = (e.pos_x - Fx.from_int(16)) >> 16
            var dy: int = (e.pos_y - Fx.from_int(10)) >> 16
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            if (dx if dx > dy else dy) > 1:
                push_error("[orders] produced unit did not reach the rally point"); ok = false
            if e.has_target:
                push_error("[orders] produced unit should have completed its rally move"); ok = false
    if not found:
        push_error("[orders] no rifleman was produced for the rally test"); ok = false
    return ok