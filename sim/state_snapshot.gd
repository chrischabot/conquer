# StateSnapshot — full serialization of a SimulationServer's gameplay state
# (Part 16 / Phase 6).
#
# capture() turns the entire deterministic state into a JSON-safe Dictionary:
# entities with their per-module state, players, AI brains, projectiles,
# resource fields, alliances, queued future commands, the pathfinder's request
# queue, the fog-of-war layers and any attached mission state.
# restore_into() rebuilds that state on another (already map-initialised)
# SimulationServer so that:
#   * the restored sim's state_crc32() equals the captured one, and
#   * stepping both sims forward produces identical CRCs tick after tick.
#
# Uses:
#   * Mid-game join / reconnect: the lockstep host sends a snapshot instead of
#     the whole command history, so long matches are joinable without
#     re-simulating thousands of ticks (the SAGE Xfer/Snapshot transfer and
#     RA SAVELOAD analog).
#   * Groundwork for rollback netcode (capture cheaply, restore on demand).
#
# Wire safety: every value is a JSON-safe type (int / bool / String / Array /
# Dictionary with String keys). The 64-bit RNG state is split into two 32-bit
# halves so a JSON round trip (doubles only guarantee 53 bits of integer
# precision) cannot corrupt it; fog-of-war layers travel as base64 strings.
# restore_into() re-coerces every number with int(), so a snapshot survives
# the ENet JSON round trip exactly like replay commands do.

class_name StateSnapshot
extends RefCounted

const FORMAT_VERSION: int = 1


# ============================================================================
# Capture
# ============================================================================

