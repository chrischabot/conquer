# AIPlayer — the skirmish AI opponent (Part 12).
#
# One AIPlayer per AI-controlled faction, owned by the SimulationServer and
# ticked every `decision_interval` ticks inside the deterministic sim. It reads
# only sim state, uses no RNG, and acts through the same module methods and
# issue_group_order path the human player's commands use, so AI matches are
# bit-for-bit reproducible and lockstep-safe.
#
# Strategy content (build list, unit mixes, upgrade order, pacing modifiers) is
# data: an AIPersonality from sim/ai/ai_personalities.gd. Difficulty pacing is
# data: AIDifficulty. The managers below only contain the rules.
#
# Managers (rule-based, classic C&C / SAGE structure):
#   construction : build-list driven Construction Yard usage + spiral placement
#   economy      : harvesters per refinery (difficulty)
#   production   : keeps factories' queues topped up from composition rotations
#   tech/upgrade : tech tier bumps + Research Centre upgrades (Normal/Hard)
#   scouting     : under fog, send a cheap unit along a deterministic route
#                  (spawn points, centre, quadrants) until targets are known
#   defense      : enemy strength near the base -> idle defenders intercept
#   attack       : idle combat units >= wave size -> AISquad attacks a target
#                  scored from the threat map (near, weakly defended, and —
#                  under fog — explored structures only)

class_name AIPlayer
extends RefCounted

const POWER_SURPLUS_FLOOR: int = 20
const DEFEND_TRIGGER_STRENGTH: int = 300
const PLACEMENT_MIN_RING: int = 3
const PLACEMENT_MAX_RING: int = 14

var player_id: int = 0
var difficulty: int = 1
var p: Dictionary = {}
var personality: AIPersonality = null
var personality_id: StringName = &"balanced"

var threat: ThreatMap = ThreatMap.new()
var squads: Array = []
var next_attack_tick: int = 0
var barracks_rotation: int = 0
var vehicle_rotation: int = 0
var air_rotation: int = 0
var naval_rotation: int = 0
var upgrade_index: int = 0

# Scouting state (only used when the sim has a VisionSystem).
var scout_id: int = -1
var scout_point_index: int = 0

# Counter-composition: enemy force counts the AI can see,
# refreshed at the start of every decision pass.
var threat_air: int = 0
var threat_armor: int = 0
var threat_infantry: int = 0

# Expansion: the resource field the AI is expanding toward.
var expansion_field_id: int = -1


func _init(id_in: int = 0, difficulty_in: int = 1, personality_id_in: StringName = &"balanced") -> void:
    player_id = id_in
    difficulty = difficulty_in
    personality_id = personality_id_in
    p = AIDifficulty.params(difficulty_in)
    personality = AIPersonalities.get_personality(personality_id_in)
    # Personality pacing modifiers on top of the difficulty preset.
    var wave: int = int(p.get("attack_wave_size", 9)) + personality.attack_wave_size_bonus
    if wave < 4:
        wave = 4
    p["attack_wave_size"] = wave
    p["attack_cooldown_ticks"] = (int(p.get("attack_cooldown_ticks", 1800)) * personality.attack_cooldown_scale_fx) >> 16
    p["defend_radius_cells"] = int(p.get("defend_radius_cells", 22)) + personality.defend_radius_bonus_cells


# True on the ticks this AI takes a decision pass (staggered by player id so
# multiple AIs do not all think on the same tick).
func should_act(tick_count: int) -> bool:
    var interval: int = int(p.get("decision_interval", 45))
    if interval < 1:
        interval = 1
    return ((tick_count + player_id * 7) % interval) == 0


# ---- State serialization (Part 16) -------------------------------------------------

func export_state() -> Dictionary:
    var squads_out: Array = []
    for s in squads:
        squads_out.append({
            "member_ids": s.member_ids.duplicate(),
            "initial_count": s.initial_count,
            "target_x": s.target_x,
            "target_y": s.target_y,
            "retreat_x": s.retreat_x,
            "retreat_y": s.retreat_y,
            "has_retreat_point": s.has_retreat_point,
            "state": s.state,
        })
    return {
        "player_id": player_id,
        "difficulty": difficulty,
        "personality_id": String(personality_id),
        "next_attack_tick": next_attack_tick,
        "barracks_rotation": barracks_rotation,
        "vehicle_rotation": vehicle_rotation,
        "air_rotation": air_rotation,
        "naval_rotation": naval_rotation,
        "upgrade_index": upgrade_index,
        "scout_id": scout_id,
        "scout_point_index": scout_point_index,
        "expansion_field_id": expansion_field_id,
        "squads": squads_out,
    }


