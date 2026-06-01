# Campaign — the scripted mission registry and mission setup (Part 14).
#
# Six missions form the campaign. Each mission is a MissionDef
# (fixed map, briefing, starting forces) plus a rule set built from the
# generated map's spawn points. Campaign.setup_mission() is the single entry
# point that turns a fresh SimulationServer + generated MapData into a playable
# scripted mission; the demo and the headless tests share it.

class_name Campaign
extends RefCounted

static var _registry: Dictionary = {}
static var _order: Array = []
static var _initialized: bool = false


# ============================================================================
# Registry API
# ============================================================================

static func get_mission(mission_id: StringName) -> MissionDef:
    _ensure_init()
    return _registry.get(mission_id)


static func all_ids() -> Array:
    _ensure_init()
    return _order.duplicate()


# ============================================================================
# Mission setup (shared by the demo and the tests)
# ============================================================================

static func setup_mission(mission_id: StringName, sim, map: MapData) -> ScriptEngine:
    var def: MissionDef = get_mission(mission_id)
    if def == null or map == null:
        return null

    sim.register_player(1, def.player_credits, "Commander")
    sim.register_player(2, def.enemy_credits, "Enemy")
    sim.victory_rule_enabled = def.use_default_victory
    if def.ai_difficulty >= 0:
        sim.register_ai_player(2, def.ai_difficulty, def.ai_personality)

    var script := ScriptEngine.new()

    # Resource fields from the generated map (same as the skirmish path).
    var field_tmpl: UnitTemplate = Templates.get_template(&"resource_field")
    for f in map.resource_fields:
        var rf: Entity = sim.spawn(field_tmpl,
            MapData.cell_to_fx(int(f["cx"])), MapData.cell_to_fx(int(f["cy"])), 0)
        sim.set_resource_field_credits(rf.id, int(f["credits"]))

    # Starting forces relative to the player / enemy spawn points.
    var sp: Dictionary = map.spawn_points[0]
    var ep: Dictionary = map.spawn_points[1]
    for entry in def.starting_forces:
        var tmpl: UnitTemplate = Templates.get_template(entry.get("template", &""))
        if tmpl == null:
            continue
        var base: Dictionary = ep if bool(entry.get("at_enemy", false)) else sp
        var cx: int = int(base["cx"]) + int(entry.get("dx", 0))
        var cy: int = int(base["cy"]) + int(entry.get("dy", 0))
        var e: Entity = sim.spawn(tmpl,
            MapData.cell_to_fx(cx), MapData.cell_to_fx(cy), int(entry.get("owner", 1)))
        var tag: String = String(entry.get("tag", ""))
        if tag != "":
            if not script.tags.has(tag):
                script.tags[tag] = []
            (script.tags[tag] as Array).append(e.id)

    script.add_rules(_build_rules(mission_id, map))
    sim.attach_mission(script)
    return script


# ============================================================================
# Mission definitions
# ============================================================================