static func capture(sim) -> Dictionary:
    var data: Dictionary = {
        "version": FORMAT_VERSION,
        "tick": sim.tick_count,
        "rng_lo": sim.rng.state & 0xFFFFFFFF,
        "rng_hi": (sim.rng.state >> 32) & 0xFFFFFFFF,
        "next_entity_id": sim.next_entity_id,
        "map_crc": sim.map_crc_value,
        "winner_player": sim.winner_player,
        "victory_rule_enabled": sim.victory_rule_enabled,
    }

    # ---- Players -----------------------------------------------------------
    var players_out: Array = []
    for i in sim.players.size():
        var p = sim.players[i]
        if p == null:
            continue
        var upgrades: Array = []
        for k in p.researched_upgrades.keys():
            upgrades.append(String(k))
        upgrades.sort()
        var charges: Dictionary = {}
        for pk in p.power_charges.keys():
            charges[String(pk)] = int(p.power_charges[pk])
        players_out.append({
            "id": p.id,
            "name": p.name,
            "credits": p.credits,
            "tech_level": p.tech_level,
            "power_generated": p.power_generated,
            "power_drain": p.power_drain,
            "credit_capacity": p.credit_capacity,
            "speed_bonus_fx": p.speed_bonus_fx,
            "damage_bonus_fx": p.damage_bonus_fx,
            "armor_bonus_fx": p.armor_bonus_fx,
            "income_bonus_fx": p.income_bonus_fx,
            "kills": p.kills,
            "losses": p.losses,
            "units_built": p.units_built,
            "structures_built": p.structures_built,
            "credits_harvested": p.credits_harvested,
            "faction_id": String(p.faction_id),
            "researched_upgrades": upgrades,
            "power_charges": charges,
        })
    data["players"] = players_out

    # ---- Alliances (each mutual pair stored once) ----------------------------
    var pairs: Array = []
    for a_key in sim.alliances.keys():
        for b in sim.alliances[a_key]:
            var a: int = int(a_key)
            var b2: int = int(b)
            if a < b2:
                pairs.append([a, b2])
    data["alliances"] = pairs

    # ---- Skirmish AI brains ---------------------------------------------------
    var brains: Array = []
    for brain in sim.ai_players:
        brains.append(brain.export_state())
    data["ai_players"] = brains

    # ---- Entities (between ticks every entity in the list is active) ----------
    var ents: Array = []
    for e in sim.entities:
        ents.append(_capture_entity(e))
    data["entities"] = ents

    # ---- Resource fields ------------------------------------------------------
    var fields: Array = []
    var rf_keys: Array = sim.resource_fields.keys()
    rf_keys.sort()
    for k2 in rf_keys:
        fields.append([int(k2), int(sim.resource_fields[k2])])
    data["resource_fields"] = fields

    # ---- Projectiles in flight --------------------------------------------------
    var projs: Array = []
    for p3 in sim.projectiles:
        projs.append(p3.duplicate(true))
    data["projectiles"] = projs

    # ---- Commands already queued for future ticks --------------------------------
    var queued: Array = []
    var q_ticks: Array = sim.command_queue.keys()
    q_ticks.sort()
    for t in q_ticks:
        var cmds_out: Array = []
        for c in sim.command_queue[t]:
            cmds_out.append(c.duplicate(true))
        queued.append({"tick": int(t), "cmds": cmds_out})
    data["command_queue"] = queued

    # ---- Pending spawns (normally empty between ticks) ----------------------------
    var pend: Array = []
    for s in sim.pending_spawns:
        var entry: Dictionary = {
            "template": String(s["template"].id),
            "pos_x": int(s["pos_x"]),
            "pos_y": int(s["pos_y"]),
            "owner": int(s["owner"]),
        }
        if s.has("rally_x"):
            entry["rally_x"] = int(s["rally_x"])
            entry["rally_y"] = int(s["rally_y"])
        pend.append(entry)
    data["pending_spawns"] = pend

    # ---- Pathfinder request queue / undelivered results ----------------------------
    if sim.pathfinder != null:
        data["pathfinder"] = sim.pathfinder.export_state()
    if sim.naval_pathfinder != null:
        data["naval_pathfinder"] = sim.naval_pathfinder.export_state()

    # ---- Fog-of-war layers for every registered player -------------------------------
    if sim.vision != null:
        var pids: Array = []
        for i2 in sim.players.size():
            if sim.players[i2] != null and i2 > 0:
                pids.append(i2)
        data["vision"] = sim.vision.export_state(pids)

    # ---- Mission script dynamic state ---------------------------------------------------
    if sim.mission != null:
        data["mission"] = _capture_mission(sim.mission)

    data["crc"] = sim.state_crc32()
    return data