func import_state(data: Dictionary) -> void:
    next_attack_tick = int(data.get("next_attack_tick", 0))
    barracks_rotation = int(data.get("barracks_rotation", 0))
    vehicle_rotation = int(data.get("vehicle_rotation", 0))
    air_rotation = int(data.get("air_rotation", 0))
    naval_rotation = int(data.get("naval_rotation", 0))
    upgrade_index = int(data.get("upgrade_index", 0))
    scout_id = int(data.get("scout_id", -1))
    scout_point_index = int(data.get("scout_point_index", 0))
    expansion_field_id = int(data.get("expansion_field_id", -1))
    squads.clear()
    for sd in data.get("squads", []):
        if not (sd is Dictionary):
            continue
        var s := AISquad.new()
        s.member_ids = []
        for id in sd.get("member_ids", []):
            s.member_ids.append(int(id))
        s.initial_count = int(sd.get("initial_count", s.member_ids.size()))
        s.target_x = int(sd.get("target_x", 0))
        s.target_y = int(sd.get("target_y", 0))
        s.retreat_x = int(sd.get("retreat_x", 0))
        s.retreat_y = int(sd.get("retreat_y", 0))
        s.has_retreat_point = bool(sd.get("has_retreat_point", false))
        s.state = int(sd.get("state", AISquad.STATE_ATTACKING))
        squads.append(s)


func tick(sim) -> void:
    var player = sim.get_player(player_id)
    if player == null:
        return
    threat.rebuild(sim, player_id)
    _assess_enemy_composition(sim)
    _manage_construction(sim, player)
    _manage_economy(sim, player)
    _manage_production(sim, player)
    _manage_navy(sim, player)
    _manage_garrisons(sim)
    _manage_tech(sim, player)
    _manage_expansion(sim, player)
    _manage_scouting(sim)
    _manage_defense(sim)
    _manage_attack(sim, player)


# Count the enemy units this AI can currently see (or all of them when the
# scenario has no fog), split into air / armoured vehicles / infantry.
func _assess_enemy_composition(sim) -> void:
    threat_air = 0
    threat_armor = 0
    threat_infantry = 0
    for e in sim.entities:
        if not e.active or e.template == null:
            continue
        if e.owner_player <= 0 or e.owner_player == player_id:
            continue
        if sim.is_ally(player_id, e.owner_player):
            continue
        if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
            continue
        if sim.vision != null and not sim.vision.is_visible(player_id, e.pos_x >> 16, e.pos_y >> 16):
            continue
        if e.template.is_aircraft:
            threat_air += 1
        elif e.template.armor_class == ArmorClass.HEAVY:
            threat_armor += 1
        elif e.template.armor_class == ArmorClass.INFANTRY:
            threat_infantry += 1


# ============================================================================
# Construction
# ============================================================================

func _manage_construction(sim, player) -> void:
    var yard: Entity = null
    var cu: ConstructionUpdate = null
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        if e.template.id != &"building_hq":
            continue
        for m in e.all_modules:
            if m is ConstructionUpdate:
                yard = e
                cu = m
                break
        if cu != null:
            break
    if cu == null:
        return

    # A finished structure waits for placement: find a spot near the base.
    if cu.ready_type != &"":
        _place_ready(sim, yard, cu)
        return
    if cu.current_type != &"":
        return

    var choice: StringName = _choose_structure(sim, player)
    if choice != &"":
        cu.queue_building(sim, player_id, choice)