static func _ensure_init() -> void:
    if _initialized:
        return

    # ---- Mission 0 — Boot Camp (tutorial) --------------------------------------
    var m0 := MissionDef.new()
    m0.id = &"m0_bootcamp"
    m0.title = "Mission 0 — Boot Camp"
    m0.briefing = "A training exercise: learn the controls, raise a small squad and clear the practice range."
    m0.map_seed = 40000
    m0.map_biome = &"plains"
    m0.map_cells = MapGenParams.SIZE_SMALL
    m0.player_credits = 3000
    m0.enemy_credits = 0
    m0.ai_difficulty = -1
    m0.starting_forces = [
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 1},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 1},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 1},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 1},
        {"template": &"rifleman", "dx": -1, "dy": 7, "owner": 1},
        {"template": &"rifleman", "dx": 1, "dy": 7, "owner": 1},
        {"template": &"building_power_plant", "dx": 0, "dy": 0, "owner": 2, "tag": "practice", "at_enemy": true},
        {"template": &"building_power_plant", "dx": 4, "dy": 0, "owner": 2, "tag": "practice", "at_enemy": true},
        {"template": &"building_power_plant", "dx": 2, "dy": 4, "owner": 2, "tag": "practice", "at_enemy": true},
    ]
    _register(m0)

    # ---- Mission 1 — Foothold ------------------------------------------------
    var m1 := MissionDef.new()
    m1.id = &"m1_foothold"
    m1.title = "Mission 1 — Foothold"
    m1.briefing = "Establish a forward base, repel the raider attacks and destroy their outpost to secure the region."
    m1.map_seed = 41001
    m1.map_biome = &"plains"
    m1.map_cells = MapGenParams.SIZE_SMALL
    m1.player_credits = 4000
    m1.enemy_credits = 0
    m1.ai_difficulty = -1
    m1.starting_forces = [
        # Player base
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 1},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 1},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 1},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 1},
        {"template": &"rifleman", "dx": -1, "dy": 7, "owner": 1},
        {"template": &"rifleman", "dx": 1, "dy": 7, "owner": 1},
        {"template": &"rifleman", "dx": 3, "dy": 7, "owner": 1},
        {"template": &"light_tank", "dx": -4, "dy": 6, "owner": 1},
        {"template": &"light_tank", "dx": 5, "dy": 6, "owner": 1},
        # Enemy outpost
        {"template": &"building_power_plant", "dx": 0, "dy": 0, "owner": 2, "tag": "outpost", "at_enemy": true},
        {"template": &"building_barracks", "dx": 4, "dy": 0, "owner": 2, "tag": "outpost", "at_enemy": true},
        {"template": &"building_turret_av", "dx": -3, "dy": 3, "owner": 2, "tag": "outpost", "at_enemy": true},
        {"template": &"rifleman", "dx": 1, "dy": 4, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 3, "dy": 4, "owner": 2, "at_enemy": true},
        {"template": &"scout_buggy", "dx": -1, "dy": 5, "owner": 2, "at_enemy": true},
    ]
    _register(m1)

    # ---- Mission 2 — Counterstrike --------------------------------------------
    var m2 := MissionDef.new()
    m2.id = &"m2_counterstrike"
    m2.title = "Mission 2 — Counterstrike"
    m2.briefing = "The enemy coordinates its raids through a hardened sensor array. Fight through the desert and destroy their Research Center."
    m2.map_seed = 42002
    m2.map_biome = &"desert"
    m2.map_cells = MapGenParams.SIZE_SMALL
    m2.player_credits = 5000
    m2.enemy_credits = 5000
    m2.ai_difficulty = AIDifficulty.EASY
    m2.ai_personality = &"turtle"
    m2.starting_forces = [
        # Player base
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 1},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 1},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 1},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 1},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 1},
        {"template": &"light_tank", "dx": -4, "dy": 7, "owner": 1},
        {"template": &"light_tank", "dx": -1, "dy": 7, "owner": 1},
        {"template": &"rocket_soldier", "dx": 1, "dy": 7, "owner": 1},
        {"template": &"rocket_soldier", "dx": 3, "dy": 7, "owner": 1},
        # Enemy base (the Easy AI builds on top of this)
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 2, "at_enemy": true},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_research", "dx": 3, "dy": -5, "owner": 2, "tag": "radar", "at_enemy": true},
        {"template": &"building_turret_av", "dx": -3, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": 4, "dy": 4, "owner": 2, "at_enemy": true},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 1, "dy": 6, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 3, "dy": 6, "owner": 2, "at_enemy": true},
        {"template": &"light_tank", "dx": -2, "dy": 7, "owner": 2, "at_enemy": true},
    ]
    _register(m2)

    # ---- Mission 3 — Hammerfall ------------------------------------------------
    var m3 := MissionDef.new()
    m3.id = &"m3_hammerfall"
    m3.title = "Mission 3 — Hammerfall"
    m3.briefing = "This is the decisive strike. Break the enemy stronghold in the mountains and level their Headquarters."
    m3.map_seed = 43003
    m3.map_biome = &"mountainous"
    m3.map_cells = MapGenParams.SIZE_SMALL
    m3.player_credits = 8000
    m3.enemy_credits = 8000
    m3.ai_difficulty = AIDifficulty.HARD
    m3.ai_personality = &"balanced"
    m3.starting_forces = [
        # Player base
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 1},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 1},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 1},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 1},
        {"template": &"building_airfield", "dx": 8, "dy": 5, "owner": 1},
        {"template": &"building_research", "dx": -8, "dy": 5, "owner": 1},
        {"template": &"building_turret_av", "dx": -7, "dy": -3, "owner": 1},
        {"template": &"building_turret_av", "dx": 7, "dy": -3, "owner": 1},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 1},
        {"template": &"harvester", "dx": 9, "dy": 2, "owner": 1},
        {"template": &"heavy_tank", "dx": -3, "dy": 8, "owner": 1},
        {"template": &"heavy_tank", "dx": 0, "dy": 8, "owner": 1},
        {"template": &"light_tank", "dx": 3, "dy": 8, "owner": 1},
        {"template": &"rocket_soldier", "dx": 5, "dy": 8, "owner": 1},
        {"template": &"rocket_soldier", "dx": 6, "dy": 8, "owner": 1},
        # Enemy stronghold (the Hard AI expands from here)
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 2, "tag": "enemy_hq", "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 2, "at_enemy": true},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": -4, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": 4, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_aa", "dx": 0, "dy": -5, "owner": 2, "at_enemy": true},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 2, "at_enemy": true},
        {"template": &"heavy_tank", "dx": -2, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"light_tank", "dx": 1, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 3, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 4, "dy": 7, "owner": 2, "at_enemy": true},
    ]
    _register(m3)

    # ---- Mission 4 — Tidal Lock (naval) -----------------------------------------
    var m4 := MissionDef.new()
    m4.id = &"m4_tidal"
    m4.title = "Mission 4 — Tidal Lock"
    m4.briefing = "The enemy supplies its war effort through a fortified harbor in the marshes. Build a Shipyard on the open water, take command of the naval escort and level their harbor headquarters."
    m4.map_seed = 44004
    m4.map_biome = &"swamp"
    m4.map_cells = MapGenParams.SIZE_SMALL
    m4.player_credits = 6000
    m4.enemy_credits = 6000
    m4.ai_difficulty = AIDifficulty.NORMAL
    m4.ai_personality = &"turtle"
    m4.starting_forces = [
        # Player base
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 1},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 1},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 1},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 1},
        {"template": &"building_research", "dx": -8, "dy": 5, "owner": 1},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 1},
        {"template": &"light_tank", "dx": -4, "dy": 7, "owner": 1},
        {"template": &"light_tank", "dx": -1, "dy": 7, "owner": 1},
        {"template": &"rocket_soldier", "dx": 1, "dy": 7, "owner": 1},
        {"template": &"rocket_soldier", "dx": 3, "dy": 7, "owner": 1},
        # Enemy harbor
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 2, "tag": "harbor_hq", "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 2, "at_enemy": true},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": -4, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": 4, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_aa", "dx": 0, "dy": -5, "owner": 2, "at_enemy": true},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 2, "at_enemy": true},
        {"template": &"light_tank", "dx": -2, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 1, "dy": 6, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 3, "dy": 6, "owner": 2, "at_enemy": true},
    ]
    _register(m4)

    # ---- Mission 5 — Endgame ------------------------------------------------------
    var m5 := MissionDef.new()
    m5.id = &"m5_endgame"
    m5.title = "Mission 5 — Endgame"
    m5.briefing = "Their last fortress stands on the open plains. Survive the opening offensive, bring your Uplink Center online and erase their command structure for good."
    m5.map_seed = 45005
    m5.map_biome = &"plains"
    m5.map_cells = MapGenParams.SIZE_MEDIUM
    m5.player_credits = 10000
    m5.enemy_credits = 12000
    m5.ai_difficulty = AIDifficulty.BRUTAL
    m5.ai_personality = &"balanced"
    m5.starting_forces = [
        # Player base
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 1},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 1},
        {"template": &"building_adv_power", "dx": -8, "dy": 0, "owner": 1},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 1},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 1},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 1},
        {"template": &"building_airfield", "dx": 8, "dy": 5, "owner": 1},
        {"template": &"building_research", "dx": -8, "dy": 5, "owner": 1},
        {"template": &"building_uplink", "dx": -8, "dy": 9, "owner": 1},
        {"template": &"building_turret_av", "dx": -7, "dy": -3, "owner": 1},
        {"template": &"building_turret_av", "dx": 7, "dy": -3, "owner": 1},
        {"template": &"building_turret_aa", "dx": 0, "dy": -5, "owner": 1},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 1},
        {"template": &"harvester", "dx": 9, "dy": 2, "owner": 1},
        {"template": &"heavy_tank", "dx": -3, "dy": 8, "owner": 1},
        {"template": &"heavy_tank", "dx": 0, "dy": 8, "owner": 1},
        {"template": &"light_tank", "dx": 3, "dy": 8, "owner": 1},
        {"template": &"rocket_soldier", "dx": 5, "dy": 8, "owner": 1},
        {"template": &"rocket_soldier", "dx": 6, "dy": 8, "owner": 1},
        # Enemy fortress
        {"template": &"building_hq", "dx": 0, "dy": 0, "owner": 2, "tag": "fortress", "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_power_plant", "dx": -5, "dy": 3, "owner": 2, "at_enemy": true},
        {"template": &"building_adv_power", "dx": -8, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_refinery", "dx": 5, "dy": 0, "owner": 2, "at_enemy": true},
        {"template": &"building_barracks", "dx": -2, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_war_factory", "dx": 3, "dy": 5, "owner": 2, "at_enemy": true},
        {"template": &"building_research", "dx": 8, "dy": -3, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": -4, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_av", "dx": 4, "dy": -4, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_arty", "dx": 0, "dy": -6, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_aa", "dx": -7, "dy": -2, "owner": 2, "at_enemy": true},
        {"template": &"building_turret_aa", "dx": 7, "dy": -2, "owner": 2, "at_enemy": true},
        {"template": &"harvester", "dx": 7, "dy": 2, "owner": 2, "at_enemy": true},
        {"template": &"harvester", "dx": 9, "dy": 2, "owner": 2, "at_enemy": true},
        {"template": &"heavy_tank", "dx": -2, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"heavy_tank", "dx": 1, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 3, "dy": 7, "owner": 2, "at_enemy": true},
        {"template": &"rifleman", "dx": 4, "dy": 7, "owner": 2, "at_enemy": true},
    ]
    _register(m5)

    _initialized = true


static func _register(def: MissionDef) -> void:
    _registry[def.id] = def
    _order.append(def.id)


# ============================================================================
# Per-mission script rules (built from the generated map)
# ============================================================================

static func _build_rules(mission_id: StringName, map: MapData) -> Array:
    var px: int = int(map.spawn_points[0]["cx"])
    var py: int = int(map.spawn_points[0]["cy"])
    var ex: int = int(map.spawn_points[1]["cx"])
    var ey: int = int(map.spawn_points[1]["cy"])
    var cx: int = map.width / 2
    var cy: int = map.height / 2
    match mission_id:
        &"m0_bootcamp":
            return _rules_bootcamp(px, py, ex, ey)
        &"m1_foothold":
            return _rules_foothold(px, py, ex, ey, cx, cy)
        &"m2_counterstrike":
            return _rules_counterstrike(px, py, ex, ey, cx, cy)
        &"m3_hammerfall":
            return _rules_hammerfall(px, py, ex, ey, cx, cy)
        &"m4_tidal":
            return _rules_tidal(px, py, ex, ey, map)
        &"m5_endgame":
            return _rules_endgame(px, py, ex, ey, cx, cy)
    return []


static func _rules_foothold(px: int, py: int, ex: int, ey: int, cx: int, cy: int) -> Array:
    return [
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "repel", "text": "Repel the raider attacks"},
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "destroy", "text": "Destroy the raider outpost"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Establish your base. Raiders will probe your defenses — hold the line, then take their outpost."},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 1800}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Raider wave inbound from the east!"},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rifleman", "count": 3,
                    "cx": cx, "cy": cy, "owner": 2, "tag": "wave1",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"scout_buggy", "count": 1,
                    "cx": cx + 2, "cy": cy, "owner": 2, "tag": "wave1",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 3600}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "A second, larger wave is moving on your position."},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rifleman", "count": 4,
                    "cx": cx, "cy": cy + 2, "owner": 2, "tag": "wave2",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"scout_buggy", "count": 2,
                    "cx": cx + 2, "cy": cy + 2, "owner": 2, "tag": "wave2",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 5400}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "repel"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "The raids have broken. Now finish their outpost."},
                {"type": ScriptEngine.ACT_GIVE_CREDITS, "player": 1, "amount": 1500},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "outpost"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "destroy"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Outpost destroyed. The region is ours."},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ]


