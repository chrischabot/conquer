# TestSkirmishAI — the Phase 2 exit test (Part 12 §2.5).
#
# A 1v1 on a flat synthetic map: player 1 is a static defender (no AI, no
# scripted commands), player 2 is the Normal skirmish AI starting from a
# minimal base. Within the test horizon the AI must construct new structures,
# produce combat units, work its harvester economy, and launch an attack that
# reaches the defender's base area. Two identical runs must produce identical
# state CRCs (the AI is part of the deterministic sim).

class_name TestSkirmishAI
extends RefCounted

const TICKS: int = 5400
const DEFENDER_HQ: Vector2i = Vector2i(12, 12)
const ATTACK_RADIUS: int = 16


static func run() -> bool:
    var a: Dictionary = _run_one()
    var b: Dictionary = _run_one()
    var ok: bool = true

    if int(a["new_buildings"]) < 1:
        push_error("[skirmish_ai] AI did not construct any new structure"); ok = false
    if int(a["combat_units"]) < 1:
        push_error("[skirmish_ai] AI did not produce any combat units"); ok = false
    if int(a["ai_fields_remaining"]) >= int(a["ai_fields_initial"]):
        push_error("[skirmish_ai] AI harvesters did not gather any resources"); ok = false
    if not bool(a["attack_reached"]):
        push_error("[skirmish_ai] no AI attack reached the defender's base area"); ok = false
    if int(a["crc"]) != int(b["crc"]):
        push_error("[skirmish_ai] identical runs diverged: 0x%08X vs 0x%08X"
            % [int(a["crc"]), int(b["crc"])])
        ok = false

    if ok:
        print("[skirmish_ai]  PASS  (built %d structures, %d combat units, attack reached defender base)"
            % [int(a["new_buildings"]), int(a["combat_units"])])
    else:
        print("[skirmish_ai]  FAIL")
    return ok


static func _spawn(sim: SimulationServer, type_id: StringName, cx: int, cy: int, owner_id: int) -> Entity:
    return sim.spawn(Templates.get_template(type_id), Fx.from_int(cx), Fx.from_int(cy), owner_id)


static func _run_one() -> Dictionary:
    var m := MapData.new()
    m.setup(64, 64)
    m.biome_id = &"plains"
    m.players = 2

    var sim := SimulationServer.new(0xA1B055)
    sim.register_player(1, 5000, "Defender")
    sim.register_player(2, 5000, "AI")
    sim.setup_pathfinding(m)

    # Defender base (static).
    _spawn(sim, &"building_hq", DEFENDER_HQ.x, DEFENDER_HQ.y, 1)
    _spawn(sim, &"building_power_plant", 7, 12, 1)
    _spawn(sim, &"building_refinery", 17, 12, 1)
    _spawn(sim, &"building_turret_av", 18, 17, 1)
    _spawn(sim, &"building_turret_av", 7, 17, 1)
    _spawn(sim, &"harvester", 19, 14, 1)
    _spawn(sim, &"light_tank", 14, 18, 1)
    _spawn(sim, &"light_tank", 10, 18, 1)
    for i in 4:
        _spawn(sim, &"rifleman", 9 + i * 2, 16, 1)

    # AI base (minimal but functional: yard, power, economy, both factories).
    _spawn(sim, &"building_hq", 46, 46, 2)
    _spawn(sim, &"building_power_plant", 41, 46, 2)
    _spawn(sim, &"building_refinery", 51, 46, 2)
    _spawn(sim, &"building_barracks", 46, 51, 2)
    _spawn(sim, &"building_war_factory", 51, 51, 2)
    _spawn(sim, &"harvester", 49, 43, 2)
    _spawn(sim, &"harvester", 43, 49, 2)

    # Resource fields: two near each base.
    var ai_field_ids: Array = []
    _spawn(sim, &"resource_field", 18, 18, 0)
    _spawn(sim, &"resource_field", 6, 6, 0)
    ai_field_ids.append(_spawn(sim, &"resource_field", 41, 41, 0).id)
    ai_field_ids.append(_spawn(sim, &"resource_field", 56, 56, 0).id)

    var ai_fields_initial: int = 0
    for fid in ai_field_ids:
        ai_fields_initial += int(sim.resource_fields.get(fid, 0))

    sim.register_ai_player(2, AIDifficulty.NORMAL)

    var initial_buildings: int = _count_buildings(sim, 2)
    var attack_reached: bool = false

    for i in TICKS:
        sim.step()
        if (i % 50) == 0 and not attack_reached:
            for e in sim.entities:
                if not e.active or e.owner_player != 2 or e.template == null:
                    continue
                if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
                    continue
                if e.template.primary_weapon == null or e.template.primary_weapon.primary_damage <= 0:
                    continue
                var dx: int = (e.pos_x >> 16) - DEFENDER_HQ.x
                var dy: int = (e.pos_y >> 16) - DEFENDER_HQ.y
                if dx < 0: dx = -dx
                if dy < 0: dy = -dy
                if (dx if dx > dy else dy) <= ATTACK_RADIUS:
                    attack_reached = true
                    break

    var combat_units: int = 0
    for e2 in sim.entities:
        if not e2.active or e2.owner_player != 2 or e2.template == null:
            continue
        if String(e2.template.id).begins_with("building_") or e2.template.id == &"resource_field":
            continue
        if e2.template.id == &"harvester":
            continue
        if e2.template.primary_weapon != null and e2.template.primary_weapon.primary_damage > 0:
            combat_units += 1

    var ai_fields_remaining: int = 0
    for fid2 in ai_field_ids:
        ai_fields_remaining += int(sim.resource_fields.get(fid2, 0))

    return {
        "crc": sim.state_crc32(),
        "new_buildings": _count_buildings(sim, 2) - initial_buildings,
        "combat_units": combat_units,
        "attack_reached": attack_reached,
        "ai_fields_initial": ai_fields_initial,
        "ai_fields_remaining": ai_fields_remaining,
    }


static func _count_buildings(sim: SimulationServer, owner_id: int) -> int:
    var n: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == owner_id and e.template != null \
                and String(e.template.id).begins_with("building_"):
            n += 1
    return n