func _choose_structure(sim, player) -> StringName:
    var counts: Dictionary = _count_buildings(sim)
    var reserve: int = int(p.get("credit_reserve", 400))

    # Power emergency overrides the build list.
    if player.power_surplus() < POWER_SURPLUS_FLOOR:
        var pp: UnitTemplate = Templates.get_template(&"building_power_plant")
        if pp != null and player.credits >= pp.cost:
            return &"building_power_plant"
        return &""

    for entry in personality.build_list:
        var bid: StringName = entry[0]
        var desired: int = int(entry[1])
        var min_tech: int = int(entry[2])
        if player.tech_level < min_tech:
            continue
        if int(counts.get(bid, 0)) >= desired:
            continue
        var bt: UnitTemplate = Templates.get_template(bid)
        if bt == null or bt.tech_level_required > player.tech_level:
            continue
        if player.credits < bt.cost + reserve:
            return &""    # save up for this entry rather than skipping ahead
        return bid
    return &""


func _place_ready(sim, yard: Entity, cu: ConstructionUpdate) -> void:
    var bt: UnitTemplate = Templates.get_template(cu.ready_type)
    if bt == null:
        cu.ready_type = &""
        return
    var size: int = bt.footprint if bt.footprint > 0 else 2
    var base_cx: int = yard.pos_x >> 16
    var base_cy: int = yard.pos_y >> 16
    # Deterministic ring search outward from the yard, stepping 2 cells.
    for r in range(PLACEMENT_MIN_RING, PLACEMENT_MAX_RING + 1):
        var dy: int = -r
        while dy <= r:
            var dx: int = -r
            while dx <= r:
                if dx == -r or dx == r or dy == -r or dy == r:
                    var cx: int = base_cx + dx - size / 2
                    var cy: int = base_cy + dy - size / 2
                    if sim.try_place_ready_building(yard, cu, cx, cy):
                        return
                dx += 2
            dy += 2
    # No legal spot this pass; retry on a later decision tick.


# ============================================================================
# Economy
# ============================================================================

func _manage_economy(sim, player) -> void:
    var refineries: int = 0
    var harvesters: int = 0
    var war_factory_module: ProductionUpdate = null
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        if e.template.id == &"building_refinery":
            refineries += 1
        elif e.template.id == &"harvester":
            harvesters += 1
        elif e.template.id == &"building_war_factory" and war_factory_module == null:
            for m in e.all_modules:
                if m is ProductionUpdate:
                    war_factory_module = m
    if refineries == 0 or war_factory_module == null:
        return
    var desired: int = refineries * int(p.get("harvesters_per_refinery", 1))
    var queued: int = 0
    for q in war_factory_module.queue:
        if q.get("unit_type", &"") == &"harvester":
            queued += 1
    if harvesters + queued >= desired:
        return
    var ht: UnitTemplate = Templates.get_template(&"harvester")
    if ht != null and player.credits >= ht.cost + int(p.get("credit_reserve", 400)):
        war_factory_module.queue_unit(sim, player_id, &"harvester")


# ============================================================================
# Production
# ============================================================================

func _manage_production(sim, player) -> void:
    if _count_combat_units(sim) >= int(p.get("max_army", 16)):
        return
    var depth: int = int(p.get("factory_queue_depth", 2))
    var reserve: int = int(p.get("credit_reserve", 400))
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        var tid: StringName = e.template.id
        if tid != &"building_barracks" and tid != &"building_war_factory" and tid != &"building_airfield":
            continue
        var pm: ProductionUpdate = null
        for m in e.all_modules:
            if m is ProductionUpdate:
                pm = m
        if pm == null or pm.queue.size() >= depth:
            continue
        var pick: StringName = _next_unit_for(tid, player)
        if pick == &"":
            continue
        var ut: UnitTemplate = Templates.get_template(pick)
        if ut == null or player.credits < ut.cost + reserve:
            continue
        pm.queue_unit(sim, player_id, pick)


func _next_unit_for(factory_id: StringName, player) -> StringName:
    # Counter-composition overrides (only when the threat is pronounced and
    # the counter is unlocked for this player).
    var counter: StringName = _counter_pick(factory_id, player)
    if counter != &"":
        return counter
    var mix: Array = []
    var rotation: int = 0
    match factory_id:
        &"building_barracks":
            mix = personality.barracks_mix
            rotation = barracks_rotation
        &"building_war_factory":
            mix = personality.factory_mix
            rotation = vehicle_rotation
        &"building_airfield":
            mix = personality.air_mix
            rotation = air_rotation
    if mix.is_empty():
        return &""
    for attempt in mix.size():
        var idx: int = (rotation + attempt) % mix.size()
        var pick: StringName = mix[idx]
        var ut: UnitTemplate = Templates.get_template(pick)
        if ut != null and ut.tech_level_required <= player.tech_level:
            var next_rot: int = (idx + 1) % mix.size()
            match factory_id:
                &"building_barracks":
                    barracks_rotation = next_rot
                &"building_war_factory":
                    vehicle_rotation = next_rot
                &"building_airfield":
                    air_rotation = next_rot
            return pick
    return &""