static func _capture_entity(e) -> Dictionary:
    var ed: Dictionary = {
        "id": e.id,
        "template": String(e.template.id) if e.template != null else "",
        "owner": e.owner_player,
        "pos_x": e.pos_x,
        "pos_y": e.pos_y,
        "target_x": e.target_x,
        "target_y": e.target_y,
        "has_target": e.has_target,
        "facing16": e.facing16,
        "health": e.health,
        "order_type": e.order_type,
        "order_x": e.order_x,
        "order_y": e.order_y,
        "stance": e.stance,
        "patrol_return_x": e.patrol_return_x,
        "patrol_return_y": e.patrol_return_y,
        "anchor_x": e.anchor_x,
        "anchor_y": e.anchor_y,
        "has_anchor": e.has_anchor,
        "repairing": e.repairing,
        "gate_open": e.gate_open,
        "experience": e.experience,
        "rank": e.rank,
        "shield_until_tick": e.shield_until_tick,
    }
    var oq: Array = []
    for q in e.order_queue:
        oq.append({"type": int(q["type"]), "x": int(q["x"]), "y": int(q["y"])})
    ed["order_queue"] = oq

    var mods: Dictionary = {}
    for m in e.all_modules:
        if m is CombatUpdate:
            mods["combat"] = {
                "reload_timer": m.reload_timer,
                "target_id": m.target_id,
                "ammo": m.ammo,
                "rearming": m.rearming,
                "rearm_timer": m.rearm_timer,
            }
        elif m is LocomotorUpdate:
            var path_out: Array = []
            for wp in m.path:
                path_out.append([int(wp[0]), int(wp[1])])
            var loco: Dictionary = {
                "path": path_out,
                "path_target_x": m.path_target_x,
                "path_target_y": m.path_target_y,
                "waiting_for_path": m.waiting_for_path,
            }
            if m.flow_field != null:
                loco["flow_goal"] = [m.flow_field.goal_cx, m.flow_field.goal_cy]
            mods["loco"] = loco
        elif m is ProductionUpdate:
            var pq: Array = []
            for entry in m.queue:
                pq.append({
                    "unit_type": String(entry["unit_type"]),
                    "remaining_quarters": int(entry["remaining_quarters"]),
                })
            mods["production"] = {
                "queue": pq,
                "has_rally": m.has_rally,
                "rally_x": m.rally_x,
                "rally_y": m.rally_y,
            }
        elif m is ConstructionUpdate:
            mods["construction"] = {
                "current_type": String(m.current_type),
                "remaining_quarters": m.remaining_quarters,
                "total_quarters": m.total_quarters,
                "ready_type": String(m.ready_type),
            }
        elif m is HarvesterUpdate:
            mods["harvester"] = {
                "state": m.state,
                "target_field_id": m.target_field_id,
                "target_refinery_id": m.target_refinery_id,
                "bail_timer": m.bail_timer,
                "unload_timer": m.unload_timer,
                "carrying": m.carrying,
            }
        elif m is ResearchUpdate:
            var rq: Array = []
            for entry2 in m.queue:
                rq.append({
                    "upgrade_id": String(entry2["upgrade_id"]),
                    "remaining_ticks": int(entry2["remaining_ticks"]),
                })
            mods["research"] = {"queue": rq}
        elif m is TransportUpdate:
            var manifest_out: Array = []
            for entry3 in m.manifest:
                manifest_out.append({
                    "template_id": String(entry3.get("template_id", "")),
                    "health": int(entry3.get("health", 0)),
                    "experience": int(entry3.get("experience", 0)),
                    "rank": int(entry3.get("rank", 0)),
                })
            mods["transport"] = {
                "manifest": manifest_out,
                "boarding_ids": m.boarding_ids.duplicate(),
            }
        elif m is GarrisonUpdate:
            var occupants_out: Array = []
            for entry4 in m.occupants:
                occupants_out.append({
                    "template_id": String(entry4.get("template_id", "")),
                    "health": int(entry4.get("health", 0)),
                    "experience": int(entry4.get("experience", 0)),
                    "rank": int(entry4.get("rank", 0)),
                })
            mods["garrison"] = {
                "occupants": occupants_out,
                "boarding_ids": m.boarding_ids.duplicate(),
                "reload_timer": m.reload_timer,
            }
    ed["modules"] = mods
    return ed


static func _capture_mission(mission) -> Dictionary:
    var actives: Array = []
    for r in mission.rules:
        actives.append(bool(r.get("active", true)))
    var counters: Dictionary = {}
    for k in mission.counters.keys():
        counters[String(k)] = int(mission.counters[k])
    var flags: Dictionary = {}
    for k2 in mission.flags.keys():
        flags[String(k2)] = bool(mission.flags[k2])
    var tags: Dictionary = {}
    for tag in mission.tags.keys():
        var ids: Array = []
        for id in mission.tags[tag]:
            ids.append(int(id))
        tags[String(tag)] = ids
    var objectives: Array = []
    for o in mission.objectives:
        objectives.append({
            "id": String(o["id"]),
            "text": String(o["text"]),
            "state": int(o["state"]),
        })
    return {
        "rule_active": actives,
        "counters": counters,
        "flags": flags,
        "tags": tags,
        "objectives": objectives,
        "mission_over": mission.mission_over,
    }


