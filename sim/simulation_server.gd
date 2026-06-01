# SimulationServer — the deterministic GameLogic core.
#
# Contract:
#   * One `step()` advances the sim by exactly one logic tick (1/30 second).
#   * Commands are queued with `queue_command(cmd)` where `cmd.execution_tick`
#     decides when they fire. The queue executes in deterministic order
#     (sorted by (type, sort_id)) before module updates each tick.
#   * `state_crc32()` produces a 32-bit fingerprint of canonical state for
#     desync detection.
#
# Per-tick order:
#   1. Execute commands scheduled for this tick.
#   1b. Resolve queued path requests (budgeted, deterministic order).
#   1c. Skirmish AI decision passes (registered AIPlayer brains, Part 12).
#   2. Tick all update modules of all active entities.
#   2b. Resolve projectile impacts due this tick.
#   3. Process pending spawns (ProductionUpdate writes to this queue so it
#      doesn't mutate `entities` mid-iteration).
#   4. Cull dead (freeing destroyed structures' footprints) and run repairs.
#   5. Recompute per-player power totals; recompute fog visibility; check victory.
#   6. Publish snapshot.
#   7. tick_count++.

class_name SimulationServer
extends RefCounted

const TICK_HZ: int = 30

# ---- Core state ------------------------------------------------------------

var tick_count: int = 0
var rng: DetRng
var entities: Array[Entity] = []
var next_entity_id: int = 1
var command_queue: Dictionary = {}
var latest_snapshot: Snapshot = null

# ---- Economy / production state -------------------------------------------

var players: Array[Player] = []                # indexed by player id (0..)
var resource_fields: Dictionary = {}           # entity_id -> credits remaining
var pending_spawns: Array = []                 # { template, pos_x, pos_y, owner }

# Projectiles in flight: launched by CombatUpdate for weapons with travel time
# and/or splash, resolved by _resolve_projectiles().
var projectiles: Array = []

# CRC of the generated MapData this match was set up from (0 = no generated map).
# Folded into state_crc32 so peers also verify they generated identical maps.
var map_crc_value: int = 0

# Optional terrain pathfinding (built from a generated MapData at setup;
# absent in the legacy test scenarios, where movement stays straight-line).
var path_grid = null     # PathGrid
var pathfinder = null    # Pathfinder
# Naval movement domain: water-only grid + pathfinder for vessels.
var naval_path_grid = null   # PathGrid (naval mode)
var naval_pathfinder = null  # Pathfinder
# MapData this match was generated from (terrain checks for build placement).
var map_data = null

# Build placement: a new structure must land within this many cells of an
# existing own structure (classic C&C base-creep rule).
const BUILD_ADJACENCY_CELLS: int = 7

# Optional fog-of-war vision system; absent in legacy test scenarios.
var vision = null        # VisionSystem

# Alliance table: player_id -> Array of allied player ids.
# Allies share vision and stealth detection.
var alliances: Dictionary = {}

# Victory state (Part 7 §2.8 / classic C&C rule: lose when all your structures
# are gone). 0 = match in progress, >0 = winning player id, -1 = draw.
var winner_player: int = 0
const VICTORY_CHECK_INTERVAL: int = 30
# Scripted missions may turn the default structures-standing rule off and drive
# victory/defeat entirely from their own script.
var victory_rule_enabled: bool = true

# Optional mission script engine (Part 14); absent in skirmish and legacy tests.
var mission = null       # ScriptEngine

# Skirmish AI brains (Part 12). Each runs inside the deterministic sim at its
# own decision cadence; legacy scenarios register none.
var ai_players: Array = []

# Replay recording: the seed this sim was built with and every externally
# queued command. The AI is not recorded — it re-simulates.
var replay_sim_seed: int = 0
var replay_commands: Array = []

var frame_events: Array = []
const EVENT_FIRE: StringName = &"fire"        # { x, y, tx, ty, weapon, attacker_id, air }
const EVENT_IMPACT: StringName = &"impact"    # { x, y, splash, damage_type }
const EVENT_DEATH: StringName = &"death"      # { x, y, template, owner }
const EVENT_PLACED: StringName = &"placed"    # { x, y, template, owner }
const EVENT_UNIT_READY: StringName = &"unit_ready"          # { x, y, template, owner }
const EVENT_BUILDING_READY: StringName = &"building_ready"  # { x, y, template, owner }
const EVENT_SUPERWEAPON: StringName = &"superweapon"        # { x, y, player } — launch detected (all players)

# Entities removed without a destruction this tick (boarding a transport):
# their death events are flagged silent so the presentation skips explosions.
var silent_removals: Dictionary = {}


func _init(seed_value: int = 0xC0FFEE12345678) -> void:
    replay_sim_seed = seed_value
    rng = DetRng.new(seed_value)
    latest_snapshot = Snapshot.new(0, [])


# ---- Public API ------------------------------------------------------------

func register_player(id: int, starting_credits: int = 0, display_name: String = "") -> Player:
    if id < 0:
        push_warning("SimulationServer.register_player: refusing negative id %d" % id)
        return null
    while players.size() <= id:
        players.append(null)
    var p := Player.new(id, starting_credits, display_name)
    players[id] = p
    return p


func get_player(id: int) -> Player:
    if id >= 0 and id < players.size():
        return players[id]
    return null


# Attach a skirmish AI brain to an already-registered player id (Part 12).
func register_ai_player(id: int, difficulty: int = 1, personality_id: StringName = &"balanced") -> AIPlayer:
    var brain := AIPlayer.new(id, difficulty, personality_id)
    ai_players.append(brain)
    var p: Player = get_player(id)
    if p != null:
        p.income_bonus_fx = int(AIDifficulty.params(difficulty).get("income_multiplier_fx", Fx.ONE))
    return brain


# Apply a faction's doctrine and roster to an already-registered player
# (Part 15). Call once at match setup, before the first tick.
func set_player_faction(player_id: int, faction_id: StringName) -> void:
    Factions.apply_to_player(get_player(player_id), faction_id)


func find_entity_owning_module(target_module) -> Entity:
    for e in entities:
        for m in e.all_modules:
            if m == target_module:
                return e
    return null


func spawn(template: UnitTemplate, pos_x_fx: int, pos_y_fx: int, owner_player: int = 0) -> Entity:
    var e: Entity = Entity.new(next_entity_id, template)
    next_entity_id += 1
    e.pos_x = pos_x_fx
    e.pos_y = pos_y_fx
    e.owner_player = owner_player
    ModuleFactory.build(e)
    entities.append(e)
    # Special: resource field entities register their credits pool here so
    # harvesters can find and drain them.
    if template != null and template.id == &"resource_field":
        resource_fields[e.id] = int(template.initial_resources)
    # Buildings block movement and later placements.
    _stamp_building_footprint(e)
    return e


# Defer a spawn until after the current entity iteration finishes (so the
# new entity isn't visited during this tick's module loop, which would
# violate determinism's "iterate by spawn order" rule). Optional rally
# coordinates give the new unit an immediate move order (factory rally points).
func enqueue_spawn(template: UnitTemplate, pos_x_fx: int, pos_y_fx: int, owner_player: int,
        rally_x_fx: int = 0, rally_y_fx: int = 0) -> void:
    var entry: Dictionary = {
        "template": template,
        "pos_x": pos_x_fx,
        "pos_y": pos_y_fx,
        "owner": owner_player,
    }
    if rally_x_fx != 0 or rally_y_fx != 0:
        entry["rally_x"] = rally_x_fx
        entry["rally_y"] = rally_y_fx
    pending_spawns.append(entry)


# Launch a projectile (delayed impact). Fields: impact_tick, x, y, target_id,
# damage, damage_type, splash_radius_cells, spread_factor, targets_air,
# targets_ground, attacker_player.
func spawn_projectile(p: Dictionary) -> void:
    projectiles.append(p)


# Setup-time override of a resource field's credit pool (generated maps carry
# per-field richness). Call before the first tick.
func set_resource_field_credits(entity_id: int, credits: int) -> void:
    if resource_fields.has(entity_id):
        resource_fields[entity_id] = credits