# A counter pick for the current enemy composition, or &"" to use the normal
# rotation. Air threats favour AA infantry and fighters; massed armour favours
# armour-piercing platforms; massed infantry favours rapid-fire units.
func _counter_pick(factory_id: StringName, player) -> StringName:
    var pick: StringName = &""
    if threat_air >= 3:
        match factory_id:
            &"building_barracks":
                pick = &"rocket_soldier"
            &"building_airfield":
                pick = &"fighter"
    elif threat_armor >= 4:
        match factory_id:
            &"building_barracks":
                pick = &"rocket_soldier"
            &"building_war_factory":
                pick = &"heavy_tank"
            &"building_airfield":
                pick = &"fighter"
    elif threat_infantry >= 8:
        match factory_id:
            &"building_barracks":
                pick = &"rifleman"
            &"building_war_factory":
                pick = &"scout_buggy"
            &"building_airfield":
                pick = &"attack_helo"
    if pick == &"":
        return &""
    var ut: UnitTemplate = Templates.get_template(pick)
    if ut == null or ut.tech_level_required > player.tech_level:
        return &""
    if not Factions.can_build_unit(player, pick):
        return &""
    return pick


# ============================================================================
# Tech & upgrades
# ============================================================================

func _manage_tech(sim, player) -> void:
    var max_tech: int = int(p.get("max_tech", 3))
    if player.tech_level < 2 and max_tech >= 2 and sim.tick_count > 900 and player.credits > 800:
        player.tech_level = 2
    elif player.tech_level < 3 and max_tech >= 3 and player.credits > 2500 \
            and _count_of(sim, &"building_research") > 0:
        player.tech_level = 3

    if not bool(p.get("use_upgrades", false)):
        return
    if upgrade_index >= personality.upgrade_order.size():
        return
    if player.credits < 3000:
        return
    var research_module: ResearchUpdate = null
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        if e.template.id != &"building_research":
            continue
        for m in e.all_modules:
            if m is ResearchUpdate:
                research_module = m
                break
        if research_module != null:
            break
    if research_module == null:
        return
    if research_module.queue_upgrade(sim, player_id, personality.upgrade_order[upgrade_index]):
        upgrade_index += 1


# ============================================================================
# Expansion via MCV
# ============================================================================

const EXPANSION_MIN_CREDITS: int = 2500
const EXPANSION_FIELD_MIN_CREDITS: int = 800
const EXPANSION_MIN_DISTANCE_CELLS: int = 12
const EXPANSION_DEPLOY_RANGE_CELLS: int = 6

func _manage_expansion(sim, player) -> void:
    var mcv_tmpl: UnitTemplate = Templates.get_template(&"mcv")
    if mcv_tmpl == null:
        return
    # Already own an MCV? Drive it to the expansion site and deploy.
    var mcv: Entity = null
    for e in sim.entities:
        if e.active and e.owner_player == player_id and e.template != null and e.template.id == &"mcv":
            mcv = e
            break
    if mcv != null:
        var field: Entity = _expansion_target(sim)
        if field == null:
            return
        var dx: int = ((field.pos_x - mcv.pos_x) >> 16)
        var dy: int = ((field.pos_y - mcv.pos_y) >> 16)
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        var dist: int = dx if dx > dy else dy
        if dist <= EXPANSION_DEPLOY_RANGE_CELLS:
            sim._execute_deploy_mcv({"entity_id": mcv.id})
            expansion_field_id = -1
            return
        if mcv.order_type == Entity.ORDER_NONE and not mcv.has_target:
            sim.issue_group_order([mcv.id], field.pos_x, field.pos_y, Entity.ORDER_MOVE, false)
        return
    # No MCV yet: queue one when rich enough and the tech allows it.
    if player.credits < EXPANSION_MIN_CREDITS + mcv_tmpl.cost or player.tech_level < mcv_tmpl.tech_level_required:
        return
    for e2 in sim.entities:
        if not e2.active or e2.owner_player != player_id or e2.template == null:
            continue
        if e2.template.id != &"building_war_factory":
            continue
        for m in e2.all_modules:
            if m is ProductionUpdate:
                for q in m.queue:
                    if q.get("unit_type", &"") == &"mcv":
                        return
                m.queue_unit(sim, player_id, &"mcv")
                return