# ============================================================================
# Restore
# ============================================================================

# Rebuild the captured state on `sim`. The sim must already be map-initialised
# the same way a fresh match is (setup_pathfinding / setup_visibility with the
# identical generated map, and — for scripted missions — the same rule set
# attached). Returns false if the restored CRC does not match the captured one.
static func restore_into(sim, data: Dictionary) -> bool:
    if data.is_empty():
        return false

    # 1. Clear current world state (free building footprints first so the
    #    path grid returns to its terrain-only baseline).
    for e in sim.entities:
        sim._unstamp_building_footprint(e)
    sim.entities.clear()
    sim.projectiles.clear()
    sim.pending_spawns.clear()
    sim.command_queue.clear()
    sim.resource_fields.clear()
    sim.alliances.clear()

    # 2. Core counters.
    sim.tick_count = int(data.get("tick", 0))
    sim.rng.state = (int(data.get("rng_hi", 0)) << 32) | (int(data.get("rng_lo", 0)) & 0xFFFFFFFF)
    sim.map_crc_value = int(data.get("map_crc", sim.map_crc_value))
    sim.winner_player = int(data.get("winner_player", 0))
    sim.victory_rule_enabled = bool(data.get("victory_rule_enabled", true))

    # 3. Players.
    var snapshot_player_ids: Dictionary = {}
    for pd0 in data.get("players", []):
        if pd0 is Dictionary:
            snapshot_player_ids[int(pd0.get("id", -1))] = true
    for slot in sim.players.size():
        if sim.players[slot] != null and not snapshot_player_ids.has(slot):
            sim.players[slot] = null
    for pd in data.get("players", []):
        if not (pd is Dictionary):
            continue
        var pid: int = int(pd.get("id", 0))
        var player = sim.get_player(pid)
        if player == null:
            player = sim.register_player(pid, 0, String(pd.get("name", "")))
        if player == null:
            continue
        player.name = String(pd.get("name", player.name))
        player.credits = int(pd.get("credits", 0))
        player.tech_level = int(pd.get("tech_level", 1))
        player.power_generated = int(pd.get("power_generated", 0))
        player.power_drain = int(pd.get("power_drain", 0))
        player.credit_capacity = int(pd.get("credit_capacity", 0))
        player.speed_bonus_fx = int(pd.get("speed_bonus_fx", Player.FX_ONE))
        player.damage_bonus_fx = int(pd.get("damage_bonus_fx", Player.FX_ONE))
        player.armor_bonus_fx = int(pd.get("armor_bonus_fx", Player.FX_ONE))
        player.income_bonus_fx = int(pd.get("income_bonus_fx", Player.FX_ONE))
        player.kills = int(pd.get("kills", 0))
        player.losses = int(pd.get("losses", 0))
        player.units_built = int(pd.get("units_built", 0))
        player.structures_built = int(pd.get("structures_built", 0))
        player.credits_harvested = int(pd.get("credits_harvested", 0))
        player.faction_id = StringName(String(pd.get("faction_id", "")))
        player.researched_upgrades = {}
        for u in pd.get("researched_upgrades", []):
            player.researched_upgrades[StringName(String(u))] = true
        player.power_charges = {}
        var charges = pd.get("power_charges", {})
        if charges is Dictionary:
            for ck in charges.keys():
                player.power_charges[StringName(String(ck))] = int(charges[ck])

    # 4. Skirmish AI brains (re-registered, then their dynamic state restored).
    sim.ai_players.clear()
    for bd in data.get("ai_players", []):
        if not (bd is Dictionary):
            continue
        var brain = sim.register_ai_player(
            int(bd.get("player_id", 2)),
            int(bd.get("difficulty", 1)),
            StringName(String(bd.get("personality_id", "balanced"))))
        brain.import_state(bd)
    # register_ai_player resets the income multiplier; the player snapshot wins.
    for pd2 in data.get("players", []):
        if not (pd2 is Dictionary):
            continue
        var p2 = sim.get_player(int(pd2.get("id", 0)))
        if p2 != null:
            p2.income_bonus_fx = int(pd2.get("income_bonus_fx", p2.income_bonus_fx))

    # 5. Alliances (also forwarded to the vision system).
    for pair in data.get("alliances", []):
        if pair is Array and pair.size() >= 2:
            sim.set_alliance(int(pair[0]), int(pair[1]))

    # 6. Entities (ids preserved; modules rebuilt from templates, then their
    #    dynamic state overwritten).
    var flow_cache: Dictionary = {}
    for ed in data.get("entities", []):
        if ed is Dictionary:
            _restore_entity(sim, ed, flow_cache)
    sim.next_entity_id = int(data.get("next_entity_id", sim.next_entity_id))

    # 7. Resource fields (override the template defaults set during spawn).
    for f in data.get("resource_fields", []):
        if f is Array and f.size() >= 2:
            sim.resource_fields[int(f[0])] = int(f[1])

    # 8. Projectiles in flight.
    for pr in data.get("projectiles", []):
        if pr is Dictionary:
            sim.projectiles.append(_sanitize_numbers(pr))

    # 9. Commands already queued for future ticks.
    for entry in data.get("command_queue", []):
        if not (entry is Dictionary):
            continue
        var t: int = int(entry.get("tick", 0))
        var list: Array = []
        for c in entry.get("cmds", []):
            if c is Dictionary:
                var sc: Dictionary = Replay.sanitize_command(c)
                sc["execution_tick"] = t
                list.append(sc)
        sim.command_queue[t] = list

    # 10. Pending spawns.
    for sp in data.get("pending_spawns", []):
        if not (sp is Dictionary):
            continue
        var tmpl: UnitTemplate = Templates.get_template(StringName(String(sp.get("template", ""))))
        if tmpl == null:
            continue
        var entry2: Dictionary = {
            "template": tmpl,
            "pos_x": int(sp.get("pos_x", 0)),
            "pos_y": int(sp.get("pos_y", 0)),
            "owner": int(sp.get("owner", 0)),
        }
        if sp.has("rally_x"):
            entry2["rally_x"] = int(sp.get("rally_x", 0))
            entry2["rally_y"] = int(sp.get("rally_y", 0))
        sim.pending_spawns.append(entry2)

    # 11. Pathfinder queue and fog-of-war layers.
    if sim.pathfinder != null and data.has("pathfinder"):
        sim.pathfinder.import_state(data["pathfinder"])
    if sim.naval_pathfinder != null and data.has("naval_pathfinder"):
        sim.naval_pathfinder.import_state(data["naval_pathfinder"])
    if sim.vision != null and data.has("vision"):
        sim.vision.import_state(data["vision"])

    # 12. Mission dynamic state (the rule set itself is rebuilt by the caller).
    if sim.mission != null and data.has("mission"):
        _restore_mission(sim.mission, data["mission"])

    # 13. Fresh snapshot for the presentation layer.
    sim.latest_snapshot = sim._make_snapshot()

    var expected: int = int(data.get("crc", 0))
    if expected != 0 and sim.state_crc32() != expected:
        push_warning("StateSnapshot.restore_into: restored CRC 0x%08X != captured 0x%08X"
            % [sim.state_crc32(), expected])
        return false
    return true