# Build terrain pathfinding from a generated map. Call once at match setup,
# before the first tick.
func setup_pathfinding(map) -> void:
    map_data = map
    path_grid = PathGrid.new()
    path_grid.build_from_map(map)
    pathfinder = Pathfinder.new(path_grid)
    naval_path_grid = PathGrid.new()
    naval_path_grid.build_from_map(map, true)
    naval_pathfinder = Pathfinder.new(naval_path_grid)
    # Buildings spawned before pathfinding setup also block movement.
    for e in entities:
        _stamp_building_footprint(e)


# Build the fog-of-war vision system from a generated map. Call once at match
# setup, before the first tick.
func setup_visibility(map) -> void:
    vision = VisionSystem.new()
    vision.setup(map)
    for a_key in alliances.keys():
        for b in alliances[a_key]:
            vision.set_allies(int(a_key), int(b))


# Attach a mission script engine (Part 14). Call at match setup; the engine is
# evaluated every ScriptEngine.EVAL_INTERVAL ticks inside the deterministic tick.
func attach_mission(engine) -> void:
    mission = engine


# Register a mutual alliance (shared vision + detection) between two players.
func set_alliance(a: int, b: int) -> void:
    if a == b:
        return
    if a <= 0 or b <= 0 or a >= VisionSystem.MAX_PLAYERS or b >= VisionSystem.MAX_PLAYERS:
        return
    if not alliances.has(a):
        alliances[a] = []
    if not alliances.has(b):
        alliances[b] = []
    if not (alliances[a] as Array).has(b):
        (alliances[a] as Array).append(b)
    if not (alliances[b] as Array).has(a):
        (alliances[b] as Array).append(a)
    if vision != null:
        vision.set_allies(a, b)


func is_ally(a: int, b: int) -> bool:
    if a == b:
        return true
    return (alliances.get(a, []) as Array).has(b)


# Stealth detection: a stealthy target can only be engaged or seen if the
# viewing player (or an ally) has a detector unit within that detector's sight
# range of the target. Non-stealthy targets are always detected.
func is_detected(target: Entity, by_player: int) -> bool:
    if target == null or target.template == null or not target.template.is_stealthy:
        return true
    for e in entities:
        if not e.active or e.template == null or not e.template.is_detector:
            continue
        if e.owner_player != by_player and not is_ally(e.owner_player, by_player):
            continue
        var sight_fx: int = Fx.from_int(e.template.sight_range_cells if e.template.sight_range_cells > 0 else 4)
        var dx: int = target.pos_x - e.pos_x
        var dy: int = target.pos_y - e.pos_y
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx > sight_fx or dy > sight_fx:
            continue
        if dx * dx + dy * dy <= sight_fx * sight_fx:
            return true
    return false


# Stamp a building's square footprint impassable in the PathGrid (no-op when
# there is no path grid or the entity is not a structure).
func _stamp_building_footprint(e: Entity) -> void:
    if path_grid == null or e == null or e.template == null:
        return
    if not String(e.template.id).begins_with("building_"):
        return
    var size: int = e.template.footprint if e.template.footprint > 0 else 2
    var anchor_x: int = (e.pos_x >> 16) - size / 2
    var anchor_y: int = (e.pos_y >> 16) - size / 2
    path_grid.stamp_blocked(anchor_x, anchor_y, size)
    if naval_path_grid != null:
        naval_path_grid.stamp_blocked(anchor_x, anchor_y, size)
    _invalidate_paths_through(anchor_x, anchor_y, size)


# Replan-on-block: any unit whose remaining waypoints or active flow field
# cross the newly blocked cells drops its route and re-requests a path on
# its next tick.
func _invalidate_paths_through(anchor_x: int, anchor_y: int, size: int) -> void:
    if path_grid == null:
        return
    for e in entities:
        if not e.active or e.locomotor == null:
            continue
        var loco = e.locomotor
        var crosses: bool = false
        for wp in loco.path:
            var wx: int = int(wp[0]) >> 16
            var wy: int = int(wp[1]) >> 16
            if wx >= anchor_x and wx < anchor_x + size and wy >= anchor_y and wy < anchor_y + size:
                crosses = true
                break
        if not crosses and loco.flow_field != null:
            for dy in size:
                for dx in size:
                    if loco.flow_field.dist_at(anchor_x + dx, anchor_y + dy) >= 0:
                        crosses = true
                        break
                if crosses:
                    break
        if crosses:
            loco.invalidate_path()


# Free a building's footprint again (sold or destroyed structure).
func _unstamp_building_footprint(e: Entity) -> void:
    if path_grid == null or e == null or e.template == null:
        return
    if not String(e.template.id).begins_with("building_"):
        return
    var size: int = e.template.footprint if e.template.footprint > 0 else 2
    var anchor_x: int = (e.pos_x >> 16) - size / 2
    var anchor_y: int = (e.pos_y >> 16) - size / 2
    path_grid.unstamp(anchor_x, anchor_y, size, map_data)
    if naval_path_grid != null:
        naval_path_grid.unstamp(anchor_x, anchor_y, size, map_data)


# Read-only placement legality query. Used by the CMD_PLACE_BUILDING handler
# and, as a preview, by the UI placement ghost.
func can_place_building(owner_player: int, tmpl: UnitTemplate, cx: int, cy: int,
        ignore_entity_id: int = -1, require_adjacency: bool = true) -> bool:
    if tmpl == null:
        return false
    var size: int = tmpl.footprint if tmpl.footprint > 0 else 2
    var on_water: bool = tmpl.is_naval

    # 1. Every footprint cell: in bounds, the right terrain for the structure's
    #    domain (CLEAR for ground structures, WATER for naval ones), not blocked.
    for dy in size:
        for dx in size:
            var x: int = cx + dx
            var y: int = cy + dy
            if map_data != null:
                if not map_data.in_bounds(x, y):
                    return false
                var terr: int = map_data.get_terrain(x, y)
                if on_water:
                    if terr != MapData.CELL_WATER:
                        return false
                elif terr != MapData.CELL_CLEAR:
                    return false
            if on_water:
                if naval_path_grid != null and not naval_path_grid.is_passable_cell(x, y):
                    return false
            elif path_grid != null and not path_grid.is_passable_cell(x, y):
                return false

    # 2. No resource field on the footprint; without a path grid (synthetic
    #    scenarios) also reject overlap with existing building footprints.
    for e in entities:
        if not e.active or e.template == null:
            continue
        var is_field: bool = e.template.id == &"resource_field"
        var is_building: bool = String(e.template.id).begins_with("building_")
        if not is_field and not (is_building and path_grid == null):
            continue
        var esize: int = 1 if is_field else (e.template.footprint if e.template.footprint > 0 else 2)
        var eax: int = (e.pos_x >> 16) - esize / 2
        var eay: int = (e.pos_y >> 16) - esize / 2
        if cx < eax + esize and cx + size > eax and cy < eay + esize and cy + size > eay:
            return false

    # 2b. No mobile ground unit standing on the footprint (aircraft fly above).
    for u in entities:
        if not u.active or u.template == null:
            continue
        if u.id == ignore_entity_id:
            continue
        if String(u.template.id).begins_with("building_") or u.template.id == &"resource_field":
            continue
        if u.template.is_aircraft:
            continue
        var ux: int = u.pos_x >> 16
        var uy: int = u.pos_y >> 16
        if ux >= cx and ux < cx + size and uy >= cy and uy < cy + size:
            return false

    # 3. Adjacency: some own structure within BUILD_ADJACENCY_CELLS of the
    #    footprint centre (skipped if the player owns no structures yet, or for
    #    MCV deployment which founds a new base).
    if not require_adjacency:
        return true
    var has_any_building: bool = false
    var centre_x: int = cx + size / 2
    var centre_y: int = cy + size / 2
    for e2 in entities:
        if not e2.active or e2.owner_player != owner_player or e2.template == null:
            continue
        if not String(e2.template.id).begins_with("building_"):
            continue
        has_any_building = true
        var dx2: int = (e2.pos_x >> 16) - centre_x
        var dy2: int = (e2.pos_y >> 16) - centre_y
        if dx2 < 0: dx2 = -dx2
        if dy2 < 0: dy2 = -dy2
        var cheb: int = dx2 if dx2 > dy2 else dy2
        if cheb <= BUILD_ADJACENCY_CELLS:
            return true
    return not has_any_building