# The closest resource field still worth working that is far from every own
# structure (an unclaimed expansion site). Ties broken by lowest entity id.
func _expansion_target(sim) -> Entity:
    if expansion_field_id >= 0:
        var existing: Entity = sim.find_entity(expansion_field_id)
        if existing != null and existing.active \
                and int(sim.resource_fields.get(existing.id, 0)) > EXPANSION_FIELD_MIN_CREDITS:
            return existing
        expansion_field_id = -1
    var base: Entity = _primary_base(sim)
    if base == null:
        return null
    var best: Entity = null
    var best_dist: int = 0
    for e in sim.entities:
        if not e.active or e.template == null or e.template.id != &"resource_field":
            continue
        if int(sim.resource_fields.get(e.id, 0)) <= EXPANSION_FIELD_MIN_CREDITS:
            continue
        var fx_c: int = e.pos_x >> 16
        var fy_c: int = e.pos_y >> 16
        # Skip fields that already sit near one of our structures.
        var near_own: bool = false
        var min_dist_to_own: int = 1 << 30
        for b in sim.entities:
            if not b.active or b.owner_player != player_id or b.template == null:
                continue
            if not String(b.template.id).begins_with("building_"):
                continue
            var dx: int = (b.pos_x >> 16) - fx_c
            var dy: int = (b.pos_y >> 16) - fy_c
            if dx < 0: dx = -dx
            if dy < 0: dy = -dy
            var d: int = dx if dx > dy else dy
            if d < min_dist_to_own:
                min_dist_to_own = d
            if d < EXPANSION_MIN_DISTANCE_CELLS:
                near_own = true
                break
        if near_own:
            continue
        if best == null or min_dist_to_own < best_dist or (min_dist_to_own == best_dist and e.id < best.id):
            best = e
            best_dist = min_dist_to_own
    if best != null:
        expansion_field_id = best.id
    return best


# ============================================================================
# Scouting (Part 12 v1.1 — only relevant under fog of war)
# ============================================================================

func _manage_scouting(sim) -> void:
    if sim.vision == null:
        return
    # No need to scout while we already know an attack target.
    if _pick_attack_target(sim) != null:
        return

    var scout: Entity = null
    if scout_id >= 0:
        scout = sim.find_entity(scout_id)
        if scout == null or not scout.active or scout.owner_player != player_id:
            scout = null
            scout_id = -1

    if scout == null:
        # Pick the cheapest idle combat unit not already in a squad.
        var best: Entity = null
        for e in sim.entities:
            if not e.active or e.owner_player != player_id:
                continue
            if not _is_combat_unit(e):
                continue
            if e.order_type != Entity.ORDER_NONE:
                continue
            if _in_any_squad(e.id):
                continue
            if best == null or e.template.cost < best.template.cost \
                    or (e.template.cost == best.template.cost and e.id < best.id):
                best = e
        if best == null:
            return
        scout = best
        scout_id = scout.id

    # If the scout has finished its last leg, send it to the next route point.
    if scout.order_type == Entity.ORDER_NONE and not scout.has_target:
        var route: Array = _scout_route(sim)
        if route.is_empty():
            return
        var point: Array = route[scout_point_index % route.size()]
        scout_point_index += 1
        sim.issue_group_order([scout.id], int(point[0]), int(point[1]), Entity.ORDER_MOVE, false)