static func _rules_counterstrike(px: int, py: int, ex: int, ey: int, cx: int, cy: int) -> Array:
    return [
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "radar", "text": "Destroy the enemy Research Center"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Their sensor array coordinates every raid in this desert. Find it and burn it down."},
                {"type": ScriptEngine.ACT_REVEAL_AREA, "player": 1, "cx": ex, "cy": ey, "radius": 8},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 2700}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Reinforcements have arrived at your base."},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"light_tank", "count": 2,
                    "cx": px - 3, "cy": py + 9, "owner": 1, "tag": "reinforcements"},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rocket_soldier", "count": 2,
                    "cx": px + 3, "cy": py + 9, "owner": 1, "tag": "reinforcements"},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 5400}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Final reinforcement column inbound."},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"heavy_tank", "count": 2,
                    "cx": px - 3, "cy": py + 9, "owner": 1, "tag": "reinforcements"},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "radar"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "radar"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Sensor array destroyed. Their raids are blind now."},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ]


static func _rules_hammerfall(px: int, py: int, ex: int, ey: int, cx: int, cy: int) -> Array:
    return [
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "hq", "text": "Destroy the enemy Headquarters"},
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "tech", "text": "Optional: reach tech level 3"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "This is the decisive strike. Their stronghold sits in the high passes — bring it down."},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TECH_LEVEL_AT_LEAST, "player": 1, "value": 3}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "tech"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Advanced arsenal unlocked. Command sends a funding bonus."},
                {"type": ScriptEngine.ACT_GIVE_CREDITS, "player": 1, "amount": 2000},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 4500}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Enemy armour is counter-attacking down the valley!"},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"heavy_tank", "count": 2,
                    "cx": cx, "cy": cy, "owner": 2, "tag": "counterattack",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"light_tank", "count": 2,
                    "cx": cx + 2, "cy": cy, "owner": 2, "tag": "counterattack",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "enemy_hq"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "hq"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Their command structure is rubble. The campaign is won."},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ]