# Convenience finder (linear scan; OK for the demo's ~150 entities).
func find_entity(id: int) -> Entity:
    for e in entities:
        if e.id == id:
            return e
    return null


func queue_command(cmd: Dictionary) -> void:
    var t: int = int(cmd.get("execution_tick", tick_count))
    if not command_queue.has(t):
        command_queue[t] = []
    command_queue[t].append(cmd)
    replay_commands.append(cmd.duplicate(true))


# ---- The tick --------------------------------------------------------------

func step() -> void:
    # 0. Reset the per-tick presentation event feed.
    frame_events.clear()
    silent_removals.clear()

    # 1. Commands scheduled for this tick (deterministic order).
    if command_queue.has(tick_count):
        var cmds: Array = command_queue[tick_count]
        cmds.sort_custom(_sort_cmds)
        for cmd in cmds:
            _execute_command(cmd)
        command_queue.erase(tick_count)

    # 1b. Resolve queued path requests (budgeted, deterministic order).
    if pathfinder != null:
        pathfinder.process()
    if naval_pathfinder != null:
        naval_pathfinder.process()

    # 1c. Skirmish AI decision passes (fixed cadence per registered brain).
    for brain in ai_players:
        if brain.should_act(tick_count):
            brain.tick(self)

    # 1d. Mission script evaluation (Part 14).
    if mission != null and (tick_count % ScriptEngine.EVAL_INTERVAL) == 0:
        mission.evaluate(self)

    # 2. Module updates (entities iterated in spawn order; modules in template order).
    for e in entities:
        if not e.active:
            continue
        for m in e.update_modules:
            m.tick(e, self)

    # 2b. Resolve projectile impacts due this tick.
    if not projectiles.is_empty():
        _resolve_projectiles()

    # 3. Process pending spawns from this tick (so they enter the world but
    #    don't participate in this tick's update loop).
    if not pending_spawns.is_empty():
        for s in pending_spawns:
            var spawned: Entity = spawn(s["template"], int(s["pos_x"]), int(s["pos_y"]), int(s["owner"]))
            if s.has("rally_x"):
                spawned.target_x = int(s["rally_x"])
                spawned.target_y = int(s["rally_y"])
                spawned.has_target = true
                spawned.order_type = Entity.ORDER_MOVE
                spawned.order_x = spawned.target_x
                spawned.order_y = spawned.target_y
        pending_spawns.clear()

    # 4. Cull dead (freeing the footprints of sold/destroyed structures first).
    for e in entities:
        if not e.active:
            _unstamp_building_footprint(e)
            # Destroyed vehicles leave a neutral burnt-out husk (Part 21).
            if not silent_removals.has(e.id) and e.template != null \
                    and e.template.locomotor_speed_fx > 0 and not e.template.is_aircraft \
                    and not e.template.is_naval and e.template.id != &"husk" \
                    and (e.template.armor_class == ArmorClass.LIGHT or e.template.armor_class == ArmorClass.HEAVY):
                var husk_tmpl: UnitTemplate = Templates.get_template(&"husk")
                if husk_tmpl != null:
                    enqueue_spawn(husk_tmpl, e.pos_x, e.pos_y, 0)
            frame_events.append({
                "type": EVENT_DEATH,
                "id": e.id,
                "x": e.pos_x,
                "y": e.pos_y,
                "template": e.template.id if e.template != null else &"",
                "owner": e.owner_player,
                "silent": silent_removals.has(e.id),
            })
    entities = entities.filter(func(e: Entity) -> bool: return e.active)

    # 4a. Idle-unit separation push (only on terrain maps).
    if path_grid != null and (tick_count % SEPARATION_INTERVAL) == 0:
        _separate_idle_units()

    # 4a2. Gate pass: gates open for nearby owner/ally units, close otherwise.
    if path_grid != null and (tick_count % GATE_INTERVAL) == 0:
        _update_gates()

    # 4b. Paid repair pass (RA model: REPAIR_STEP_HP at REPAIR_PERCENT of cost).
    _process_repairs()

    # 4b2. Elite veterancy self-heal (Generals heroic regeneration analog).
    if (tick_count % ELITE_HEAL_INTERVAL) == 0:
        for e_heal in entities:
            if e_heal.active and e_heal.rank >= 2 and e_heal.template != null \
                    and e_heal.health > 0 and e_heal.health < e_heal.template.max_health:
                e_heal.health += ELITE_HEAL_HP
                if e_heal.health > e_heal.template.max_health:
                    e_heal.health = e_heal.template.max_health

    # 4b3. Husk decay: wrecks crumble away over time (Part 21).
    if (tick_count % HUSK_DECAY_INTERVAL) == 0:
        for e_husk in entities:
            if e_husk.active and e_husk.template != null and e_husk.template.id == &"husk":
                e_husk.health -= HUSK_DECAY_HP
                if e_husk.health <= 0:
                    e_husk.health = 0
                    e_husk.active = false

    # 4b4. Optional timed crate respawning (Part 21 match rule).
    if crate_respawn_enabled and map_data != null and (tick_count % CRATE_RESPAWN_INTERVAL) == 0:
        _respawn_crate()

    # 4c. Special-power charging (Part 15) and crate pickups.
    if not players.is_empty() and (tick_count % POWER_CHARGE_INTERVAL) == 0:
        _charge_special_powers()
    if (tick_count % CRATE_INTERVAL) == 0:
        _process_crates()

    # 5. Recompute per-player power totals (cheap O(N) over entities).
    _recompute_power()

    # 5b. Periodic fog-of-war visibility recompute.
    if vision != null and (tick_count % VisionSystem.UPDATE_INTERVAL) == 0:
        vision.update(self)

    # 5c. Periodic victory check (classic rule: last player with structures wins).
    if winner_player == 0 and victory_rule_enabled and (tick_count % VICTORY_CHECK_INTERVAL) == 0:
        _check_victory()

    # 6. Publish snapshot for the presentation layer.
    latest_snapshot = _make_snapshot()

    tick_count += 1


# ---- Canonical state CRC ---------------------------------------------------
#
# Includes player state and resource fields *conditionally*: only entries
# with non-zero / non-default values contribute. The determinism test
# scenario has no players registered and no resource fields, so the CRC
# computation is byte-identical to the pre-economy version — CRC=0xAF506D26
# remains the canonical value.