# Deterministic scouting route: every map spawn point (start locations are
# public lobby information), then the map centre and the four quadrant points.
func _scout_route(sim) -> Array:
    var route: Array = []
    var size_cells: int = 128
    if sim.map_data != null:
        size_cells = sim.map_data.width
        for sp in sim.map_data.spawn_points:
            route.append([MapData.cell_to_fx(int(sp["cx"])), MapData.cell_to_fx(int(sp["cy"]))])
    var quarter: int = size_cells / 4
    var half: int = size_cells / 2
    route.append([MapData.cell_to_fx(half), MapData.cell_to_fx(half)])
    route.append([MapData.cell_to_fx(quarter), MapData.cell_to_fx(quarter)])
    route.append([MapData.cell_to_fx(size_cells - quarter), MapData.cell_to_fx(quarter)])
    route.append([MapData.cell_to_fx(size_cells - quarter), MapData.cell_to_fx(size_cells - quarter)])
    route.append([MapData.cell_to_fx(quarter), MapData.cell_to_fx(size_cells - quarter)])
    return route


# ============================================================================
# Defense
# ============================================================================

func _manage_defense(sim) -> void:
    var base: Entity = _primary_base(sim)
    if base == null:
        return
    var bx: int = base.pos_x >> 16
    var by: int = base.pos_y >> 16
    var radius: int = int(p.get("defend_radius_cells", 22))
    if threat.enemy_strength_near(bx, by, radius) < DEFEND_TRIGGER_STRENGTH:
        return

    # Locate the intruders precisely (mobile armed enemies inside the radius).
    var count: int = 0
    var sum_x: int = 0
    var sum_y: int = 0
    for e in sim.entities:
        if not e.active or e.template == null:
            continue
        if e.owner_player <= 0 or e.owner_player == player_id:
            continue
        if sim.is_ally(player_id, e.owner_player):
            continue
        if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
            continue
        if e.template.primary_weapon == null or e.template.primary_weapon.primary_damage <= 0:
            continue
        var dx: int = (e.pos_x >> 16) - bx
        var dy: int = (e.pos_y >> 16) - by
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        if (dx if dx > dy else dy) <= radius:
            count += 1
            sum_x += e.pos_x
            sum_y += e.pos_y
    if count < 2:
        return

    var defenders: Array = []
    for e2 in sim.entities:
        if not e2.active or e2.owner_player != player_id:
            continue
        if not _is_combat_unit(e2):
            continue
        if e2.order_type != Entity.ORDER_NONE:
            continue
        if _in_any_squad(e2.id):
            continue
        defenders.append(e2.id)
    if defenders.is_empty():
        return
    sim.issue_group_order(defenders, sum_x / count, sum_y / count, Entity.ORDER_ATTACK_MOVE, true)


# ============================================================================
# Attack
# ============================================================================

func _manage_attack(sim, _player) -> void:
    var live: Array = []
    for s in squads:
        s.tick(sim)
        if s.state != AISquad.STATE_DONE:
            live.append(s)
    squads = live

    if sim.tick_count < next_attack_tick:
        return
    var ready_ids: Array = []
    for e in sim.entities:
        if not e.active or e.owner_player != player_id:
            continue
        if not _is_combat_unit(e):
            continue
        if e.order_type != Entity.ORDER_NONE:
            continue
        if _in_any_squad(e.id):
            continue
        if e.id == scout_id:
            continue
        ready_ids.append(e.id)
    if ready_ids.size() < int(p.get("attack_wave_size", 9)):
        return
    var target: Entity = _pick_attack_target(sim)
    if target == null:
        return
    ready_ids.sort()
    # Prefer a TeamType-style template composition when one can be filled.
    var team_ids: Array = _fill_team_template(sim, ready_ids)
    if not team_ids.is_empty():
        ready_ids = team_ids
    var squad := AISquad.new()
    squad.member_ids = ready_ids.duplicate()
    squad.initial_count = ready_ids.size()
    squad.target_x = target.pos_x
    squad.target_y = target.pos_y
    var base: Entity = _primary_base(sim)
    if base != null:
        squad.retreat_x = base.pos_x
        squad.retreat_y = base.pos_y
        squad.has_retreat_point = true
    squads.append(squad)
    sim.issue_group_order(ready_ids, target.pos_x, target.pos_y, Entity.ORDER_ATTACK_MOVE, true)
    next_attack_tick = sim.tick_count + int(p.get("attack_cooldown_ticks", 1800))