# The water cell nearest the map centre (used to spawn naval reinforcements on
# real water). Falls back to the centre cell on a dry map.
static func _nearest_water_cell(map: MapData) -> Array:
    var cx: int = map.width / 2
    var cy: int = map.height / 2
    if map.get_terrain(cx, cy) == MapData.CELL_WATER:
        return [cx, cy]
    for r in range(1, map.width / 2):
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if absi(dx) != r and absi(dy) != r:
                    continue
                var x: int = cx + dx
                var y: int = cy + dy
                if map.in_bounds(x, y) and map.get_terrain(x, y) == MapData.CELL_WATER:
                    return [x, y]
    return [cx, cy]


static func _rules_bootcamp(px: int, py: int, ex: int, ey: int) -> Array:
    return [
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "train", "text": "Train 3 more riflemen at the Barracks"},
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "range", "text": "Destroy the practice targets"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Welcome to Boot Camp. Left-click selects, right-click moves, drag to box-select. Select the Barracks and queue riflemen from the left panel."},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Use the right-edge sidebar to construct buildings, and A + right-click to attack-move your squad."},
                {"type": ScriptEngine.ACT_REVEAL_AREA, "player": 1, "cx": ex, "cy": ey, "radius": 7},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_UNIT_COUNT_AT_LEAST, "player": 1, "template": &"rifleman", "value": 5}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "train"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Squad assembled. Now attack-move onto the practice range to the far side of the map."},
                {"type": ScriptEngine.ACT_GIVE_CREDITS, "player": 1, "amount": 500},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "practice"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "range"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Range cleared. Training complete — you are ready for the front."},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ]