func state_crc32() -> int:
    var values: Array = []
    values.append(tick_count)
    values.append(rng.state)
    values.append(entities.size())
    if map_crc_value != 0:
        values.append(0xF1A6_5003)
        values.append(map_crc_value)
    for e in entities:
        values.append(e.id)
        values.append(e.owner_player)
        values.append(e.pos_x)
        values.append(e.pos_y)
        values.append(e.target_x)
        values.append(e.target_y)
        values.append(1 if e.has_target else 0)
        values.append(e.facing16)
        values.append(e.health)
        values.append(1 if e.active else 0)
        if e.experience != 0:
            values.append(0xF1A6_5005)
            values.append(e.experience)
            values.append(e.rank)
        if e.shield_until_tick != 0:
            values.append(0xF1A6_500B)
            values.append(e.shield_until_tick)
        for m_t in e.all_modules:
            if m_t is TransportUpdate and not m_t.manifest.is_empty():
                values.append(0xF1A6_5009)
                for entry_t in m_t.manifest:
                    values.append(Crc32.hash_string(String(entry_t.get("template_id", ""))))
                    values.append(int(entry_t.get("health", 0)))
                    values.append(int(entry_t.get("experience", 0)))
                    values.append(int(entry_t.get("rank", 0)))
        if e.template != null and e.template.garrison_capacity > 0:
            for m_g in e.all_modules:
                if not (m_g is GarrisonUpdate):
                    continue
                if m_g.occupants.is_empty() and m_g.boarding_ids.is_empty() and m_g.reload_timer == 0:
                    continue
                values.append(0xF1A6_500A)
                values.append(int(m_g.reload_timer))
                var sorted_boarding: Array = m_g.boarding_ids.duplicate()
                sorted_boarding.sort()
                for bid_g in sorted_boarding:
                    values.append(int(bid_g))
                for entry_g in m_g.occupants:
                    values.append(Crc32.hash_string(String(entry_g.get("template_id", ""))))
                    values.append(int(entry_g.get("health", 0)))
                    values.append(int(entry_g.get("experience", 0)))
                    values.append(int(entry_g.get("rank", 0)))
    # Players (sorted by id, only registered slots).
    for i in players.size():
        var p: Player = players[i]
        if p == null:
            continue
        values.append(0xF1A6_5001)
        values.append(p.id)
        values.append(p.credits)
        values.append(p.power_generated)
        values.append(p.power_drain)
        values.append(p.tech_level)
        values.append(p.speed_bonus_fx)
        values.append(p.damage_bonus_fx)
        values.append(p.armor_bonus_fx)
        values.append(p.researched_upgrades.size())
        if p.faction_id != &"":
            values.append(0xF1A6_5007)
            values.append(Crc32.hash_string(String(p.faction_id)))
        if not p.power_charges.is_empty():
            values.append(0xF1A6_5008)
            var pc_keys: Array = []
            for pk in p.power_charges.keys():
                pc_keys.append(String(pk))
            pc_keys.sort()
            for pk2 in pc_keys:
                values.append(Crc32.hash_string(pk2))
                values.append(int(p.power_charges[pk2]))
    # Resource fields (sorted by id, only non-zero entries).
    var rf_keys: Array = resource_fields.keys()
    rf_keys.sort()
    for k in rf_keys:
        var v: int = int(resource_fields[k])
        if v == 0:
            continue
        values.append(0xF1A6_5002)
        values.append(int(k))
        values.append(v)
    # Projectiles in flight (only when present).
    for p3 in projectiles:
        values.append(0xF1A6_5004)
        values.append(int(p3["impact_tick"]))
        values.append(int(p3["x"]))
        values.append(int(p3["y"]))
        values.append(int(p3["damage"]))
    # Mission script state (only when a mission is attached).
    if mission != null:
        values.append(0xF1A6_5006)
        values.append_array(mission.crc_values())
    return Crc32.of_ints(values)


# ---- Internals -------------------------------------------------------------

static func _sort_cmds(a: Dictionary, b: Dictionary) -> bool:
    var ta: int = int(a.get("type", 0))
    var tb: int = int(b.get("type", 0))
    if ta != tb:
        return ta < tb
    return int(a.get("sort_id", 0)) < int(b.get("sort_id", 0))


func _execute_command(cmd: Dictionary) -> void:
    var t: int = int(cmd.get("type", 0))
    match t:
        Commands.CMD_MOVE:
            _execute_move(cmd, Entity.ORDER_MOVE)
        Commands.CMD_ATTACK_MOVE:
            _execute_move(cmd, Entity.ORDER_ATTACK_MOVE)
        Commands.CMD_PATROL:
            _execute_move(cmd, Entity.ORDER_PATROL)
        Commands.CMD_STOP:
            _execute_stop(cmd)
        Commands.CMD_SET_STANCE:
            _execute_set_stance(cmd)
        Commands.CMD_SET_RALLY:
            _execute_set_rally(cmd)
        Commands.CMD_QUEUE_UNIT:
            _execute_queue_unit(cmd)
        Commands.CMD_CANCEL_UNIT:
            _execute_cancel_unit(cmd)
        Commands.CMD_QUEUE_BUILDING:
            _execute_queue_building(cmd)
        Commands.CMD_PLACE_BUILDING:
            _execute_place_building(cmd)
        Commands.CMD_CANCEL_BUILDING:
            _execute_cancel_building(cmd)
        Commands.CMD_SELL_BUILDING:
            _execute_sell_building(cmd)
        Commands.CMD_REPAIR_BUILDING:
            _execute_repair_building(cmd)
        Commands.CMD_DEPLOY_MCV:
            _execute_deploy_mcv(cmd)
        Commands.CMD_PLACE_WALL:
            _execute_place_wall(cmd)
        Commands.CMD_LOAD_TRANSPORT:
            _execute_load_transport(cmd)
        Commands.CMD_UNLOAD_TRANSPORT:
            _execute_unload_transport(cmd)
        Commands.CMD_GARRISON:
            _execute_garrison(cmd)
        Commands.CMD_UNGARRISON:
            _execute_ungarrison(cmd)
        Commands.CMD_ASSIGN_HARVEST:
            _execute_assign_harvest(cmd)
        Commands.CMD_USE_POWER:
            _execute_use_power(cmd)
        Commands.CMD_QUEUE_UPGRADE:
            _execute_queue_upgrade(cmd)
        Commands.CMD_RESEARCH:
            _execute_research(cmd)
        Commands.CMD_GIVE_CREDITS:
            _execute_give_credits(cmd)
        Commands.CMD_SPAWN:
            pass  # reserved


func _execute_move(cmd: Dictionary, order_type: int) -> void:
    issue_group_order(
        cmd.get("entity_ids", []),
        int(cmd.get("target_x", 0)), int(cmd.get("target_y", 0)),
        order_type, bool(cmd.get("spread", false)), bool(cmd.get("queued", false)))


func issue_group_order(ids: Array, tx: int, ty: int, order_type: int, spread: bool,
        queued: bool = false) -> void:
    if ids.is_empty():
        return
    var id_to_offset: Dictionary = {}
    if spread and ids.size() > 1:
        var n: int = ids.size()
        var side: int = 1
        while side * side < n:
            side += 1
        var spacing_fx: int = (Fx.ONE * 3) / 2
        var half: int = ((side - 1) * spacing_fx) / 2
        for i in n:
            var row: int = i / side
            var col: int = i - row * side
            var ox: int = col * spacing_fx - half
            var oy: int = row * spacing_fx - half
            id_to_offset[int(ids[i])] = [ox, oy]
    var id_set: Dictionary = {}
    for i in ids:
        id_set[int(i)] = true

    var ff = null
    if not queued and path_grid != null and ids.size() >= FlowField.GROUP_THRESHOLD:
        var candidate := FlowField.new()
        candidate.build(path_grid, tx >> 16, ty >> 16)
        if candidate.valid:
            ff = candidate

    for e in entities:
        if not id_set.has(e.id):
            continue
        var ex: int = tx
        var ey: int = ty
        if id_to_offset.has(e.id):
            var off = id_to_offset[e.id]
            ex = tx + off[0]
            ey = ty + off[1]
        var busy: bool = e.order_type != Entity.ORDER_NONE or e.has_target
        if queued and busy:
            e.order_queue.append({"type": order_type, "x": ex, "y": ey})
            continue
        if not queued:
            e.order_queue.clear()
        apply_order(e, order_type, ex, ey)
        if e.locomotor != null and (e.template == null or (not e.template.is_aircraft and not e.template.is_naval)):
            e.locomotor.set_flow_field(ff)


func apply_order(e: Entity, order_type: int, ex: int, ey: int) -> void:
    if order_type == Entity.ORDER_PATROL:
        e.patrol_return_x = e.pos_x
        e.patrol_return_y = e.pos_y
    e.target_x = ex
    e.target_y = ey
    e.has_target = true
    e.order_type = order_type
    e.order_x = ex
    e.order_y = ey
    e.has_anchor = false
    if e.locomotor != null:
        e.locomotor.set_flow_field(null)


func _execute_stop(cmd: Dictionary) -> void:
    var ids: Array = cmd.get("entity_ids", [])
    var id_set: Dictionary = {}
    for i in ids:
        id_set[int(i)] = true
    for e in entities:
        if id_set.has(e.id):
            e.has_target = false
            e.order_type = Entity.ORDER_NONE
            e.order_queue.clear()
            e.has_anchor = false