func _pick_attack_target(sim) -> Entity:
    var base: Entity = _primary_base(sim)
    var bx: int = 0
    var by: int = 0
    if base != null:
        bx = base.pos_x >> 16
        by = base.pos_y >> 16
    var best: Entity = null
    var best_score: int = 0
    for e in sim.entities:
        if not e.active or e.template == null:
            continue
        if e.owner_player <= 0 or e.owner_player == player_id:
            continue
        if sim.is_ally(player_id, e.owner_player):
            continue
        if not String(e.template.id).begins_with("building_"):
            continue
        var ex: int = e.pos_x >> 16
        var ey: int = e.pos_y >> 16
        # Fog-aware targeting (Part 12 v1.1): only structures the AI has seen.
        if sim.vision != null and not sim.vision.is_explored(player_id, ex, ey):
            continue
        var dx: int = ex - bx
        var dy: int = ey - by
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        var dist_cells: int = dx if dx > dy else dy
        var score: int = dist_cells + threat.enemy_strength_near(ex, ey, 8) / 100
        if best == null or score < best_score or (score == best_score and e.id < best.id):
            best = e
            best_score = score
    return best


# Fill the first attack team template that the ready units can satisfy
# (lowest entity ids first); [] when no template fits.
func _fill_team_template(sim, ready_ids: Array) -> Array:
    if personality == null or personality.attack_team_templates.is_empty():
        return []
    for template in personality.attack_team_templates:
        if not (template is Dictionary):
            continue
        var chosen: Array = []
        var satisfied: bool = true
        for unit_id in template.keys():
            var needed: int = int(template[unit_id])
            var found: int = 0
            for id in ready_ids:
                if chosen.has(id):
                    continue
                var e = sim.find_entity(int(id))
                if e != null and e.active and e.template != null and e.template.id == unit_id:
                    chosen.append(int(id))
                    found += 1
                    if found >= needed:
                        break
            if found < needed:
                satisfied = false
                break
        if satisfied and not chosen.is_empty():
            chosen.sort()
            return chosen
    return []


# ============================================================================
# Navy: only on maps with water near the base
# ============================================================================

const NAVY_WATER_SEARCH_CELLS: int = 14

func _manage_navy(sim, player) -> void:
    if personality == null or personality.naval_mix.is_empty():
        return
    if sim.naval_path_grid == null or sim.map_data == null:
        return
    if int(p.get("max_tech", 2)) < 2 or player.tech_level < 2:
        return
    var base: Entity = _primary_base(sim)
    if base == null or not _water_near(sim, base.pos_x >> 16, base.pos_y >> 16, NAVY_WATER_SEARCH_CELLS):
        return

    # Find an own shipyard (and its production queue).
    var shipyard: Entity = null
    var pm: ProductionUpdate = null
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        if e.template.id != &"building_shipyard":
            continue
        shipyard = e
        for m in e.all_modules:
            if m is ProductionUpdate:
                pm = m
        break

    var reserve: int = int(p.get("credit_reserve", 400))
    if shipyard == null:
        # Queue a Shipyard at the Construction Yard when affordable; the
        # placement ring search handles the water placement rule.
        var sy_tmpl: UnitTemplate = Templates.get_template(&"building_shipyard")
        if sy_tmpl == null or player.credits < sy_tmpl.cost + reserve:
            return
        for e2 in sim.entities:
            if not e2.active or e2.owner_player != player_id or e2.template == null:
                continue
            if e2.template.id != &"building_hq":
                continue
            for m2 in e2.all_modules:
                if m2 is ConstructionUpdate and not m2.is_busy():
                    m2.queue_building(sim, player_id, &"building_shipyard")
                    return
        return

    # Keep a small fleet produced from the personality's naval rotation.
    if pm == null or pm.queue.size() >= int(p.get("factory_queue_depth", 2)):
        return
    var fleet: int = 0
    for e3 in sim.entities:
        if e3.active and e3.owner_player == player_id and e3.template != null and e3.template.is_naval \
                and not String(e3.template.id).begins_with("building_"):
            fleet += 1
    if fleet >= personality.navy_cap:
        return
    var mix: Array = personality.naval_mix
    for attempt in mix.size():
        var idx: int = (naval_rotation + attempt) % mix.size()
        var pick: StringName = mix[idx]
        var ut: UnitTemplate = Templates.get_template(pick)
        if ut == null or ut.tech_level_required > player.tech_level:
            continue
        if player.credits < ut.cost + reserve:
            return
        if pm.queue_unit(sim, player_id, pick):
            naval_rotation = (idx + 1) % mix.size()
        return