static func _rules_tidal(px: int, py: int, ex: int, ey: int, map: MapData) -> Array:
    var water: Array = _nearest_water_cell(map)
    var wx: int = int(water[0])
    var wy: int = int(water[1])
    return [
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "harbor", "text": "Destroy the enemy harbor Headquarters"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Their harbor controls these marshes. Research tech 2, raise a Shipyard on open water and bring their headquarters down."},
                {"type": ScriptEngine.ACT_REVEAL_AREA, "player": 1, "cx": ex, "cy": ey, "radius": 7},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 2400}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "A naval escort has arrived under your command on the open water."},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"gunboat", "count": 2,
                    "cx": wx, "cy": wy, "owner": 1, "tag": "escort"},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"destroyer", "count": 1,
                    "cx": wx, "cy": wy, "owner": 1, "tag": "escort"},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 6000}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Enemy raiders are pushing out of the harbor toward your base!"},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"light_tank", "count": 2,
                    "cx": ex, "cy": ey + 6, "owner": 2, "tag": "raid",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rocket_soldier", "count": 2,
                    "cx": ex + 2, "cy": ey + 6, "owner": 2, "tag": "raid",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "harbor_hq"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "harbor"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "The harbor has fallen. Their supply line is severed."},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ]


static func _rules_endgame(px: int, py: int, ex: int, ey: int, cx: int, cy: int) -> Array:
    return [
        {
            "conditions": [{"type": ScriptEngine.COND_ALWAYS}],
            "actions": [
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "hold", "text": "Survive the opening offensive"},
                {"type": ScriptEngine.ACT_ADD_OBJECTIVE, "objective": "fortress", "text": "Destroy the fortress Headquarters"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "This is the end of the war. Your Uplink Center is online — the Orbital Strike will be ready in four minutes. Hold the line until then."},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 1500}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "First enemy assault wave inbound!"},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"light_tank", "count": 3,
                    "cx": cx, "cy": cy, "owner": 2, "tag": "assault1",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rifleman", "count": 2,
                    "cx": cx + 2, "cy": cy, "owner": 2, "tag": "assault1",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 3600}],
            "actions": [
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Heavy armour is moving on your position."},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"heavy_tank", "count": 2,
                    "cx": cx, "cy": cy + 2, "owner": 2, "tag": "assault2",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
                {"type": ScriptEngine.ACT_SPAWN_UNITS, "template": &"rocket_soldier", "count": 2,
                    "cx": cx + 2, "cy": cy + 2, "owner": 2, "tag": "assault2",
                    "order": "attack_move", "order_cx": px, "order_cy": py},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_ELAPSED_TICKS, "ticks": 5400}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "hold"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "The offensive has broken against your defenses. Command releases emergency funding — finish them."},
                {"type": ScriptEngine.ACT_GIVE_CREDITS, "player": 1, "amount": 2000},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_TAGGED_DESTROYED, "tag": "fortress"}],
            "actions": [
                {"type": ScriptEngine.ACT_COMPLETE_OBJECTIVE, "objective": "fortress"},
                {"type": ScriptEngine.ACT_SHOW_MESSAGE, "text": "Their fortress is gone. The war is over."},
                {"type": ScriptEngine.ACT_VICTORY, "player": 1},
            ],
        },
        {
            "conditions": [{"type": ScriptEngine.COND_PLAYER_HAS_NO_STRUCTURES, "player": 1}],
            "actions": [{"type": ScriptEngine.ACT_DEFEAT, "player": 1}],
        },
    ]