static func _restore_entity(sim, ed: Dictionary, flow_cache: Dictionary) -> void:
    var tmpl: UnitTemplate = Templates.get_template(StringName(String(ed.get("template", ""))))
    if tmpl == null:
        return
    sim.next_entity_id = int(ed.get("id", sim.next_entity_id))
    var e = sim.spawn(tmpl, int(ed.get("pos_x", 0)), int(ed.get("pos_y", 0)), int(ed.get("owner", 0)))
    e.target_x = int(ed.get("target_x", 0))
    e.target_y = int(ed.get("target_y", 0))
    e.has_target = bool(ed.get("has_target", false))
    e.facing16 = int(ed.get("facing16", 0))
    e.health = int(ed.get("health", e.health))
    e.order_type = int(ed.get("order_type", 0))
    e.order_x = int(ed.get("order_x", 0))
    e.order_y = int(ed.get("order_y", 0))
    e.stance = int(ed.get("stance", 0))
    e.patrol_return_x = int(ed.get("patrol_return_x", 0))
    e.patrol_return_y = int(ed.get("patrol_return_y", 0))
    e.anchor_x = int(ed.get("anchor_x", 0))
    e.anchor_y = int(ed.get("anchor_y", 0))
    e.has_anchor = bool(ed.get("has_anchor", false))
    e.repairing = bool(ed.get("repairing", false))
    e.gate_open = bool(ed.get("gate_open", false))
    if e.gate_open:
        sim._unstamp_building_footprint(e)
    e.experience = int(ed.get("experience", 0))
    e.rank = int(ed.get("rank", 0))
    e.shield_until_tick = int(ed.get("shield_until_tick", 0))
    e.order_queue.clear()
    for q in ed.get("order_queue", []):
        if q is Dictionary:
            e.order_queue.append({
                "type": int(q.get("type", 0)),
                "x": int(q.get("x", 0)),
                "y": int(q.get("y", 0)),
            })

    var mods = ed.get("modules", {})
    if not (mods is Dictionary):
        return
    for m in e.all_modules:
        if m is CombatUpdate and mods.has("combat"):
            var cd: Dictionary = mods["combat"]
            m.reload_timer = int(cd.get("reload_timer", 0))
            m.target_id = int(cd.get("target_id", -1))
            m.ammo = int(cd.get("ammo", m.ammo))
            m.rearming = bool(cd.get("rearming", false))
            m.rearm_timer = int(cd.get("rearm_timer", 0))
        elif m is LocomotorUpdate and mods.has("loco"):
            var ld: Dictionary = mods["loco"]
            m.path = []
            for wp in ld.get("path", []):
                if wp is Array and wp.size() >= 2:
                    m.path.append([int(wp[0]), int(wp[1])])
            m.path_target_x = int(ld.get("path_target_x", LocomotorUpdate.NO_TARGET))
            m.path_target_y = int(ld.get("path_target_y", LocomotorUpdate.NO_TARGET))
            m.waiting_for_path = bool(ld.get("waiting_for_path", false))
            m.flow_field = null
            if ld.has("flow_goal") and sim.path_grid != null \
                    and (e.template == null or not e.template.is_naval):
                var goal = ld["flow_goal"]
                if goal is Array and goal.size() >= 2:
                    var key: String = "%d_%d" % [int(goal[0]), int(goal[1])]
                    if not flow_cache.has(key):
                        var ff := FlowField.new()
                        ff.build(sim.path_grid, int(goal[0]), int(goal[1]))
                        flow_cache[key] = ff if ff.valid else null
                    m.flow_field = flow_cache[key]
        elif m is ProductionUpdate and mods.has("production"):
            var prod: Dictionary = mods["production"]
            m.queue = []
            for entry in prod.get("queue", []):
                if entry is Dictionary:
                    m.queue.append({
                        "unit_type": StringName(String(entry.get("unit_type", ""))),
                        "remaining_quarters": int(entry.get("remaining_quarters", 0)),
                    })
            m.has_rally = bool(prod.get("has_rally", false))
            m.rally_x = int(prod.get("rally_x", 0))
            m.rally_y = int(prod.get("rally_y", 0))
        elif m is ConstructionUpdate and mods.has("construction"):
            var con: Dictionary = mods["construction"]
            m.current_type = StringName(String(con.get("current_type", "")))
            m.remaining_quarters = int(con.get("remaining_quarters", 0))
            m.total_quarters = int(con.get("total_quarters", 1))
            m.ready_type = StringName(String(con.get("ready_type", "")))
        elif m is HarvesterUpdate and mods.has("harvester"):
            var h: Dictionary = mods["harvester"]
            m.state = int(h.get("state", HarvesterUpdate.STATE_IDLE))
            m.target_field_id = int(h.get("target_field_id", -1))
            m.target_refinery_id = int(h.get("target_refinery_id", -1))
            m.bail_timer = int(h.get("bail_timer", 0))
            m.unload_timer = int(h.get("unload_timer", 0))
            m.carrying = int(h.get("carrying", 0))
        elif m is ResearchUpdate and mods.has("research"):
            var res: Dictionary = mods["research"]
            m.queue = []
            for entry2 in res.get("queue", []):
                if entry2 is Dictionary:
                    m.queue.append({
                        "upgrade_id": StringName(String(entry2.get("upgrade_id", ""))),
                        "remaining_ticks": int(entry2.get("remaining_ticks", 0)),
                    })
        elif m is TransportUpdate and mods.has("transport"):
            var td: Dictionary = mods["transport"]
            m.manifest = []
            for entry3 in td.get("manifest", []):
                if entry3 is Dictionary:
                    m.manifest.append({
                        "template_id": StringName(String(entry3.get("template_id", ""))),
                        "health": int(entry3.get("health", 0)),
                        "experience": int(entry3.get("experience", 0)),
                        "rank": int(entry3.get("rank", 0)),
                    })
            m.boarding_ids = []
            for bid in td.get("boarding_ids", []):
                m.boarding_ids.append(int(bid))
        elif m is GarrisonUpdate and mods.has("garrison"):
            var gd: Dictionary = mods["garrison"]
            m.occupants = []
            for entry4 in gd.get("occupants", []):
                if entry4 is Dictionary:
                    m.occupants.append({
                        "template_id": StringName(String(entry4.get("template_id", ""))),
                        "health": int(entry4.get("health", 0)),
                        "experience": int(entry4.get("experience", 0)),
                        "rank": int(entry4.get("rank", 0)),
                    })
            m.boarding_ids = []
            for gbid in gd.get("boarding_ids", []):
                m.boarding_ids.append(int(gbid))
            m.reload_timer = int(gd.get("reload_timer", 0))