# True when any water cell lies within `radius` cells of (cx, cy).
func _water_near(sim, cx: int, cy: int, radius: int) -> bool:
    var step: int = 2
    var y: int = cy - radius
    while y <= cy + radius:
        var x: int = cx - radius
        while x <= cx + radius:
            if sim.map_data.in_bounds(x, y) and sim.map_data.get_terrain(x, y) == MapData.CELL_WATER:
                return true
            x += step
        y += step
    return false


# ============================================================================
# Garrisons: claim a nearby neutral outpost with idle riflemen
# ============================================================================

const GARRISON_SEARCH_CELLS: int = 28
const GARRISON_SQUAD_SIZE: int = 2

func _manage_garrisons(sim) -> void:
    var base: Entity = _primary_base(sim)
    if base == null:
        return
    var bx: int = base.pos_x >> 16
    var by: int = base.pos_y >> 16
    # The nearest unclaimed outpost within reach.
    var outpost: Entity = null
    var outpost_module = null
    var best_dist: int = 1 << 30
    for e in sim.entities:
        if not e.active or e.template == null or e.template.garrison_capacity <= 0:
            continue
        if e.owner_player != 0:
            continue
        var dx: int = (e.pos_x >> 16) - bx
        var dy: int = (e.pos_y >> 16) - by
        if dx < 0: dx = -dx
        if dy < 0: dy = -dy
        var d: int = dx if dx > dy else dy
        if d > GARRISON_SEARCH_CELLS:
            continue
        if d < best_dist or (d == best_dist and (outpost == null or e.id < outpost.id)):
            for m in e.all_modules:
                if m is GarrisonUpdate:
                    outpost = e
                    outpost_module = m
                    best_dist = d
                    break
    if outpost == null or outpost_module == null:
        return
    if not outpost_module.occupants.is_empty() or not outpost_module.boarding_ids.is_empty():
        return
    # Idle riflemen not already committed to a squad.
    var squad_ids: Array = []
    for e2 in sim.entities:
        if not e2.active or e2.owner_player != player_id or e2.template == null:
            continue
        if e2.template.id != &"rifleman":
            continue
        if e2.order_type != Entity.ORDER_NONE or e2.has_target:
            continue
        if _in_any_squad(e2.id) or e2.id == scout_id:
            continue
        squad_ids.append(e2.id)
        if squad_ids.size() >= GARRISON_SQUAD_SIZE:
            break
    if squad_ids.size() < GARRISON_SQUAD_SIZE:
        return
    squad_ids.sort()
    outpost_module.request_garrison(sim, outpost, squad_ids)


# ============================================================================
# Helpers
# ============================================================================

func _is_combat_unit(e: Entity) -> bool:
    if e.template == null:
        return false
    if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
        return false
    if e.template.id == &"harvester":
        return false
    return e.template.primary_weapon != null and e.template.primary_weapon.primary_damage > 0


func _in_any_squad(entity_id: int) -> bool:
    for s in squads:
        if s.has_member(entity_id):
            return true
    return false


func _count_combat_units(sim) -> int:
    var n: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == player_id and _is_combat_unit(e):
            n += 1
    return n


func _count_buildings(sim) -> Dictionary:
    var counts: Dictionary = {}
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        var tid: StringName = e.template.id
        if String(tid).begins_with("building_"):
            counts[tid] = int(counts.get(tid, 0)) + 1
    return counts


func _count_of(sim, type_id: StringName) -> int:
    var n: int = 0
    for e in sim.entities:
        if e.active and e.owner_player == player_id and e.template != null and e.template.id == type_id:
            n += 1
    return n


# The HQ if it still stands, otherwise any own structure (defense/attack anchor).
func _primary_base(sim) -> Entity:
    var fallback: Entity = null
    for e in sim.entities:
        if not e.active or e.owner_player != player_id or e.template == null:
            continue
        if e.template.id == &"building_hq":
            return e
        if fallback == null and String(e.template.id).begins_with("building_"):
            fallback = e
    return fallback