func _execute_set_stance(cmd: Dictionary) -> void:
    var ids: Array = cmd.get("entity_ids", [])
    var stance: int = clampi(int(cmd.get("stance", Entity.STANCE_AGGRESSIVE)), 0, 2)
    var id_set: Dictionary = {}
    for i in ids:
        id_set[int(i)] = true
    for e in entities:
        if id_set.has(e.id):
            e.stance = stance
            if stance == Entity.STANCE_HOLD_FIRE and e.combat != null:
                e.combat.target_id = -1


func _execute_set_rally(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    if building_id < 0:
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ProductionUpdate:
            m.set_rally(int(cmd.get("target_x", 0)), int(cmd.get("target_y", 0)))
            return


func _execute_queue_unit(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    var unit_type: StringName = cmd.get("unit_type", &"")
    if building_id < 0 or unit_type == &"":
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ProductionUpdate:
            m.queue_unit(self, b.owner_player, unit_type)
            return


func _execute_cancel_unit(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    if building_id < 0:
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ProductionUpdate:
            m.cancel_last(self, b.owner_player)
            return


func _execute_queue_building(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    var building_type: StringName = cmd.get("building_type", &"")
    if building_id < 0 or building_type == &"":
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ConstructionUpdate:
            m.queue_building(self, b.owner_player, building_type)
            return


func try_place_ready_building(yard: Entity, cu, cx: int, cy: int) -> bool:
    if yard == null or cu == null or cu.ready_type == &"":
        return false
    var tmpl: UnitTemplate = Templates.get_template(cu.ready_type)
    if tmpl == null:
        return false
    if not can_place_building(yard.owner_player, tmpl, cx, cy):
        return false
    var size: int = tmpl.footprint if tmpl.footprint > 0 else 2
    var pos_x: int = cx * Fx.ONE + (size * Fx.ONE) / 2
    var pos_y: int = cy * Fx.ONE + (size * Fx.ONE) / 2
    spawn(tmpl, pos_x, pos_y, yard.owner_player)
    cu.ready_type = &""
    frame_events.append({
        "type": EVENT_PLACED,
        "x": pos_x,
        "y": pos_y,
        "template": tmpl.id,
        "owner": yard.owner_player,
    })
    var stats_player: Player = get_player(yard.owner_player)
    if stats_player != null:
        stats_player.structures_built += 1
    return true


func _execute_place_building(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    var building_type: StringName = cmd.get("building_type", &"")
    var cx: int = int(cmd.get("cx", -1))
    var cy: int = int(cmd.get("cy", -1))
    if building_id < 0 or building_type == &"":
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ConstructionUpdate:
            if m.ready_type != building_type:
                return
            try_place_ready_building(b, m, cx, cy)
            return


func _execute_cancel_building(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    if building_id < 0:
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ConstructionUpdate:
            m.cancel(self, b.owner_player)
            return


# Sell an own structure for 50% of its cost (RA RefundPercent). The footprint
# is freed during the cull step.
func _execute_sell_building(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    if building_id < 0:
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active or b.template == null:
        return
    if not String(b.template.id).begins_with("building_"):
        return
    var p: Player = get_player(b.owner_player)
    if p != null:
        p.credits += (b.template.cost * Balance.REFUND_PERCENT_FX) >> Fx.SHIFT
    b.health = 0
    b.active = false


# Toggle paid repair on an own structure.
func _execute_repair_building(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    if building_id < 0:
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active or b.template == null:
        return
    if not String(b.template.id).begins_with("building_"):
        return
    b.repairing = not b.repairing


# MCV deployment: the MCV unpacks into a Headquarters centred on its current
# cell. The HQ footprint must be clear and unoccupied (the MCV itself is
# ignored); no base-adjacency requirement — this is how new bases are founded.
func _execute_deploy_mcv(cmd: Dictionary) -> void:
    var entity_id: int = int(cmd.get("entity_id", -1))
    if entity_id < 0:
        return
    var mcv: Entity = find_entity(entity_id)
    if mcv == null or not mcv.active or mcv.template == null or mcv.template.id != &"mcv":
        return
    var hq_tmpl: UnitTemplate = Templates.get_template(&"building_hq")
    if hq_tmpl == null:
        return
    var size: int = hq_tmpl.footprint if hq_tmpl.footprint > 0 else 3
    var anchor_x: int = (mcv.pos_x >> 16) - size / 2
    var anchor_y: int = (mcv.pos_y >> 16) - size / 2
    if not can_place_building(mcv.owner_player, hq_tmpl, anchor_x, anchor_y, mcv.id, false):
        return
    var pos_x: int = anchor_x * Fx.ONE + (size * Fx.ONE) / 2
    var pos_y: int = anchor_y * Fx.ONE + (size * Fx.ONE) / 2
    mcv.active = false
    spawn(hq_tmpl, pos_x, pos_y, mcv.owner_player)
    frame_events.append({
        "type": EVENT_PLACED,
        "x": pos_x,
        "y": pos_y,
        "template": hq_tmpl.id,
        "owner": mcv.owner_player,
    })
    var deploy_stats: Player = get_player(mcv.owner_player)
    if deploy_stats != null:
        deploy_stats.structures_built += 1


# Instant wall-segment placement (classic C&C: walls bypass the build slot and
# are paid per segment). Legality uses the normal placement rules.
func _execute_place_wall(cmd: Dictionary) -> void:
    var player_id: int = int(cmd.get("player_id", 0))
    var cx: int = int(cmd.get("cx", -1))
    var cy: int = int(cmd.get("cy", -1))
    var p: Player = get_player(player_id)
    var tmpl: UnitTemplate = Templates.get_template(&"building_wall")
    if p == null or tmpl == null or cx < 0 or cy < 0:
        return
    if not Factions.can_build_structure(p, &"building_wall"):
        return
    if p.credits < tmpl.cost:
        return
    if not can_place_building(player_id, tmpl, cx, cy):
        return
    p.credits -= tmpl.cost
    var pos_x: int = cx * Fx.ONE + Fx.HALF
    var pos_y: int = cy * Fx.ONE + Fx.HALF
    spawn(tmpl, pos_x, pos_y, player_id)
    frame_events.append({
        "type": EVENT_PLACED,
        "x": pos_x,
        "y": pos_y,
        "template": tmpl.id,
        "owner": player_id,
    })
    p.structures_built += 1


# Order own infantry aboard a transport.
func _execute_load_transport(cmd: Dictionary) -> void:
    var transport_id: int = int(cmd.get("transport_id", -1))
    var t: Entity = find_entity(transport_id)
    if t == null or not t.active:
        return
    for m in t.all_modules:
        if m is TransportUpdate:
            m.request_load(self, t, cmd.get("entity_ids", []))
            return


# Unload every passenger at the transport's current position.
func _execute_unload_transport(cmd: Dictionary) -> void:
    var transport_id: int = int(cmd.get("transport_id", -1))
    var t: Entity = find_entity(transport_id)
    if t == null or not t.active:
        return
    for m in t.all_modules:
        if m is TransportUpdate:
            m.unload(self, t)
            return


# Order infantry into a garrisonable structure.
func _execute_garrison(cmd: Dictionary) -> void:
    var structure_id: int = int(cmd.get("structure_id", -1))
    var s: Entity = find_entity(structure_id)
    if s == null or not s.active:
        return
    for m in s.all_modules:
        if m is GarrisonUpdate:
            m.request_garrison(self, s, cmd.get("entity_ids", []))
            return


# Release every occupant of a garrisoned structure.
func _execute_ungarrison(cmd: Dictionary) -> void:
    var structure_id: int = int(cmd.get("structure_id", -1))
    var s: Entity = find_entity(structure_id)
    if s == null or not s.active:
        return
    for m in s.all_modules:
        if m is GarrisonUpdate:
            m.ungarrison(self, s)
            return


# Send the selected harvesters to gather from a specific resource field.
func _execute_assign_harvest(cmd: Dictionary) -> void:
    var field_id: int = int(cmd.get("field_id", -1))
    if field_id < 0:
        return
    for id in cmd.get("entity_ids", []):
        var e: Entity = find_entity(int(id))
        if e == null or not e.active:
            continue
        for m in e.all_modules:
            if m is HarvesterUpdate:
                m.assign_field(self, e, field_id)
                break


const REPAIR_INTERVAL_TICKS: int = 6

# Elite (rank 2) units regenerate slowly (Part 17 backlog: per-rank self-heal).
const ELITE_HEAL_INTERVAL: int = 30
const ELITE_HEAL_HP: int = 2

# Special-power charging cadence (Part 15).
const POWER_CHARGE_INTERVAL: int = 15
# Crate pickup scan cadence and range (one cell).
const CRATE_INTERVAL: int = 5
const CRATE_PICKUP_RANGE_FX: int = 65536
const CRATE_CREDITS_REWARD: int = 500

# Husk decay (Part 21): wrecks lose HUSK_DECAY_HP every HUSK_DECAY_INTERVAL ticks.
const HUSK_DECAY_INTERVAL: int = 300
const HUSK_DECAY_HP: int = 40

# Optional timed crate respawning (Part 21).
const CRATE_RESPAWN_INTERVAL: int = 2700
const CRATE_RESPAWN_CAP: int = 6
var crate_respawn_enabled: bool = false

# Idle-unit separation: overlapping idle ground units are nudged apart so
# factory output and crowded groups spread out naturally.
const SEPARATION_INTERVAL: int = 10
const SEPARATION_DIST_FX: int = 32768    # half a cell
const SEPARATION_PUSH_FX: int = 8192     # 1/8 cell per pass

const GATE_INTERVAL: int = 10
const GATE_OPEN_RANGE_CELLS: int = 2

# RA repair model: REPAIR_STEP_HP restored every REPAIR_INTERVAL_TICKS at 25%
# of the structure's proportional cost, while credits last.
func _process_repairs() -> void:
    if (tick_count % REPAIR_INTERVAL_TICKS) != 0:
        return
    for e in entities:
        if not e.active or not e.repairing or e.template == null:
            continue
        if e.health >= e.template.max_health:
            e.repairing = false
            continue
        var p: Player = get_player(e.owner_player)
        if p == null:
            continue
        var repair_total_cost: int = (e.template.cost * Balance.REPAIR_PERCENT_FX) >> Fx.SHIFT
        var step_cost: int = (repair_total_cost * Balance.REPAIR_STEP_HP) / e.template.max_health
        if step_cost < 1:
            step_cost = 1
        if p.credits < step_cost:
            continue
        p.credits -= step_cost
        e.health += Balance.REPAIR_STEP_HP
        if e.health >= e.template.max_health:
            e.health = e.template.max_health
            e.repairing = false


# Deterministic O(N²) pass over idle mobile ground units (every
# SEPARATION_INTERVAL ticks, only on terrain maps): the later-spawned unit of
# an overlapping pair is pushed away, never into impassable cells.
func _separate_idle_units() -> void:
    var idle: Array = []
    for e in entities:
        if not e.active or e.template == null:
            continue
        if e.template.locomotor_speed_fx <= 0 or e.template.is_aircraft or e.template.is_naval:
            continue
        if e.has_target:
            continue
        idle.append(e)
    var threshold_sq: int = SEPARATION_DIST_FX * SEPARATION_DIST_FX
    for i in idle.size():
        var a: Entity = idle[i]
        for j in range(i + 1, idle.size()):
            var b: Entity = idle[j]
            var dx: int = b.pos_x - a.pos_x
            var dy: int = b.pos_y - a.pos_y
            if dx * dx + dy * dy >= threshold_sq:
                continue
            var push_x: int = SEPARATION_PUSH_FX
            var push_y: int = 0
            if dx != 0 or dy != 0:
                var dist: int = Fx2.length(dx, dy)
                if dist < 1:
                    dist = 1
                push_x = (dx * SEPARATION_PUSH_FX) / dist
                push_y = (dy * SEPARATION_PUSH_FX) / dist
            var nx: int = b.pos_x + push_x
            var ny: int = b.pos_y + push_y
            if path_grid.is_passable_cell(nx >> 16, ny >> 16):
                b.pos_x = nx
                b.pos_y = ny


# Gates open (footprint unstamped) while an owner or allied mobile ground unit
# stands within GATE_OPEN_RANGE_CELLS, and close (footprint re-stamped) when no
# friendly is near. Deterministic: recomputed from entity state on a fixed
# cadence, entities iterated in spawn order.
func _update_gates() -> void:
    var range_fx: int = Fx.from_int(GATE_OPEN_RANGE_CELLS)
    for gate in entities:
        if not gate.active or gate.template == null or gate.template.id != &"building_gate":
            continue
        var want_open: bool = false
        for u in entities:
            if not u.active or u.template == null:
                continue
            if u.template.locomotor_speed_fx <= 0 or u.template.is_aircraft:
                continue
            if u.owner_player != gate.owner_player and not is_ally(u.owner_player, gate.owner_player):
                continue
            var dx: int = u.pos_x - gate.pos_x
            var dy: int = u.pos_y - gate.pos_y
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            if dx <= range_fx and dy <= range_fx:
                want_open = true
                break
        if want_open and not gate.gate_open:
            gate.gate_open = true
            _unstamp_building_footprint(gate)
        elif not want_open and gate.gate_open:
            gate.gate_open = false
            _stamp_building_footprint(gate)


# Terrain line-of-fire: direct fire between two ground entities is blocked when
# an intermediate cell on the straight line stands higher than both endpoints
# (a ridge or cliff in the way). Aircraft ignore the rule, as do scenarios
# without a generated map.
func has_line_of_fire(attacker: Entity, target: Entity) -> bool:
    if map_data == null or attacker == null or target == null:
        return true
    if attacker.template != null and attacker.template.is_aircraft:
        return true
    if target.template != null and target.template.is_aircraft:
        return true
    var x1: int = attacker.pos_x >> 16
    var y1: int = attacker.pos_y >> 16
    var x2: int = target.pos_x >> 16
    var y2: int = target.pos_y >> 16
    var max_elev: int = map_data.get_elevation(x1, y1)
    var target_elev: int = map_data.get_elevation(x2, y2)
    if target_elev > max_elev:
        max_elev = target_elev
    var dx: int = x2 - x1
    var dy: int = y2 - y1
    var adx: int = dx if dx >= 0 else -dx
    var ady: int = dy if dy >= 0 else -dy
    var sx: int = 1 if dx >= 0 else -1
    var sy: int = 1 if dy >= 0 else -1
    var x: int = x1
    var y: int = y1
    if adx >= ady:
        var err: int = adx / 2
        while x != x2:
            err -= ady
            if err < 0:
                y += sy
                err += adx
            x += sx
            if x == x2 and y == y2:
                break
            if map_data.get_elevation(x, y) > max_elev:
                return false
    else:
        var err2: int = ady / 2
        while y != y2:
            err2 -= adx
            if err2 < 0:
                x += sx
                err2 += ady
            y += sy
            if x == x2 and y == y2:
                break
            if map_data.get_elevation(x, y) > max_elev:
                return false
    return true


# ---- Projectiles -------------------------------------------------------------

func _resolve_projectiles() -> void:
    var remaining: Array = []
    for p in projectiles:
        if int(p["impact_tick"]) > tick_count:
            remaining.append(p)
            continue
        _resolve_projectile_impact(p)
    projectiles = remaining


func _resolve_projectile_impact(p: Dictionary) -> void:
    var attacker_player: int = int(p.get("attacker_player", 0))
    var atk: Player = get_player(attacker_player)
    var attacker_bonus: int = atk.damage_bonus_fx if atk != null else Fx.ONE
    attacker_bonus = (attacker_bonus * int(p.get("rank_bonus", Fx.ONE))) >> Fx.SHIFT
    var splash_cells: int = int(p.get("splash_radius_cells", 0))

    frame_events.append({
        "type": EVENT_IMPACT,
        "x": int(p["x"]),
        "y": int(p["y"]),
        "splash": splash_cells,
        "damage_type": int(p.get("damage_type", 0)),
    })

    if splash_cells <= 0:
        # Homing single-target projectile: hits its target if it still exists.
        var t: Entity = find_entity(int(p.get("target_id", -1)))
        if t == null or not t.active:
            return
        _apply_projectile_damage(p, t, 0, attacker_bonus, attacker_player)
        return

    # Splash: every valid victim within the radius takes falloff damage.
    var ix: int = int(p["x"])
    var iy: int = int(p["y"])
    var radius_fx: int = Fx.from_int(splash_cells)
    for e in entities:
        if not e.active or e.template == null:
            continue
        if e.owner_player == attacker_player:
            continue   # no friendly fire in v1
        if e.template.id == &"resource_field":
            continue
        var is_air: bool = e.template.is_aircraft
        if is_air and not bool(p.get("targets_air", false)):
            continue
        if not is_air and not bool(p.get("targets_ground", true)):
            continue
        var dx: int = e.pos_x - ix
        var dy: int = e.pos_y - iy
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if dx > radius_fx or dy > radius_fx:
            continue
        var dist_fx: int = Fx2.length(dx, dy)
        if dist_fx > radius_fx:
            continue
        _apply_projectile_damage(p, e, dist_fx, attacker_bonus, attacker_player)


func _apply_projectile_damage(p: Dictionary, target: Entity, dist_fx: int,
        attacker_bonus: int, attacker_player: int) -> void:
    var def_player: Player = get_player(target.owner_player)
    var defender_bonus: int = def_player.armor_bonus_fx if def_player != null else Fx.ONE
    var armor_class: int = target.template.armor_class if target.template != null else 0
    var dmg: int = Balance.modify_damage(
        int(p["damage"]), int(p["damage_type"]), armor_class,
        attacker_bonus, defender_bonus, dist_fx, int(p.get("spread_factor", 6)))
    if target.shield_until_tick > tick_count:
        dmg = dmg >> 1
        if dmg < 1:
            dmg = 1
    target.health -= dmg
    if target.health <= 0:
        target.health = 0
        target.active = false
        award_combat_experience(find_entity(int(p.get("source_id", -1))), target)
        var atk2: Player = get_player(attacker_player)
        if atk2 != null:
            atk2.kills += 1
        if def_player != null:
            def_player.losses += 1


func award_combat_experience(attacker: Entity, victim: Entity) -> void:
    if attacker == null or not attacker.active or attacker.template == null:
        return
    if victim == null or victim.template == null:
        return
    var gain: int = victim.template.cost
    if gain <= 0:
        gain = 100
    attacker.experience += gain
    var base: int = attacker.template.cost
    if base <= 0:
        base = 200
    if attacker.rank < 2 and attacker.experience >= base * 5:
        attacker.rank = 2
    elif attacker.rank < 1 and attacker.experience >= base * 2:
        attacker.rank = 1


# ---- Special powers (Part 15) -------------------------------------------------

func _player_owns_building(player_id: int, template_id: StringName) -> bool:
    if template_id == &"":
        return false
    for e in entities:
        if e.active and e.owner_player == player_id and e.template != null \
                and e.template.id == template_id:
            return true
    return false


func _charge_special_powers() -> void:
    for i in players.size():
        var p: Player = players[i]
        if p == null:
            continue
        for power_id in SpecialPowers.available_for(p):
            var def: Dictionary = SpecialPowers.get_power(power_id)
            if def.is_empty():
                continue
            if not _player_owns_building(p.id, def.get("required_building", &"")):
                continue
            var full: int = int(def.get("charge_ticks", 1800))
            var cur: int = int(p.power_charges.get(power_id, 0))
            if cur < full:
                p.power_charges[power_id] = mini(full, cur + POWER_CHARGE_INTERVAL)


func _execute_use_power(cmd: Dictionary) -> void:
    var player_id: int = int(cmd.get("player_id", 0))
    var power_id: StringName = StringName(String(cmd.get("power_id", "")))
    var p: Player = get_player(player_id)
    if p == null or power_id == &"":
        return
    var def: Dictionary = SpecialPowers.get_power(power_id)
    if def.is_empty():
        return
    if not SpecialPowers.available_for(p).has(power_id):
        return
    var full: int = int(def.get("charge_ticks", 1800))
    if int(p.power_charges.get(power_id, 0)) < full:
        return
    if not _player_owns_building(player_id, def.get("required_building", &"")):
        return
    p.power_charges[power_id] = 0
    var tx: int = int(cmd.get("target_x", 0))
    var ty: int = int(cmd.get("target_y", 0))
    match String(def.get("effect", "")):
        "barrage":
            var offsets: Array = [[0, 0], [2, 1], [-1, 2], [1, -2], [-2, -1], [2, -2], [-2, 2]]
            var shells: int = mini(int(def.get("shells", 7)), offsets.size())
            for i in shells:
                spawn_projectile({
                    "impact_tick": tick_count + 10 + i * 5,
                    "x": tx + Fx.from_int(int(offsets[i][0])),
                    "y": ty + Fx.from_int(int(offsets[i][1])),
                    "target_id": -1,
                    "source_id": -1,
                    "source_x": tx + Fx.from_int(int(offsets[i][0])),
                    "source_y": ty + Fx.from_int(int(offsets[i][1])),
                    "launch_tick": tick_count,
                    "damage": int(def.get("damage", 150)),
                    "damage_type": DamageType.EXPLOSION,
                    "splash_radius_cells": int(def.get("splash_cells", 3)),
                    "spread_factor": 8,
                    "targets_air": false,
                    "targets_ground": true,
                    "attacker_player": player_id,
                    "rank_bonus": Fx.ONE,
                })
        "scan":
            if vision != null:
                vision.reveal_circle(player_id, tx >> 16, ty >> 16, int(def.get("reveal_radius", 14)), tick_count)
        "paradrop":
            var drop_offsets: Array = [[0, 0], [1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1]]
            var troopers: int = mini(int(def.get("count", 5)), drop_offsets.size())
            var trooper_tmpl: UnitTemplate = Templates.get_template(&"rifleman")
            if trooper_tmpl != null:
                for i in troopers:
                    var dcx: int = (tx >> 16) + int(drop_offsets[i][0])
                    var dcy: int = (ty >> 16) + int(drop_offsets[i][1])
                    if path_grid != null:
                        var landing: Array = path_grid.nearest_passable_cell(dcx, dcy, 4)
                        if landing.is_empty():
                            continue
                        dcx = landing[0]
                        dcy = landing[1]
                    spawn(trooper_tmpl, MapData.cell_to_fx(dcx), MapData.cell_to_fx(dcy), player_id)
        "shield":
            var shield_radius_fx: int = Fx.from_int(int(def.get("radius_cells", 6)))
            var shield_until: int = tick_count + int(def.get("duration_ticks", 450))
            for e_sh in entities:
                if not e_sh.active or e_sh.owner_player != player_id or e_sh.template == null:
                    continue
                if e_sh.template.id == &"resource_field":
                    continue
                var sdx: int = e_sh.pos_x - tx
                var sdy: int = e_sh.pos_y - ty
                if sdx < 0: sdx = -sdx
                if sdy < 0: sdy = -sdy
                if sdx <= shield_radius_fx and sdy <= shield_radius_fx:
                    e_sh.shield_until_tick = shield_until
        "orbital":
            frame_events.append({
                "type": EVENT_SUPERWEAPON,
                "x": tx, "y": ty,
                "player": player_id,
            })
            spawn_projectile({
                "impact_tick": tick_count + 30,
                "x": tx, "y": ty,
                "target_id": -1, "source_id": -1,
                "source_x": tx, "source_y": ty - Fx.from_int(10),
                "launch_tick": tick_count,
                "damage": int(def.get("damage", 350)),
                "damage_type": DamageType.EXPLOSION,
                "splash_radius_cells": int(def.get("splash_cells", 4)),
                "spread_factor": 9,
                "targets_air": false,
                "targets_ground": true,
                "attacker_player": player_id,
                "rank_bonus": Fx.ONE,
            })
            var ring_offsets: Array = [[2, 0], [-2, 0], [0, 2], [0, -2]]
            for i in ring_offsets.size():
                spawn_projectile({
                    "impact_tick": tick_count + 36 + i * 3,
                    "x": tx + Fx.from_int(int(ring_offsets[i][0])),
                    "y": ty + Fx.from_int(int(ring_offsets[i][1])),
                    "target_id": -1, "source_id": -1,
                    "source_x": tx, "source_y": ty - Fx.from_int(10),
                    "launch_tick": tick_count,
                    "damage": 150,
                    "damage_type": DamageType.EXPLOSION,
                    "splash_radius_cells": 2,
                    "spread_factor": 8,
                    "targets_air": false,
                    "targets_ground": true,
                    "attacker_player": player_id,
                    "rank_bonus": Fx.ONE,
                })
        "airstrike":
            var run_offsets: Array = [[-3, 0], [-1, 0], [1, 0], [3, 0]]
            var bombs: int = mini(int(def.get("shells", 4)), run_offsets.size())
            for i in bombs:
                spawn_projectile({
                    "impact_tick": tick_count + 20 + i * 4,
                    "x": tx + Fx.from_int(int(run_offsets[i][0])),
                    "y": ty + Fx.from_int(int(run_offsets[i][1])),
                    "target_id": -1,
                    "source_id": -1,
                    "source_x": tx + Fx.from_int(int(run_offsets[i][0]) - 6),
                    "source_y": ty + Fx.from_int(int(run_offsets[i][1])),
                    "launch_tick": tick_count,
                    "damage": int(def.get("damage", 90)),
                    "damage_type": DamageType.FLAME,
                    "splash_radius_cells": int(def.get("splash_cells", 2)),
                    "spread_factor": 8,
                    "targets_air": false,
                    "targets_ground": true,
                    "attacker_player": player_id,
                    "rank_bonus": Fx.ONE,
                })


# ---- Crates (Part 15) -----------------------------------------------------------

func _process_crates() -> void:
    for crate in entities:
        if not crate.active or crate.template == null or crate.template.id != &"crate":
            continue
        var collector: Entity = null
        var best_dsq: int = 0
        for e in entities:
            if not e.active or e.template == null or e.owner_player <= 0:
                continue
            if String(e.template.id).begins_with("building_"):
                continue
            if e.template.id == &"resource_field" or e.template.id == &"crate":
                continue
            if e.template.is_aircraft or e.template.locomotor_speed_fx <= 0:
                continue
            var dx: int = e.pos_x - crate.pos_x
            var dy: int = e.pos_y - crate.pos_y
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            if dx > CRATE_PICKUP_RANGE_FX or dy > CRATE_PICKUP_RANGE_FX:
                continue
            var dsq: int = dx * dx + dy * dy
            if collector == null or dsq < best_dsq:
                collector = e
                best_dsq = dsq
        if collector == null:
            continue
        _grant_crate_reward(crate, collector)
        crate.active = false


# Reward selection is deterministic: it cycles by the crate's entity id.
func _grant_crate_reward(crate: Entity, collector: Entity) -> void:
    var p: Player = get_player(collector.owner_player)
    match crate.id % 5:
        0:
            if p != null:
                p.credits += CRATE_CREDITS_REWARD
        1:
            if collector.template != null:
                collector.health = collector.template.max_health
        2:
            var base: int = 200
            if collector.template != null and collector.template.cost > 0:
                base = collector.template.cost
            collector.experience += base * 2
            if collector.rank < 2:
                collector.rank += 1
        3:
            if vision != null:
                vision.reveal_circle(collector.owner_player,
                    collector.pos_x >> 16, collector.pos_y >> 16, 10, tick_count)
            elif p != null:
                p.credits += CRATE_CREDITS_REWARD
        4:
            var reinf: UnitTemplate = Templates.get_template(&"rifleman")
            if reinf != null:
                spawn(reinf, crate.pos_x + Fx.HALF, crate.pos_y + Fx.HALF, collector.owner_player)


# Timed crate respawning: keep a few crates on the map while the option is on,
# placed at deterministic passable cells drawn from the sim RNG.
func _respawn_crate() -> void:
    var active_crates: int = 0
    for e in entities:
        if e.active and e.template != null and e.template.id == &"crate":
            active_crates += 1
    if active_crates >= CRATE_RESPAWN_CAP:
        return
    var crate_tmpl: UnitTemplate = Templates.get_template(&"crate")
    if crate_tmpl == null:
        return
    for _attempt in 12:
        var cx: int = rng.next_int(4, map_data.width - 4)
        var cy: int = rng.next_int(4, map_data.height - 4)
        if not map_data.is_passable(cx, cy):
            continue
        if path_grid != null and not path_grid.is_passable_cell(cx, cy):
            continue
        spawn(crate_tmpl, MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), 0)
        return


func _execute_queue_upgrade(cmd: Dictionary) -> void:
    var building_id: int = int(cmd.get("building_id", -1))
    var upgrade_id: StringName = cmd.get("upgrade_id", &"")
    if building_id < 0 or upgrade_id == &"":
        return
    var b: Entity = find_entity(building_id)
    if b == null or not b.active:
        return
    for m in b.all_modules:
        if m is ResearchUpdate:
            m.queue_upgrade(self, b.owner_player, upgrade_id)
            return


func _execute_research(cmd: Dictionary) -> void:
    var player_id: int = int(cmd.get("player_id", 0))
    var p: Player = get_player(player_id)
    if p == null:
        return
    if p.tech_level < 3:
        p.tech_level += 1


func _execute_give_credits(cmd: Dictionary) -> void:
    var player_id: int = int(cmd.get("player_id", 0))
    var amount: int = int(cmd.get("amount", 0))
    var p: Player = get_player(player_id)
    if p == null:
        return
    p.credits += amount


func _recompute_power() -> void:
    for p in players:
        if p == null:
            continue
        p.power_generated = 0
        p.power_drain = 0
        p.credit_capacity = 0
    for e in entities:
        if not e.active or e.template == null:
            continue
        var p2: Player = get_player(e.owner_player)
        if p2 == null:
            continue
        p2.power_generated += int(e.template.power_generated)
        p2.power_drain += int(e.template.power_drain)
        p2.credit_capacity += int(e.template.storage_capacity)


# Classic C&C defeat rule: a registered player is alive while they still own at
# least one structure. Victory is only evaluated once any registered player has
# a structure at all (so unit-only scenarios never declare a result).
# Team play: when every surviving player is mutually allied, the team wins
# together and the lowest surviving player id is reported as the winner.
func _check_victory() -> void:
    var alive_players: Array = []
    var any_buildings: bool = false
    for i in players.size():
        var p: Player = players[i]
        if p == null:
            continue
        var has_building: bool = false
        for e in entities:
            if not e.active or e.owner_player != p.id or e.template == null:
                continue
            if e.template.garrison_capacity > 0:
                continue   # captured civilian garrisons do not keep a player alive
            if String(e.template.id).begins_with("building_"):
                has_building = true
                break
        if has_building:
            any_buildings = true
            alive_players.append(p.id)
    if not any_buildings:
        return
    if alive_players.is_empty():
        winner_player = -1
        return
    alive_players.sort()
    var all_allied: bool = true
    for i2 in alive_players.size():
        for j in range(i2 + 1, alive_players.size()):
            if not is_ally(int(alive_players[i2]), int(alive_players[j])):
                all_allied = false
                break
        if not all_allied:
            break
    if all_allied:
        winner_player = int(alive_players[0])


func _make_snapshot() -> Snapshot:
    var arr: Array[Dictionary] = []
    for e in entities:
        arr.append({
            "id": e.id,
            "pos_x": e.pos_x,
            "pos_y": e.pos_y,
            "facing16": e.facing16,
            "health": e.health,
            "rank": e.rank,
            "alive": e.active,
        })
    return Snapshot.new(tick_count, arr)