static func _restore_mission(mission, md: Dictionary) -> void:
    var actives = md.get("rule_active", [])
    if actives is Array:
        for i in mini(actives.size(), mission.rules.size()):
            mission.rules[i]["active"] = bool(actives[i])
    mission.counters.clear()
    var counters = md.get("counters", {})
    if counters is Dictionary:
        for k in counters.keys():
            mission.counters[String(k)] = int(counters[k])
    mission.flags.clear()
    var flags = md.get("flags", {})
    if flags is Dictionary:
        for k2 in flags.keys():
            mission.flags[String(k2)] = bool(flags[k2])
    mission.tags.clear()
    var tags = md.get("tags", {})
    if tags is Dictionary:
        for tag in tags.keys():
            var ids: Array = []
            for id in tags[tag]:
                ids.append(int(id))
            mission.tags[String(tag)] = ids
    mission.objectives.clear()
    for o in md.get("objectives", []):
        if o is Dictionary:
            mission.objectives.append({
                "id": String(o.get("id", "")),
                "text": String(o.get("text", "")),
                "state": int(o.get("state", 0)),
            })
    mission.mission_over = bool(md.get("mission_over", false))


# Coerce any float-typed numbers (a JSON round-trip artifact) back to int,
# leaving bools and other values untouched.
static func _sanitize_numbers(d: Dictionary) -> Dictionary:
    var out: Dictionary = {}
    for k in d.keys():
        var v = d[k]
        if v is float:
            out[k] = int(v)
        else:
            out[k] = v
    return out