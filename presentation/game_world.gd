# GameWorld — the playable demo, now running on generated random maps.
#
# Flow at startup:
#   1. Generate a MapData via MapGenerator (seed/biome/size from PC_MAP_* env
#      vars, otherwise a fresh random seed + biome every launch).
#   2. Build the visual map through MapView (terraced terrain, water, props,
#      minimap) — presentation-only, derived entirely from MapData.
#   3. Set up the deterministic sim from the same MapData: faction bases at the
#      generated spawn points, resource-field entities with per-field credits,
#      harvesters and starting armies. Faction 2 is a real skirmish AI opponent
#      (Part 12, difficulty from PC_AI_DIFFICULTY); the human faction has no
#      scripted support — construction, production, upgrades, repair and sell
#      all run through the HUD command panels.
#
# Discipline unchanged: the presentation reads snapshots and issues commands;
# it never mutates sim state after setup. Unit/building views sit on the
# terrain surface via MapView.height_at (cosmetic only — the sim is still 2D
# until the pathfinding phase).

extends Node3D

# ---- Layering --------------------------------------------------------------

const GROUND_LAYER: int = 1 << 0
const UNIT_LAYER:   int = 1 << 1

const TICK_INTERVAL_US: int = 1_000_000 / SimulationServer.TICK_HZ

# ---- Base layout (offsets in cells, relative to each faction's spawn point) --

const BUILDING_LAYOUT_A: Array = [
    [&"building_hq",          0,  0],
    [&"building_power_plant",-8, -3],
    [&"building_power_plant",-8,  3],
    [&"building_power_plant",-11, 0],
    [&"building_refinery",    8,  0],
    [&"building_barracks",   -3,  7],
    [&"building_war_factory", 3,  7],
    [&"building_airfield",    9,  7],
    [&"building_research",   -8,  9],
    [&"building_turret_aa", -12, -6],
    [&"building_turret_av", -12,  6],
    [&"building_turret_av",  14, -6],
    [&"building_turret_aa",  14,  6],
    [&"building_silo",        5, -6],
    [&"building_silo",        8, -6],
]

const BUILDING_LAYOUT_B: Array = [
    [&"building_hq",          0,  0],
    [&"building_power_plant", 8,  3],
    [&"building_power_plant", 8, -3],
    [&"building_power_plant", 11, 0],
    [&"building_refinery",   -8,  0],
    [&"building_barracks",    3, -7],
    [&"building_war_factory",-3, -7],
    [&"building_airfield",   -9, -7],
    [&"building_research",    8, -9],
    [&"building_turret_aa",  12,  6],
    [&"building_turret_av",  12, -6],
    [&"building_turret_av", -14,  6],
    [&"building_turret_aa", -14, -6],
    [&"building_silo",       -5,  6],
    [&"building_silo",       -8,  6],
]

const STARTING_UNITS_PER_FACTION: int = 12
const STARTING_UNIT_TYPES: Array[StringName] = [
    &"rifleman", &"rifleman", &"rocket_soldier",
    &"scout_buggy", &"light_tank", &"light_tank",
    &"heavy_tank", &"recon_helo", &"attack_helo",
    &"engineer", &"medic", &"sniper",
]

# ---- Asset paths -----------------------------------------------------------

const UNIT_MESH_PATHS: Dictionary = {
    &"rifleman":       "res://art/kenney/mini-characters/Models/GLB format/character-male-a.glb",
    &"engineer":       "res://art/kenney/mini-characters/Models/GLB format/character-male-b.glb",
    &"rocket_soldier": "res://art/kenney/mini-characters/Models/GLB format/character-male-c.glb",
    &"sniper":         "res://art/kenney/mini-characters/Models/GLB format/character-male-d.glb",
    &"medic":          "res://art/kenney/mini-characters/Models/GLB format/character-female-a.glb",
    &"commando":       "res://art/kenney/mini-characters/Models/GLB format/character-female-b.glb",
    &"harvester":      "res://art/kenney/car-kit/Models/GLB format/tractor-shovel.glb",
    &"scout_buggy":    "res://art/kenney/car-kit/Models/GLB format/race-future.glb",
    &"light_tank":     "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-a-weapon.glb",
    &"artillery":      "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-c-weapon.glb",
    &"heavy_tank":     "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-d-weapon.glb",
    &"mcv":            "res://art/kenney/car-kit/Models/GLB format/delivery.glb",
    &"recon_helo":     "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-a.glb",
    &"attack_helo":    "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-b.glb",
    &"fighter":        "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-c.glb",
    &"bomber":         "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-d.glb",
    &"transport_helo": "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-c.glb",
    &"stealth":        "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-d.glb",
    &"gunboat":        "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-a-weapon.glb",
    &"destroyer":      "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-b-weapon.glb",
    &"cruiser":        "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-c-weapon.glb",
    &"naval_transport": "res://art/kenney/car-kit/Models/GLB format/ambulance.glb",
    &"submarine":      "res://art/kenney/tower-defense-kit/Models/GLB format/enemy-ufo-d-weapon.glb",
    &"husk":           "res://art/kenney/car-kit/Models/GLB format/debris-drivetrain.glb",
}

const BUILDING_MESH_PATHS: Dictionary = {
    &"building_hq":          "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-d.glb",
    &"building_power_plant": "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-c.glb",
    &"building_adv_power":   "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-e.glb",
    &"building_refinery":    "res://art/kenney/tower-defense-kit/Models/GLB format/tower-round-build-c.glb",
    &"building_barracks":    "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-b.glb",
    &"building_war_factory": "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-a.glb",
    &"building_airfield":    "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-f.glb",
    &"building_research":    "res://art/kenney/tower-defense-kit/Models/GLB format/tower-round-build-e.glb",
    &"building_turret_aa":   "res://art/kenney/tower-defense-kit/Models/GLB format/tower-round-top-a.glb",
    &"building_turret_av":   "res://art/kenney/tower-defense-kit/Models/GLB format/tower-round-top-b.glb",
    &"building_turret_arty": "res://art/kenney/tower-defense-kit/Models/GLB format/tower-round-top-c.glb",
    &"building_wall":        "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-bottom-a.glb",
    &"building_gate":        "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-bottom-c.glb",
    &"building_silo":        "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-bottom-b.glb",
    &"building_shipyard":    "res://art/kenney/tower-defense-kit/Models/GLB format/tower-round-build-c.glb",
    &"building_uplink":      "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-build-e.glb",
    &"building_outpost":     "res://art/kenney/tower-defense-kit/Models/GLB format/tower-square-bottom-c.glb",
}

const RESOURCE_MESH_PATH: String = "res://art/kenney/tower-defense-kit/Models/GLB format/detail-crystal-large.glb"

const UNIT_VISUAL: Dictionary = {
    &"rifleman":       {"scale": 0.42, "ring": 0.40, "y": 0.05},
    &"engineer":       {"scale": 0.42, "ring": 0.40, "y": 0.05},
    &"rocket_soldier": {"scale": 0.42, "ring": 0.40, "y": 0.05},
    &"sniper":         {"scale": 0.42, "ring": 0.40, "y": 0.05},
    &"medic":          {"scale": 0.42, "ring": 0.40, "y": 0.05},
    &"commando":       {"scale": 0.52, "ring": 0.45, "y": 0.05},
    &"harvester":      {"scale": 0.55, "ring": 0.70, "y": 0.05},
    &"scout_buggy":    {"scale": 0.50, "ring": 0.50, "y": 0.05},
    &"light_tank":     {"scale": 0.75, "ring": 0.60, "y": 0.35},
    &"artillery":      {"scale": 0.85, "ring": 0.65, "y": 0.35},
    &"heavy_tank":     {"scale": 1.00, "ring": 0.75, "y": 0.40},
    &"mcv":            {"scale": 0.62, "ring": 0.90, "y": 0.05},
    &"recon_helo":     {"scale": 0.50, "ring": 0.45, "y": 2.20},
    &"attack_helo":    {"scale": 0.60, "ring": 0.50, "y": 2.40},
    &"fighter":        {"scale": 0.55, "ring": 0.50, "y": 3.20},
    &"bomber":         {"scale": 0.85, "ring": 0.65, "y": 3.40},
    &"transport_helo": {"scale": 0.90, "ring": 0.70, "y": 2.40},
    &"stealth":        {"scale": 0.65, "ring": 0.55, "y": 3.40},
    &"gunboat":        {"scale": 0.55, "ring": 0.55, "y": 0.10},
    &"destroyer":      {"scale": 0.75, "ring": 0.65, "y": 0.10},
    &"cruiser":        {"scale": 0.95, "ring": 0.80, "y": 0.10},
    &"naval_transport": {"scale": 0.62, "ring": 0.70, "y": 0.10},
    &"submarine":      {"scale": 0.60, "ring": 0.55, "y": 0.05},
    &"husk":           {"scale": 0.55, "ring": 0.50, "y": 0.05},
    &"building_hq":          {"scale": 1.60, "ring": 1.40, "y": 0.00},
    &"building_power_plant": {"scale": 1.30, "ring": 1.10, "y": 0.00},
    &"building_adv_power":   {"scale": 1.45, "ring": 1.20, "y": 0.00},
    &"building_refinery":    {"scale": 1.55, "ring": 1.15, "y": 0.00},
    &"building_barracks":    {"scale": 1.20, "ring": 1.00, "y": 0.00},
    &"building_war_factory": {"scale": 1.40, "ring": 1.15, "y": 0.00},
    &"building_airfield":    {"scale": 1.40, "ring": 1.15, "y": 0.00},
    &"building_research":    {"scale": 1.40, "ring": 1.10, "y": 0.00},
    &"building_turret_aa":   {"scale": 0.90, "ring": 0.75, "y": 0.00},
    &"building_turret_av":   {"scale": 0.95, "ring": 0.80, "y": 0.00},
    &"building_turret_arty": {"scale": 1.05, "ring": 0.85, "y": 0.00},
    &"building_wall":        {"scale": 0.70, "ring": 0.55, "y": 0.00},
    &"building_gate":        {"scale": 0.80, "ring": 0.65, "y": 0.00},
    &"building_silo":        {"scale": 0.80, "ring": 0.65, "y": 0.00},
    &"building_shipyard":    {"scale": 1.45, "ring": 1.20, "y": 0.00},
    &"building_uplink":      {"scale": 1.50, "ring": 1.20, "y": 0.00},
    &"building_outpost":     {"scale": 1.30, "ring": 1.10, "y": 0.00},
    &"resource_field":       {"scale": 0.80, "ring": 0.80, "y": 0.00},
}

const FACTION_COLORS: Dictionary = {
    1: Color(0.30, 0.65, 1.00),  # player — blue
    2: Color(1.00, 0.40, 0.30),  # enemy  — red
    3: Color(1.00, 0.85, 0.25),  # second AI — gold
    4: Color(0.75, 0.45, 1.00),  # third AI — violet
    0: Color(0.55, 0.95, 0.30),  # neutral / resource field — green
}

const FACTION_NAMES: Dictionary = {
    1: "Blue Force", 2: "Red Force", 3: "Gold Force", 4: "Violet Force",
}

const SELECT_CLICK_SOUND: String = "res://art/kenney/ui-audio/Audio/click1.ogg"
const MOVE_CLICK_SOUND:   String = "res://art/kenney/ui-audio/Audio/click3.ogg"

# ---- Runtime state ---------------------------------------------------------

var map_params: MapGenParams
var map_data: MapData
var map_size: float = 128.0

var sim: SimulationServer
var prev_snapshot: Snapshot
var curr_snapshot: Snapshot
var accumulator_us: int = 0

var unit_views: Dictionary = {}      # entity_id -> UnitView
var entity_types: Dictionary = {}    # entity_id -> StringName
var entity_y: Dictionary = {}        # entity_id -> float (rest height above terrain)
var entity_owner: Dictionary = {}    # entity_id -> int
var selected_ids: Dictionary = {}

var mesh_cache: Dictionary = {}
var resource_mesh: PackedScene = null

var hud: Hud
var camera: RtsCamera
var minimap_texture: Texture2D = null
var minimap_base_image: Image = null
var fog_overlay: FogOverlay = null
var _last_minimap_tick: int = -1000
var _select_click_player: AudioStreamPlayer = null
var _move_click_player:   AudioStreamPlayer = null
var _fps_smoothed: float = 60.0

var game_audio: GameAudio = null
var _tracers: Array = []
var paused: bool = false
const GAME_SPEEDS: Array = [1.0, 2.0, 4.0, 0.5]
var game_speed_index: int = 0
var _ghost_views: Dictionary = {}

var factory_ids: Dictionary = {1: [], 2: []}
var factory_produces_idx: Dictionary = {}
var army_ids: Dictionary = {1: [], 2: []}

var control_groups: Dictionary = {}
var _last_recall_group: int = -1
var _last_recall_time: float = -10.0

var ai_difficulty_level: int = 1
var ai_personality_id: StringName = &"balanced"

var opponents_count: int = 1
var starting_credits: int = 5000
var crates_enabled: bool = false
var shroud_regrowth_enabled: bool = false
var team_match: bool = false

var _restartable_config: Dictionary = {}
var _last_attack_pos: Vector3 = Vector3.ZERO
var _has_attack_alert: bool = false
var _alert_clear_ms: int = 0
var _attack_ping_cell: Vector2i = Vector2i(-1, -1)
var _attack_ping_until_tick: int = -1
var _was_low_power: bool = false

var campaign_mission_id: StringName = &""
var player_faction_id: StringName = &""
var ai_faction_id: StringName = &""
var _mission_messages: Array = []
var _objective_states: Dictionary = {}

var power_target_mode: bool = false
var power_target_id: StringName = &""

# The player this client controls and views the world as (host = 1, joining
# peer = 2 in a network match; always 1 in single player).
var local_player_id: int = 1

# Lobby (Part 13): when no PC_* environment configuration is present the main
# menu collects the match settings and, for network games, the open transport.
var main_menu: MainMenu = null
var pending_config: Dictionary = {}
var game_started: bool = false

# Spectator mode: this client observes (full vision, all command input locked).
var spectator_mode: bool = false

# Observer view: which player's perspective a spectator uses.
# 0 = full visibility; the V key cycles 0 -> player 1 -> player 2 -> ... -> 0.
var spectator_view_player: int = 0
var _last_observer_update_tick: int = -1000

# Direct control: T takes/releases keyboard control of one selected
# own unit; IJKL steer it by issuing ordinary deterministic move commands.
var direct_control_id: int = -1
var _direct_control_timer: float = 0.0
const DIRECT_CONTROL_INTERVAL: float = 0.18
const DIRECT_CONTROL_STEP_CELLS: float = 2.5

# Lockstep multiplayer (Part 13): PC_NET_HOST=<port> hosts, PC_NET_JOIN=<ip[:port]>
# joins. In a network match faction 2 is the remote human, not the AI, and all
# player commands flow through the LockstepSession.
var net_mode: bool = false
var net_is_host: bool = true
var net_transport: ENetTransport = null
var net_session: LockstepSession = null
var net_peer_ready: bool = false
# Host: transport peer id -> assigned role (2 = opposing player, 0 = spectator).
var net_greeted_peers: Dictionary = {}
# Host: whether an opposing human player was assigned at start.
var net_player2_assigned: bool = false
var net_player_count: int = 2
var net_lan_teams: bool = false
var net_ready_count: int = 0
var net_ready_peers: Dictionary = {}
# Client: the host reported the match is already running (late join / reconnect).
var net_late_join: bool = false
var net_catching_up: bool = false
var _net_stall_frames: int = 0

# Saved-game resume (Phase 3): F5 quick-saves; PC_LOAD=<path> resumes a save.
var load_mode: bool = false
var loaded_save: Replay = null

var snapshot_load_mode: bool = false
var loaded_snapshot: Dictionary = {}
const AUTOSAVE_INTERVAL_TICKS: int = 3000
var _last_autosave_tick: int = 0

# Replay support (Phase 3): every match records its command stream; PC_REPLAY
# plays a saved match back with all command-issuing input disabled.
var replay_mode: bool = false
var loaded_replay: Replay = null
var _replay_saved: bool = false

var construction_yard_id: int = -1
var placement_mode: bool = false
var placement_type: StringName = &""
var placement_ghost: MeshInstance3D = null
var placement_ghost_mat: StandardMaterial3D = null
var placement_cell: Vector2i = Vector2i(-1, -1)
var placement_valid: bool = false
var _swallow_next_lmb_release: bool = false

var wall_mode: bool = false
var _wall_dragging: bool = false
var _last_wall_cell: Vector2i = Vector2i(-1000, -1000)

# The own structure currently driving the left command panel.
var selection_panel_building_id: int = -1
var selection_panel_is_garrison: bool = false

var _drag_start_pos: Vector2
var _is_dragging: bool = false
var _game_over_shown: bool = false
const DRAG_THRESHOLD: float = 6.0


# ============================================================================
# Lifecycle
# ============================================================================

func _ready() -> void:
    GameSettings.apply()
    if GameSettings.force_menu:
        GameSettings.force_menu = false
        _open_main_menu()
        return
    if not GameSettings.restart_config.is_empty():
        pending_config = GameSettings.restart_config.duplicate(true)
        GameSettings.restart_config = {}
        _start_game()
        return
    if _has_env_config():
        _start_game()
    else:
        _open_main_menu()


func _open_main_menu() -> void:
    main_menu = MainMenu.new()
    main_menu.start_requested.connect(_on_menu_start)
    add_child(main_menu)


# Any PC_* environment configuration (CI, screenshots, replays, saves, scripted
# network matches) starts the match immediately, exactly as before the lobby.
func _has_env_config() -> bool:
    var keys: Array[String] = [
        "PC_NET_HOST", "PC_NET_JOIN", "PC_REPLAY", "PC_LOAD", "PC_MAP_SEED",
        "PC_MAP_BIOME", "PC_MAP_SIZE", "PC_MAP_PLAYERS", "PC_AI_DIFFICULTY",
        "PC_AI_PERSONALITY", "PC_SCREENSHOT_PATH", "PC_SKIP_MENU",
        "PC_CAMPAIGN", "PC_FACTION", "PC_AI_FACTION", "PC_LOAD_SNAPSHOT",
        "PC_OPPONENTS", "PC_START_CREDITS", "PC_CRATES", "PC_SHROUD_REGROWTH", "PC_TEAM",
    ]
    for k in keys:
        if OS.has_environment(k):
            return true
    return false


func _on_menu_start(config: Dictionary) -> void:
    pending_config = config
    var role: String = String(config.get("role", "single"))
    if role == "single":
        _restartable_config = config.duplicate(true)
        _restartable_config.erase("transport")
    if main_menu != null:
        main_menu.queue_free()
        main_menu = null
    _start_game()


func _start_game() -> void:
    _setup_network()
    _generate_map()
    _build_environment()
    _build_camera()
    _build_map_view()
    _preload_meshes()
    _build_sim_and_world()
    _build_hud()
    _build_audio()
    _center_on_base()
    game_started = true


# Open the ENet transport and wait for the connection when PC_NET_HOST or
# PC_NET_JOIN is set, or adopt the transport the lobby already opened. The host
# waits for one joining player; the joining peer waits until connected.
func _setup_network() -> void:
    # Lobby-provided configuration: the menu already opened the transport.
    var role: String = String(pending_config.get("role", ""))
    if role == "host" or role == "join" or role == "spectate":
        var t = pending_config.get("transport", null)
        if t is ENetTransport:
            net_transport = t
            net_mode = true
            net_is_host = role == "host"
            if role == "host":
                local_player_id = 1
            elif role == "spectate":
                local_player_id = 0
                spectator_mode = true
            else:
                local_player_id = 2
            if not net_is_host:
                net_transport.send(NetTransport.HOST_PEER_ID,
                    {"t": "hello", "spectate": spectator_mode})
            print("[net] Lobby transport adopted (%s)." % role)
            return
    if OS.has_environment("PC_NET_HOST"):
        var port: int = int(OS.get_environment("PC_NET_HOST"))
        if port <= 0:
            port = 38473
        net_transport = ENetTransport.new()
        if net_transport.host(port) != OK:
            push_error("[net] Could not host on port %d; starting single player" % port)
            net_transport = null
            return
        net_mode = true
        net_is_host = true
        local_player_id = 1
        print("[net] Hosting on port %d — waiting for a player to join..." % port)
        var waited: int = 0
        while net_transport.peer_ids().is_empty() and waited < 120000:
            net_transport.poll()
            OS.delay_msec(50)
            waited += 50
        if net_transport.peer_ids().is_empty():
            push_error("[net] Nobody joined within the timeout; starting single player")
            net_transport.close()
            net_transport = null
            net_mode = false
            return
        print("[net] Player connected.")
    elif OS.has_environment("PC_NET_JOIN"):
        var target: String = OS.get_environment("PC_NET_JOIN")
        var address: String = target
        var join_port: int = 38473
        if target.contains(":"):
            var parts: PackedStringArray = target.split(":")
            address = parts[0]
            join_port = int(parts[1])
        net_transport = ENetTransport.new()
        if net_transport.join(address, join_port) != OK:
            push_error("[net] Could not start a connection to %s:%d" % [address, join_port])
            net_transport = null
            return
        print("[net] Joining %s:%d ..." % [address, join_port])
        var waited2: int = 0
        while not net_transport.connection_ready() and waited2 < 60000:
            net_transport.poll()
            OS.delay_msec(50)
            waited2 += 50
        if not net_transport.connection_ready():
            push_error("[net] Connection failed; starting single player")
            net_transport.close()
            net_transport = null
            return
        net_mode = true
        net_is_host = false
        local_player_id = 2
        net_transport.send(NetTransport.HOST_PEER_ID, {"t": "hello", "spectate": false})
        print("[net] Connected.")


func _process(delta: float) -> void:
    if sim == null:
        return

    # Single-player pause and game speed (lockstep matches always run at 1x).
    var speed_mult: float = 1.0
    if not net_mode:
        speed_mult = float(GAME_SPEEDS[game_speed_index])
    if paused and not net_mode:
        accumulator_us = 0
    else:
        accumulator_us += int(delta * 1_000_000.0 * speed_mult)

    # Network match: the host holds the start until the joining peer has built
    # its world and reported ready.
    if net_session != null and net_is_host and not net_peer_ready:
        for msg in net_transport.poll():
            if String(msg["packet"].get("t", "")) == "ready":
                net_ready_peers[int(msg["from"])] = true
                if net_ready_peers.size() >= net_player_count - 1:
                    net_peer_ready = true
        accumulator_us = 0

    # Late join / reconnect: drain the bundle backlog much faster than real
    # time until this client has caught up with the host.
    if net_session != null and net_catching_up:
        net_session.fast_forward(240)
        _spawn_views_for_new_entities()
        curr_snapshot = sim.latest_snapshot
        prev_snapshot = curr_snapshot
        accumulator_us = 0
        if net_session.pending_bundle_count() < 8:
            net_catching_up = false
            _refresh_after_catchup()
            print("[net] Caught up at tick %d" % sim.tick_count)

    while accumulator_us >= TICK_INTERVAL_US:
        prev_snapshot = curr_snapshot
        if net_session != null:
            if not net_session.try_step():
                # Lockstep stall: waiting for the network. Drop the backlog so
                # the render loop stays responsive.
                accumulator_us = 0
                break
        else:
            sim.step()
        curr_snapshot = sim.latest_snapshot
        accumulator_us -= TICK_INTERVAL_US
        _spawn_views_for_new_entities()
        _process_sim_events()

    var alpha_fx: int = (accumulator_us * Fx.ONE) / TICK_INTERVAL_US
    _interpolate_views(alpha_fx)
    _update_tracers()
    if placement_mode:
        _update_placement_ghost()
        if wall_mode and _wall_dragging and placement_valid and placement_cell != _last_wall_cell:
            _queue_player_command({
                "type": Commands.CMD_PLACE_WALL,
                "execution_tick": sim.tick_count + 1,
                "sort_id": placement_cell.x * 1000 + placement_cell.y,
                "player_id": local_player_id,
                "cx": placement_cell.x,
                "cy": placement_cell.y,
            })
            _last_wall_cell = placement_cell
    if direct_control_id >= 0:
        _process_direct_control(delta)

    _fps_smoothed = lerp(_fps_smoothed, float(Engine.get_frames_per_second()), 0.1)
    if fog_overlay != null and sim.vision != null:
        fog_overlay.update_from(sim.vision)
    if not _ghost_views.is_empty():
        _update_ghost_views()
    if sim.vision != null and minimap_base_image != null and sim.tick_count - _last_minimap_tick >= 30:
        _last_minimap_tick = sim.tick_count
        _update_minimap()
    if hud != null:
        hud.set_tick(sim.tick_count)
        hud.set_fps(int(_fps_smoothed))
        hud.set_selected(selected_ids.size())
        var p1: Player = sim.get_player(local_player_id)
        if p1 != null:
            hud.set_credits(p1.credits, p1.credit_capacity > 0 and p1.credits >= p1.credit_capacity)
            var low_power: bool = p1.power_drain > p1.power_generated
            hud.set_power(p1.power_drain, p1.power_generated, low_power)
            if low_power and not _was_low_power and game_audio != null \
                    and not replay_mode and not spectator_mode:
                game_audio.play_ui(&"low_power", -4.0)
            _was_low_power = low_power
            hud.set_tech(p1.tech_level)
            hud.set_upgrades(p1.researched_upgrades.size())
            hud.set_kills(p1.kills, p1.losses)
        hud.set_queue(_total_build_queue(local_player_id))
        if _alert_clear_ms > 0 and Time.get_ticks_msec() > _alert_clear_ms:
            _alert_clear_ms = 0
            hud.set_alert("")
        _update_power_buttons_ui(p1)
        _update_superweapon_warning_ui()
        _update_mission_panel_ui()
        _update_build_menu_ui()
        _update_selection_panel_ui()
        if (spectator_mode or replay_mode) and sim.tick_count - _last_observer_update_tick >= 30:
            _last_observer_update_tick = sim.tick_count
            hud.update_observer_panel(_build_observer_text())
        if not net_mode and not replay_mode and not spectator_mode and campaign_mission_id == &"" \
                and sim.winner_player == 0 \
                and sim.tick_count - _last_autosave_tick >= AUTOSAVE_INTERVAL_TICKS:
            _last_autosave_tick = sim.tick_count
            _write_autosave_snapshot()
        if net_session != null and net_session.desynced and not _game_over_shown:
            _game_over_shown = true
            hud.show_game_over(Locale.t("OUT OF SYNC"), Color(1.0, 0.6, 0.2))
        if sim.winner_player != 0 and not _game_over_shown:
            _game_over_shown = true
            _save_replay()
            var local_won: bool = sim.winner_player == local_player_id \
                or (sim.winner_player > 0 and sim.is_ally(sim.winner_player, local_player_id))
            if game_audio != null and not spectator_mode:
                if local_won:
                    game_audio.victory_sting()
                elif sim.winner_player > 0:
                    game_audio.defeat_sting()
            if campaign_mission_id != &"" and sim.winner_player == local_player_id and not replay_mode:
                CampaignProgress.mark_complete(campaign_mission_id)
                print("[game_world] Campaign mission '%s' completed." % String(campaign_mission_id))
            if not replay_mode and not spectator_mode:
                CareerProfile.record(local_won)
            if spectator_mode:
                if sim.winner_player > 0:
                    hud.show_game_over(Locale.t("PLAYER %d WINS") % sim.winner_player, Color(0.9, 0.9, 0.6))
                else:
                    hud.show_game_over(Locale.t("STALEMATE"), Color(0.9, 0.9, 0.6))
            elif local_won:
                hud.show_game_over(Locale.t("VICTORY"), Color(0.35, 1.0, 0.45))
            elif sim.winner_player > 0:
                hud.show_game_over(Locale.t("DEFEAT"), Color(1.0, 0.35, 0.3))
            else:
                hud.show_game_over(Locale.t("STALEMATE"), Color(0.9, 0.9, 0.6))
            hud.show_score_screen(_build_score_text())

    _process_network_ui()
    _maybe_save_screenshot()


# Per-frame network presentation: chat lines, late-join greetings (host) and
# the waiting-for-network / connection-lost banners.
func _process_network_ui() -> void:
    if net_session == null or hud == null:
        return
    # Surface chat received from other peers.
    if not net_session.incoming_chat.is_empty():
        for line in net_session.incoming_chat:
            hud.add_chat_line("%s: %s" % [String(line["name"]), String(line["text"])])
        net_session.incoming_chat.clear()
    # Host: greet peers that connected after the match started (late join /
    # reconnect) — assign a role and send them the start parameters.
    if net_is_host:
        for msg in net_session.unhandled_packets:
            var pk: Dictionary = msg["packet"]
            if String(pk.get("t", "")) != "hello":
                continue
            var pid: int = int(msg["from"])
            if net_greeted_peers.has(pid):
                continue
            var peer_role: int = 0
            if not bool(pk.get("spectate", false)):
                peer_role = _vacant_player_role()
            net_greeted_peers[pid] = peer_role
            net_transport.send(pid, {
                "t": "start",
                "map_seed": map_params.seed_value,
                "map_biome": String(map_params.biome_id),
                "map_cells": map_params.cells,
                "map_players": map_params.players,
                "humans": net_player_count,
                "teams": net_lan_teams,
                "starting_credits": starting_credits,
                "crates": crates_enabled,
                "shroud_regrowth": shroud_regrowth_enabled,
                "role": peer_role,
                "late": true,
            })
            print("[net] Late joiner greeted as %s" % ("player %d" % peer_role if peer_role > 0 else "spectator"))
    net_session.unhandled_packets.clear()
    # Stall / lost-connection banners.
    var status: String = ""
    if not net_session.desynced:
        if not net_session.missing_peers().is_empty():
            status = "PLAYER DISCONNECTED — they can rejoin" if net_is_host else "CONNECTION TO HOST LOST"
        elif net_session.waiting_for_network:
            _net_stall_frames += 1
            if _net_stall_frames > 30:
                status = Locale.t("WAITING FOR NETWORK...")
    if not net_session.waiting_for_network:
        _net_stall_frames = 0
    hud.set_net_status(status)


# True while the peer assigned as the opposing player is still connected.
func _role2_connected() -> bool:
    var connected: Array = net_transport.peer_ids()
    for pid in net_greeted_peers.keys():
        if int(net_greeted_peers[pid]) == 2 and connected.has(int(pid)):
            return true
    return false


# The lowest player role (2..net_player_count) not currently held by a
# connected peer — 0 when every slot is filled (the joiner spectates).
func _vacant_player_role() -> int:
    var connected: Array = net_transport.peer_ids()
    for role in range(2, net_player_count + 1):
        var taken: bool = false
        for pid in net_greeted_peers.keys():
            if int(net_greeted_peers[pid]) == role and connected.has(int(pid)):
                taken = true
                break
        if not taken:
            return role
    return 0


# ============================================================================
# Map generation
# ============================================================================

func _generate_map() -> void:
    var seed_val: int
    if OS.has_environment("PC_MAP_SEED"):
        seed_val = int(OS.get_environment("PC_MAP_SEED"))
    else:
        seed_val = int(Time.get_unix_time_from_system()) & 0x7FFFFFFF
    if seed_val == 0:
        seed_val = 1

    var biome_id: StringName
    if OS.has_environment("PC_MAP_BIOME"):
        biome_id = StringName(OS.get_environment("PC_MAP_BIOME"))
    else:
        var ids: Array = Biomes.all_ids()
        var prng := RandomNumberGenerator.new()
        prng.randomize()
        biome_id = ids[prng.randi_range(0, ids.size() - 1)]
    if Biomes.get_biome(biome_id) == null:
        biome_id = &"plains"

    var cells: int = MapGenParams.SIZE_MEDIUM
    if OS.has_environment("PC_MAP_SIZE"):
        match OS.get_environment("PC_MAP_SIZE").to_lower():
            "small":  cells = MapGenParams.SIZE_SMALL
            "medium": cells = MapGenParams.SIZE_MEDIUM
            "large":  cells = MapGenParams.SIZE_LARGE
            "xlarge", "extra-large", "extralarge": cells = MapGenParams.SIZE_XLARGE
            _:
                var n: int = int(OS.get_environment("PC_MAP_SIZE"))
                if n >= 64 and n <= 512:
                    cells = n

    var players_n: int = 2
    if OS.has_environment("PC_MAP_PLAYERS"):
        players_n = clampi(int(OS.get_environment("PC_MAP_PLAYERS")), 2, 8)

    if OS.has_environment("PC_OPPONENTS"):
        opponents_count = clampi(int(OS.get_environment("PC_OPPONENTS")), 1, 3)
    if OS.has_environment("PC_START_CREDITS"):
        starting_credits = clampi(int(OS.get_environment("PC_START_CREDITS")), 500, 50000)
    if OS.has_environment("PC_CRATES"):
        crates_enabled = OS.get_environment("PC_CRATES") == "1"
    if OS.has_environment("PC_SHROUD_REGROWTH"):
        shroud_regrowth_enabled = OS.get_environment("PC_SHROUD_REGROWTH") == "1"
    if OS.has_environment("PC_TEAM"):
        team_match = OS.get_environment("PC_TEAM") == "1"
    if team_match:
        opponents_count = 3
    if opponents_count + 1 > players_n:
        players_n = opponents_count + 1

    # Lobby-provided settings override the environment defaults.
    if not pending_config.is_empty():
        if int(pending_config.get("seed", 0)) != 0:
            seed_val = int(pending_config.get("seed", 0))
        var cfg_biome: StringName = pending_config.get("biome", &"")
        if cfg_biome != &"" and Biomes.get_biome(cfg_biome) != null:
            biome_id = cfg_biome
        cells = int(pending_config.get("size_cells", cells))
        players_n = clampi(int(pending_config.get("players", players_n)), 2, 8)
        ai_difficulty_level = int(pending_config.get("ai_difficulty", ai_difficulty_level))
        ai_personality_id = pending_config.get("ai_personality", ai_personality_id)
        opponents_count = clampi(int(pending_config.get("opponents", opponents_count)), 1, 3)
        starting_credits = clampi(int(pending_config.get("starting_credits", starting_credits)), 500, 50000)
        crates_enabled = bool(pending_config.get("crates", crates_enabled))
        shroud_regrowth_enabled = bool(pending_config.get("shroud_regrowth", shroud_regrowth_enabled))
        team_match = bool(pending_config.get("team_match", team_match))
        if team_match:
            opponents_count = 3
        if opponents_count + 1 > players_n:
            players_n = opponents_count + 1

    if OS.has_environment("PC_CAMPAIGN"):
        campaign_mission_id = StringName(OS.get_environment("PC_CAMPAIGN"))
    if OS.has_environment("PC_FACTION"):
        player_faction_id = Factions.from_string(OS.get_environment("PC_FACTION"))
    if OS.has_environment("PC_AI_FACTION"):
        ai_faction_id = Factions.from_string(OS.get_environment("PC_AI_FACTION"))
    if not pending_config.is_empty():
        var cfg_campaign: StringName = pending_config.get("campaign", &"")
        if cfg_campaign != &"":
            campaign_mission_id = cfg_campaign
        player_faction_id = pending_config.get("player_faction", player_faction_id)
        ai_faction_id = pending_config.get("ai_faction", ai_faction_id)
    if campaign_mission_id != &"" and Campaign.get_mission(campaign_mission_id) == null:
        push_error("[game_world] Unknown campaign mission '%s'; starting a skirmish" % campaign_mission_id)
        campaign_mission_id = &""
    if campaign_mission_id != &"":
        var mdef: MissionDef = Campaign.get_mission(campaign_mission_id)
        seed_val = mdef.map_seed
        biome_id = mdef.map_biome
        cells = mdef.map_cells
        players_n = 2

    if OS.has_environment("PC_REPLAY"):
        var replay_path: String = OS.get_environment("PC_REPLAY")
        var f := FileAccess.open(replay_path, FileAccess.READ)
        if f != null:
            loaded_replay = Replay.from_json(f.get_as_text())
            f.close()
        if loaded_replay != null:
            replay_mode = true
            seed_val = loaded_replay.map_seed
            biome_id = loaded_replay.map_biome
            cells = loaded_replay.map_cells
            players_n = loaded_replay.map_players
            ai_difficulty_level = loaded_replay.ai_difficulty
            ai_personality_id = loaded_replay.ai_personality
            campaign_mission_id = loaded_replay.campaign_mission
            player_faction_id = loaded_replay.player_faction
            ai_faction_id = loaded_replay.ai_faction
            opponents_count = loaded_replay.opponents
            starting_credits = loaded_replay.starting_credits
            crates_enabled = loaded_replay.crates
            shroud_regrowth_enabled = loaded_replay.shroud_regrowth
            team_match = loaded_replay.team_match
            print("[game_world] REPLAY MODE: %s (%d commands, final CRC 0x%08X)" % [
                replay_path, loaded_replay.commands.size(), loaded_replay.final_crc])
        else:
            push_error("[game_world] Failed to load replay '%s'; starting a normal match" % replay_path)

    # Saved-game resume (single player): adopt the save's parameters; the sim is
    # rebuilt and fast-forwarded in _build_sim_and_world.
    var lobby_save_path: String = String(pending_config.get("save_path", ""))
    if not replay_mode and not net_mode and (OS.has_environment("PC_LOAD") or lobby_save_path != ""):
        var save_path: String = lobby_save_path
        if save_path == "":
            save_path = OS.get_environment("PC_LOAD")
        var fs := FileAccess.open(save_path, FileAccess.READ)
        if fs != null:
            loaded_save = Replay.from_json(fs.get_as_text())
            fs.close()
        if loaded_save != null:
            load_mode = true
            seed_val = loaded_save.map_seed
            biome_id = loaded_save.map_biome
            cells = loaded_save.map_cells
            players_n = loaded_save.map_players
            ai_difficulty_level = loaded_save.ai_difficulty
            ai_personality_id = loaded_save.ai_personality
            campaign_mission_id = loaded_save.campaign_mission
            player_faction_id = loaded_save.player_faction
            ai_faction_id = loaded_save.ai_faction
            opponents_count = loaded_save.opponents
            starting_credits = loaded_save.starting_credits
            crates_enabled = loaded_save.crates
            shroud_regrowth_enabled = loaded_save.shroud_regrowth
            team_match = loaded_save.team_match
            print("[game_world] LOADING SAVE: %s (resume at tick %d)" % [save_path, loaded_save.final_tick])
        else:
            push_error("[game_world] Failed to load save '%s'; starting a normal match" % save_path)

    # Instant snapshot load (single player): rebuild the world directly from a
    # serialized StateSnapshot (autosaves write these every few minutes).
    if not replay_mode and not net_mode and not load_mode and OS.has_environment("PC_LOAD_SNAPSHOT"):
        var snap_path: String = OS.get_environment("PC_LOAD_SNAPSHOT")
        var fsnap := FileAccess.open(snap_path, FileAccess.READ)
        if fsnap != null:
            var parsed_snap = JSON.parse_string(fsnap.get_as_text())
            fsnap.close()
            if parsed_snap is Dictionary and parsed_snap.has("state"):
                loaded_snapshot = parsed_snap
                snapshot_load_mode = true
                seed_val = int(parsed_snap.get("map_seed", seed_val))
                biome_id = StringName(String(parsed_snap.get("map_biome", String(biome_id))))
                cells = int(parsed_snap.get("map_cells", cells))
                players_n = int(parsed_snap.get("map_players", players_n))
                ai_difficulty_level = int(parsed_snap.get("ai_difficulty", ai_difficulty_level))
                ai_personality_id = StringName(String(parsed_snap.get("ai_personality", String(ai_personality_id))))
                opponents_count = clampi(int(parsed_snap.get("opponents", opponents_count)), 1, 3)
                starting_credits = int(parsed_snap.get("starting_credits", starting_credits))
                crates_enabled = bool(parsed_snap.get("crates", crates_enabled))
                shroud_regrowth_enabled = bool(parsed_snap.get("shroud_regrowth", shroud_regrowth_enabled))
                team_match = bool(parsed_snap.get("team_match", team_match))
                print("[game_world] LOADING SNAPSHOT: %s (tick %d)" % [
                    snap_path, int((parsed_snap.get("state", {}) as Dictionary).get("tick", 0))])
        if not snapshot_load_mode:
            push_error("[game_world] Failed to load snapshot '%s'; starting a normal match" % snap_path)

    # Network match: every peer must generate the identical map. The host
    # decides the parameters, assigns each connected peer a role (the first
    # non-spectating joiner becomes player 2, everyone else spectates) and
    # sends the start packet; joining peers adopt whatever the host sends.
    if net_mode and net_transport != null:
        if net_is_host:
            net_lan_teams = bool(pending_config.get("lan_teams", false))
            # Collect the joiners' hello packets (spectate preference) briefly.
            var hellos: Dictionary = {}
            var waited_h: int = 0
            while waited_h < 1500 and hellos.size() < net_transport.peer_ids().size():
                for msg in net_transport.poll():
                    var pk_h: Dictionary = msg["packet"]
                    if String(pk_h.get("t", "")) == "hello":
                        hellos[int(msg["from"])] = bool(pk_h.get("spectate", false))
                OS.delay_msec(50)
                waited_h += 50
            # Assign player roles 2..4 to non-spectating joiners in connect order.
            net_player2_assigned = false
            net_player_count = 1
            var next_role: int = 2
            for pid in net_transport.peer_ids():
                var peer_role: int = 0
                if not bool(hellos.get(int(pid), false)) and next_role <= 4:
                    peer_role = next_role
                    next_role += 1
                    net_player_count += 1
                    net_player2_assigned = true
                net_greeted_peers[int(pid)] = peer_role
            if players_n < net_player_count:
                players_n = net_player_count
            for pid_send in net_transport.peer_ids():
                net_transport.send(int(pid_send), {
                    "t": "start",
                    "map_seed": seed_val,
                    "map_biome": String(biome_id),
                    "map_cells": cells,
                    "map_players": players_n,
                    "humans": net_player_count,
                    "teams": net_lan_teams,
                    "starting_credits": starting_credits,
                    "crates": crates_enabled,
                    "shroud_regrowth": shroud_regrowth_enabled,
                    "role": int(net_greeted_peers[int(pid_send)]),
                    "late": false,
                })
        else:
            var got_start: bool = false
            var waited: int = 0
            while not got_start and waited < 60000:
                for msg in net_transport.poll():
                    var pk: Dictionary = msg["packet"]
                    if String(pk.get("t", "")) == "start":
                        seed_val = int(pk.get("map_seed", seed_val))
                        biome_id = StringName(String(pk.get("map_biome", "plains")))
                        cells = int(pk.get("map_cells", cells))
                        players_n = int(pk.get("map_players", players_n))
                        net_player_count = int(pk.get("humans", 2))
                        net_lan_teams = bool(pk.get("teams", false))
                        starting_credits = clampi(int(pk.get("starting_credits", starting_credits)), 500, 50000)
                        crates_enabled = bool(pk.get("crates", crates_enabled))
                        shroud_regrowth_enabled = bool(pk.get("shroud_regrowth", shroud_regrowth_enabled))
                        var assigned_role: int = int(pk.get("role", 2))
                        local_player_id = assigned_role
                        if assigned_role == 0:
                            spectator_mode = true
                        net_late_join = bool(pk.get("late", false))
                        got_start = true
                if not got_start:
                    OS.delay_msec(50)
                    waited += 50
            if not got_start:
                push_error("[net] Never received the host's start parameters; starting single player")
                net_transport.close()
                net_transport = null
                net_mode = false
                spectator_mode = false
                local_player_id = 1

    map_params = MapGenParams.new(seed_val, cells, players_n, biome_id)
    map_data = MapGenerator.generate(map_params)
    map_size = float(map_data.width)
    print("[game_world] Generated map: %s %s (%d players) seed=%d crc=0x%08X" % [
        String(biome_id), MapGenParams.size_name(cells), players_n,
        seed_val, map_data.map_crc()])


func _terrain_height(wx: float, wz: float) -> float:
    if map_data == null:
        return 0.0
    return MapView.height_at(map_data, wx, wz)


# ============================================================================
# Input
# ============================================================================

func _unhandled_input(event: InputEvent) -> void:
    if power_target_mode:
        if event is InputEventMouseButton and event.pressed:
            if event.button_index == MOUSE_BUTTON_LEFT:
                _swallow_next_lmb_release = true
                _fire_power_at(event.position)
            elif event.button_index == MOUSE_BUTTON_RIGHT:
                _exit_power_target_mode()
            return
        if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
            _exit_power_target_mode()
            return
    if placement_mode:
        if event is InputEventMouseButton and not event.pressed \
                and event.button_index == MOUSE_BUTTON_LEFT:
            _wall_dragging = false
            _swallow_next_lmb_release = false
            return
        if event is InputEventMouseButton and event.pressed:
            if event.button_index == MOUSE_BUTTON_LEFT:
                _swallow_next_lmb_release = true
                _confirm_placement()
            elif event.button_index == MOUSE_BUTTON_RIGHT:
                _exit_placement_mode()
            return
        if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
            _exit_placement_mode()
            return
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_LEFT:
            if event.pressed:
                _drag_start_pos = event.position
                _is_dragging = false
            else:
                if _swallow_next_lmb_release:
                    _swallow_next_lmb_release = false
                    _wall_dragging = false
                    return
                _wall_dragging = false
                if _is_dragging:
                    _finish_box_select(_drag_start_pos, event.position)
                    _is_dragging = false
                    if hud != null and hud.selection_overlay != null:
                        hud.selection_overlay.clear()
                else:
                    _handle_left_click(event.position)
        elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
            _handle_right_click(event.position)
    elif event is InputEventMouseMotion:
        if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
            if not _is_dragging and event.position.distance_to(_drag_start_pos) > DRAG_THRESHOLD:
                _is_dragging = true
            if _is_dragging and hud != null and hud.selection_overlay != null:
                hud.selection_overlay.set_drag(_drag_start_pos, event.position)
    elif event is InputEventKey and event.pressed and not event.echo:
        _handle_key(event)


# Route a player-issued command into the sim — directly in single player,
# through the lockstep session in a network match. Replay viewers and
# spectators issue no commands at all.
func _queue_player_command(cmd: Dictionary) -> void:
    if sim == null or replay_mode or spectator_mode:
        return
    if net_session != null:
        net_session.queue_local_command(cmd)
    else:
        sim.queue_command(cmd)


# F5 quick-save (single player): a save is the recorded command stream plus the
# tick it was taken at; PC_LOAD=<path> resumes it.
func _save_game() -> void:
    if replay_mode or net_mode or sim == null:
        return
    var rec: Replay = Replay.capture(sim, map_params, ai_difficulty_level, ai_personality_id, {
        "campaign": campaign_mission_id,
        "player_faction": player_faction_id,
        "ai_faction": ai_faction_id,
        "opponents": opponents_count,
        "starting_credits": starting_credits,
        "crates": crates_enabled,
        "shroud_regrowth": shroud_regrowth_enabled,
        "team_match": team_match,
    })
    DirAccess.make_dir_recursive_absolute("user://saves")
    var path: String = "user://saves/save_%d.json" % int(Time.get_unix_time_from_system())
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f != null:
        f.store_string(rec.to_json())
        f.close()
        print("[game_world] Game saved: %s (tick %d)" % [path, sim.tick_count])
    _play_click(_select_click_player)


func _handle_key(event: InputEventKey) -> void:
    if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
        if net_mode and hud != null:
            hud.activate_chat()
        return
    if event.keycode == KEY_ESCAPE:
        _toggle_pause_menu()
        return
    if event.keycode == KEY_V and spectator_mode:
        _cycle_spectator_view()
        return
    if event.keycode == GameSettings.key_for("direct_control"):
        _toggle_direct_control()
        return
    if event.keycode == GameSettings.key_for("stop"):
        _issue_stop()
        return
    if event.keycode == GameSettings.key_for("stance"):
        _cycle_stance()
        return
    if event.keycode == GameSettings.key_for("select_army"):
        _select_all_military()
        return
    if event.keycode == GameSettings.key_for("center_base") or event.keycode == KEY_BACKSPACE:
        _center_on_base()
        return
    if event.keycode == KEY_SPACE:
        if _has_attack_alert and camera != null:
            camera.focus = Vector3(_last_attack_pos.x, 0.0, _last_attack_pos.z)
            camera._apply_transform()
        return
    if event.keycode == KEY_F5:
        _save_game()
        return
    if event.keycode >= KEY_1 and event.keycode <= KEY_9:
        var group: int = event.keycode - KEY_1 + 1
        if event.ctrl_pressed:
            if not selected_ids.is_empty():
                control_groups[group] = selected_ids.keys().duplicate()
        else:
            _recall_group(group)


func _cycle_stance() -> void:
    if replay_mode or sim == null or selected_ids.is_empty():
        return
    var ids: Array = _selected_own_mobile_ids()
    if ids.is_empty():
        return
    var first: Entity = sim.find_entity(int(ids[0]))
    var next_stance: int = Entity.STANCE_AGGRESSIVE
    if first != null:
        next_stance = (first.stance + 1) % 3
    _queue_player_command({
        "type": Commands.CMD_SET_STANCE,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "entity_ids": ids,
        "stance": next_stance,
    })
    _play_click(_select_click_player)


func _selected_own_mobile_ids() -> Array:
    var ids: Array = []
    for id in selected_ids.keys():
        if int(entity_owner.get(id, 0)) != local_player_id:
            continue
        var t_str: String = String(entity_types.get(id, &""))
        if t_str.begins_with("building_") or t_str == "resource_field":
            continue
        ids.append(int(id))
    ids.sort()
    return ids


# ============================================================================
# Observer view & direct control
# ============================================================================

# True while a spectator is using the unrestricted "see everything" view.
func _observer_full_view() -> bool:
    return spectator_mode and spectator_view_player == 0


# The player whose fog-of-war perspective drives unit visibility and the
# minimap: the local player normally, or the spectator's selected view.
func _view_player_id() -> int:
    if spectator_mode:
        return spectator_view_player
    return local_player_id


# Cycle the spectator's perspective: ALL -> player 1 -> player 2 -> ... -> ALL.
func _cycle_spectator_view() -> void:
    if sim == null:
        return
    var next_view: int = spectator_view_player + 1
    while next_view < sim.players.size() and sim.get_player(next_view) == null:
        next_view += 1
    if next_view >= sim.players.size():
        next_view = 0
    _set_spectator_view(next_view)


func _set_spectator_view(view_pid: int) -> void:
    spectator_view_player = view_pid
    # Rebuild the fog overlay for the chosen perspective (ALL = no overlay).
    if fog_overlay != null:
        fog_overlay.queue_free()
        fog_overlay = null
    if spectator_mode and view_pid > 0 and map_data != null:
        fog_overlay = FogOverlay.new()
        fog_overlay.setup(map_data.width, map_data.height, view_pid)
        add_child(fog_overlay)
    _last_minimap_tick = -1000   # force a minimap refresh
    _last_observer_update_tick = -1000
    _play_click(_select_click_player)


# Live per-player stats for the observer panel (spectators and replay viewers).
func _build_observer_text() -> String:
    if sim == null:
        return ""
    var lines: Array = []
    if spectator_mode:
        if spectator_view_player > 0:
            lines.append("View: Player %d   [V] cycle" % spectator_view_player)
        else:
            lines.append("View: ALL   [V] cycle")
    for i in sim.players.size():
        var p: Player = sim.players[i]
        if p == null:
            continue
        var army: int = 0
        var structures: int = 0
        for e in sim.entities:
            if not e.active or e.owner_player != p.id or e.template == null:
                continue
            if String(e.template.id).begins_with("building_"):
                structures += 1
            elif e.template.id != &"resource_field" and e.template.locomotor_speed_fx > 0:
                army += 1
        var faction_suffix: String = ""
        if p.faction_id != &"":
            var fdef: FactionDef = Factions.get_faction(p.faction_id)
            if fdef != null:
                faction_suffix = " (%s)" % fdef.display_name
        lines.append("%s%s" % [p.name, faction_suffix])
        var producing: int = 0
        for e_prod in sim.entities:
            if not e_prod.active or e_prod.owner_player != p.id:
                continue
            for m_prod in e_prod.all_modules:
                if m_prod is ProductionUpdate:
                    producing += m_prod.queue.size()
        lines.append("  $%d   PWR %d/%d   army %d   bldg %d   prod %d   K:%d L:%d" % [
            p.credits, p.power_drain, p.power_generated, army, structures, producing, p.kills, p.losses])
    return "\n".join(lines)


func _write_autosave_snapshot() -> void:
    if sim == null or map_params == null:
        return
    var wrapper: Dictionary = {
        "map_seed": map_params.seed_value,
        "map_biome": String(map_params.biome_id),
        "map_cells": map_params.cells,
        "map_players": map_params.players,
        "ai_difficulty": ai_difficulty_level,
        "ai_personality": String(ai_personality_id),
        "opponents": opponents_count,
        "starting_credits": starting_credits,
        "crates": crates_enabled,
        "shroud_regrowth": shroud_regrowth_enabled,
        "team_match": team_match,
        "state": StateSnapshot.capture(sim),
    }
    DirAccess.make_dir_recursive_absolute("user://saves")
    var path: String = "user://saves/autosave_snapshot.json"
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f != null:
        f.store_string(JSON.stringify(wrapper))
        f.close()
        print("[game_world] Autosave snapshot written: %s (tick %d)" % [path, sim.tick_count])


# The snapshot a late joiner restores may have replaced the pre-populated
# world: re-resolve the local player's Construction Yard and make sure every
# restored entity has a view.
func _refresh_after_catchup() -> void:
    construction_yard_id = -1
    for e in sim.entities:
        if e.active and e.owner_player == local_player_id and e.template != null \
                and e.template.id == &"building_hq":
            construction_yard_id = e.id
            break
    _spawn_views_for_new_entities()
    _last_minimap_tick = -1000


# Take or release keyboard control of the first selected own mobile unit.
func _toggle_direct_control() -> void:
    if replay_mode or spectator_mode or sim == null:
        return
    if direct_control_id >= 0:
        _release_direct_control()
        return
    var ids: Array = _selected_own_mobile_ids()
    if ids.is_empty():
        return
    var e: Entity = sim.find_entity(int(ids[0]))
    if e == null or not e.active:
        return
    direct_control_id = e.id
    if hud != null:
        var unit_name: String = e.template.display_name if e.template != null else "unit"
        hud.set_control_hint("DIRECT CONTROL: %s — IJKL to steer, [T] to release" % unit_name)
    _play_click(_select_click_player)


func _release_direct_control() -> void:
    direct_control_id = -1
    if hud != null:
        hud.set_control_hint("")


# Direct control steering: held IJKL keys are converted into ordinary
# deterministic move commands for the controlled unit at a fixed cadence, so
# direct control is automatically lockstep-, replay- and save-safe. The unit
# keeps fighting through its normal combat module.
func _process_direct_control(delta: float) -> void:
    if replay_mode or spectator_mode or sim == null:
        return
    var e: Entity = sim.find_entity(direct_control_id)
    if e == null or not e.active:
        _release_direct_control()
        return
    _direct_control_timer += delta
    if _direct_control_timer < DIRECT_CONTROL_INTERVAL:
        return
    _direct_control_timer = 0.0
    var dx: float = 0.0
    var dz: float = 0.0
    if Input.is_key_pressed(KEY_I):
        dz -= 1.0
    if Input.is_key_pressed(KEY_K):
        dz += 1.0
    if Input.is_key_pressed(KEY_J):
        dx -= 1.0
    if Input.is_key_pressed(KEY_L):
        dx += 1.0
    if dx == 0.0 and dz == 0.0:
        return
    var dir := Vector2(dx, dz).normalized() * DIRECT_CONTROL_STEP_CELLS
    var tx: int = e.pos_x + int(round(dir.x * Fx.ONE))
    var ty: int = e.pos_y + int(round(dir.y * Fx.ONE))
    _queue_player_command({
        "type": Commands.CMD_MOVE,
        "execution_tick": sim.tick_count + 1,
        "sort_id": e.id,
        "entity_ids": [e.id],
        "target_x": tx,
        "target_y": ty,
        "spread": false,
    })


# ============================================================================
# Combat feedback, tracers, pause menu & minimap panning
# ============================================================================

func _world_pos_of(x_fx: int, y_fx: int, lift: float = 0.0) -> Vector3:
    var wx: float = float(x_fx) / Fx.ONE
    var wz: float = float(y_fx) / Fx.ONE
    return Vector3(wx, _terrain_height(wx, wz) + lift, wz)


func _position_visible(x_fx: int, y_fx: int) -> bool:
    if sim == null or sim.vision == null or _observer_full_view():
        return true
    var pid: int = _view_player_id()
    if pid <= 0:
        return true
    return sim.vision.is_visible(pid, x_fx >> 16, y_fx >> 16)


func _process_sim_events() -> void:
    if sim == null or sim.frame_events.is_empty():
        return
    for ev in sim.frame_events:
        var ex: int = int(ev.get("x", 0))
        var ey: int = int(ev.get("y", 0))
        var visible_here: bool = _position_visible(ex, ey)
        match ev.get("type"):
            SimulationServer.EVENT_FIRE:
                if not visible_here:
                    continue
                var pos: Vector3 = _world_pos_of(ex, ey, 0.15)
                var tgt: Vector3 = _world_pos_of(int(ev.get("tx", ex)), int(ev.get("ty", ey)), 0.15)
                Effects.muzzle_flash(self, pos, tgt)
                if game_audio != null:
                    game_audio.play_weapon(int(ev.get("damage_type", 0)), pos)
                var shooter: UnitView = unit_views.get(int(ev.get("attacker_id", -1)))
                if shooter != null and is_instance_valid(shooter):
                    shooter.face_point(tgt)
                    shooter.play_fire_recoil()
            SimulationServer.EVENT_IMPACT:
                if not visible_here:
                    continue
                var ipos: Vector3 = _world_pos_of(ex, ey, 0.15)
                var splash: int = int(ev.get("splash", 0))
                if splash > 0:
                    Effects.explosion(self, ipos, splash)
                    if game_audio != null:
                        game_audio.play_at(&"explosion", ipos, -1.0)
                    if camera != null and splash >= 2:
                        camera.add_shake(0.18 + float(splash) * 0.08)
                else:
                    Effects.impact_spark(self, ipos)
                    if game_audio != null:
                        game_audio.play_at(&"impact", ipos, -8.0)
            SimulationServer.EVENT_DEATH:
                _handle_death_event(ev, visible_here)
            SimulationServer.EVENT_PLACED:
                if visible_here:
                    var ppos: Vector3 = _world_pos_of(ex, ey, 0.1)
                    var tmpl_p: UnitTemplate = Templates.get_template(ev.get("template", &""))
                    Effects.build_dust(self, ppos, float(tmpl_p.footprint) if tmpl_p != null else 2.0)
                    if game_audio != null:
                        game_audio.play_at(&"place", ppos, -2.0)
            SimulationServer.EVENT_UNIT_READY:
                if int(ev.get("owner", 0)) == local_player_id and game_audio != null \
                        and not replay_mode and not spectator_mode:
                    game_audio.play_ui(&"unit_ready", -5.0)
            SimulationServer.EVENT_BUILDING_READY:
                if int(ev.get("owner", 0)) == local_player_id and game_audio != null \
                        and not replay_mode and not spectator_mode:
                    game_audio.play_ui(&"construction_done", -4.0)
            SimulationServer.EVENT_SUPERWEAPON:
                if hud != null and not spectator_mode:
                    hud.set_alert(Locale.t("SUPERWEAPON LAUNCH DETECTED"))
                    _alert_clear_ms = Time.get_ticks_msec() + 6000
                    _attack_ping_cell = Vector2i(ex >> 16, ey >> 16)
                    _attack_ping_until_tick = sim.tick_count + 180
                    _last_attack_pos = _world_pos_of(ex, ey, 0.0)
                    _has_attack_alert = true
                if game_audio != null and not replay_mode and not spectator_mode:
                    game_audio.play_ui(&"under_attack", 0.0)
                if camera != null:
                    camera.add_shake(0.8)


func _handle_death_event(ev: Dictionary, visible_here: bool) -> void:
    var dead_id: int = int(ev.get("id", -1))
    var t_str: String = String(ev.get("template", &""))
    var is_structure: bool = t_str.begins_with("building_")
    var silent: bool = bool(ev.get("silent", false))
    var pos: Vector3 = _world_pos_of(int(ev.get("x", 0)), int(ev.get("y", 0)), 0.15)
    if visible_here and not silent and t_str != "resource_field" and t_str != "crate" and t_str != "husk":
        Effects.death_blast(self, pos, is_structure)
        if is_structure:
            Effects.scorch_mark(self, pos, 2.4)
            if camera != null:
                camera.add_shake(0.35)
        if game_audio != null:
            game_audio.play_at(&"explosion", pos, 0.0 if is_structure else -4.0)
    var view: UnitView = unit_views.get(dead_id)
    if view != null and is_instance_valid(view):
        if is_structure and not visible_here and sim.vision != null and not _observer_full_view():
            _ghost_views[dead_id] = view
        elif visible_here and not silent and t_str != "resource_field" and t_str != "crate":
            view.play_death()
        else:
            view.queue_free()
    unit_views.erase(dead_id)
    selected_ids.erase(dead_id)


func _update_ghost_views() -> void:
    if sim == null or sim.vision == null:
        for gid in _ghost_views.keys():
            var v0: UnitView = _ghost_views[gid]
            if v0 != null and is_instance_valid(v0):
                v0.queue_free()
        _ghost_views.clear()
        return
    var view_pid: int = _view_player_id()
    var stale: Array = []
    for gid in _ghost_views.keys():
        var keep: bool = view_pid > 0 and sim.vision.is_ghost_known(view_pid, int(gid))
        if not keep:
            var v: UnitView = _ghost_views[gid]
            if v != null and is_instance_valid(v):
                v.queue_free()
            stale.append(gid)
    for gid2 in stale:
        _ghost_views.erase(gid2)


func _update_tracers() -> void:
    if sim == null:
        return
    var needed: int = 0
    for p in sim.projectiles:
        if not (p is Dictionary) or not p.has("source_x") or not p.has("launch_tick"):
            continue
        var launch: int = int(p["launch_tick"])
        var impact: int = int(p["impact_tick"])
        if impact <= launch:
            continue
        if not _position_visible(int(p["x"]), int(p["y"])):
            continue
        var span: float = float(impact - launch)
        var t: float = clampf(
            (float(sim.tick_count - launch) + float(accumulator_us) / float(TICK_INTERVAL_US)) / span,
            0.0, 1.0)
        var src: Vector3 = _world_pos_of(int(p["source_x"]), int(p["source_y"]), 0.55)
        var dst: Vector3 = _world_pos_of(int(p["x"]), int(p["y"]), 0.35)
        var pos: Vector3 = src.lerp(dst, t)
        if int(p.get("splash_radius_cells", 0)) > 0:
            pos.y += sin(t * PI) * 2.2
        if needed >= _tracers.size():
            var tracer = Effects.Tracer.new()
            add_child(tracer)
            _tracers.append(tracer)
        var node = _tracers[needed]
        node.visible = true
        node.position = pos
        if pos.distance_squared_to(dst) > 0.0004:
            node.look_at(dst, Vector3.UP)
        needed += 1
    for i in range(needed, _tracers.size()):
        _tracers[i].visible = false


func _toggle_pause_menu() -> void:
    if hud == null:
        return
    if hud.is_pause_menu_open():
        _on_resume_pressed()
        return
    if not net_mode:
        paused = true
    var note: String = ""
    if net_mode:
        note = "Multiplayer match — the simulation keeps running for all players."
    elif replay_mode:
        note = "Replay paused."
    hud.show_pause_menu(true, note, not net_mode)
    hud.set_speed_label("GAME SPEED: %.1fx" % float(GAME_SPEEDS[game_speed_index]))


func _on_resume_pressed() -> void:
    paused = false
    if hud != null:
        hud.show_pause_menu(false)


func _on_quit_pressed() -> void:
    _save_replay()
    get_tree().quit()


func _on_speed_pressed() -> void:
    game_speed_index = (game_speed_index + 1) % GAME_SPEEDS.size()
    if hud != null:
        hud.set_speed_label("GAME SPEED: %.1fx" % float(GAME_SPEEDS[game_speed_index]))


func _on_minimap_clicked(norm_pos: Vector2) -> void:
    if camera == null or map_data == null:
        return
    camera.focus = Vector3(
        norm_pos.x * float(map_data.width), 0.0, norm_pos.y * float(map_data.height))
    camera._apply_transform()


func _register_attack_alert(world_pos: Vector3, cell_x: int, cell_y: int) -> void:
    if replay_mode or spectator_mode:
        return
    _last_attack_pos = world_pos
    _has_attack_alert = true
    _attack_ping_cell = Vector2i(cell_x, cell_y)
    _attack_ping_until_tick = sim.tick_count + 150
    _alert_clear_ms = Time.get_ticks_msec() + 5000
    if hud != null:
        hud.set_alert(Locale.t("BASE UNDER ATTACK   [Space] to view"))
    if game_audio != null:
        game_audio.play_ui(&"under_attack", 0.0)


func _select_all_military() -> void:
    if sim == null or replay_mode or spectator_mode:
        return
    _deselect_all()
    var picked: int = 0
    for e in sim.entities:
        if not e.active or e.owner_player != local_player_id or e.template == null:
            continue
        if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
            continue
        if e.template.locomotor_speed_fx <= 0 or e.template.id == &"harvester":
            continue
        if e.template.primary_weapon == null or e.template.primary_weapon.primary_damage <= 0:
            continue
        if unit_views.has(e.id) and is_instance_valid(unit_views[e.id]) and unit_views[e.id].visible:
            _select(e.id)
            picked += 1
    if picked > 0:
        _play_click(_select_click_player)
        if game_audio != null:
            game_audio.acknowledge_select()


func _center_on_base() -> void:
    if sim == null or camera == null:
        return
    for e in sim.entities:
        if e.active and e.owner_player == local_player_id and e.template != null \
                and e.template.id == &"building_hq":
            camera.focus = Vector3(float(e.pos_x) / Fx.ONE, 0.0, float(e.pos_y) / Fx.ONE)
            camera._apply_transform()
            return


func _on_play_again_pressed() -> void:
    if not _restartable_config.is_empty():
        GameSettings.restart_config = _restartable_config.duplicate(true)
    get_tree().reload_current_scene()


func _on_main_menu_pressed() -> void:
    GameSettings.force_menu = true
    GameSettings.restart_config = {}
    get_tree().reload_current_scene()


func _issue_stop() -> void:
    if replay_mode:
        return
    if sim == null or selected_ids.is_empty():
        return
    var ids: Array = []
    for id in selected_ids.keys():
        if int(entity_owner.get(id, 0)) != local_player_id:
            continue
        var t_str: String = String(entity_types.get(id, &""))
        if t_str.begins_with("building_") or t_str == "resource_field":
            continue
        ids.append(int(id))
    if ids.is_empty():
        return
    ids.sort()
    _queue_player_command({
        "type": Commands.CMD_STOP,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "entity_ids": ids,
    })
    _play_click(_select_click_player)


func _recall_group(group: int) -> void:
    var ids: Array = control_groups.get(group, [])
    if ids.is_empty():
        return
    if not Input.is_key_pressed(KEY_SHIFT):
        _deselect_all()
    for id in ids:
        if unit_views.has(id) and is_instance_valid(unit_views[id]):
            _select(int(id))
    var now: float = Time.get_ticks_msec() / 1000.0
    if _last_recall_group == group and now - _last_recall_time < 0.5 and not selected_ids.is_empty():
        var sum := Vector3.ZERO
        var n: int = 0
        for id in selected_ids.keys():
            var v: UnitView = unit_views.get(id)
            if v != null and is_instance_valid(v):
                sum += v.position
                n += 1
        if n > 0 and camera != null:
            camera.focus = Vector3(sum.x / n, 0.0, sum.z / n)
            camera._apply_transform()
    _last_recall_group = group
    _last_recall_time = now


func _handle_left_click(mouse_pos: Vector2) -> void:
    var hit := _raycast_mouse(mouse_pos, UNIT_LAYER | GROUND_LAYER)
    if hit.is_empty():
        if not Input.is_key_pressed(KEY_SHIFT):
            _deselect_all()
        return
    var collider: Object = hit.collider
    if collider != null and collider.has_meta("entity_id"):
        if not Input.is_key_pressed(KEY_SHIFT):
            _deselect_all()
        var picked_id: int = int(collider.get_meta("entity_id"))
        _select(picked_id)
        _play_click(_select_click_player)
        if game_audio != null and int(entity_owner.get(picked_id, 0)) == local_player_id \
                and not String(entity_types.get(picked_id, &"")).begins_with("building_"):
            game_audio.acknowledge_select()
    else:
        if not Input.is_key_pressed(KEY_SHIFT):
            _deselect_all()


func _handle_right_click(mouse_pos: Vector2) -> void:
    if replay_mode:
        return
    if selected_ids.is_empty() or sim == null:
        return
    var hit := _raycast_mouse(mouse_pos, GROUND_LAYER | UNIT_LAYER)
    if hit.is_empty():
        return
    var target_world: Vector3 = hit.position
    var tx: int = int(round(target_world.x * Fx.ONE))
    var ty: int = int(round(target_world.z * Fx.ONE))

    var hit_collider: Object = hit.get("collider")
    if hit_collider != null and hit_collider.has_meta("entity_id"):
        var hit_id: int = int(hit_collider.get_meta("entity_id"))
        # Resource field: selected own harvesters are assigned to it.
        if entity_types.get(hit_id, &"") == &"resource_field":
            var harvester_ids: Array = []
            for sel_hid in selected_ids.keys():
                if int(entity_owner.get(sel_hid, 0)) != local_player_id:
                    continue
                if entity_types.get(sel_hid, &"") == &"harvester":
                    harvester_ids.append(int(sel_hid))
            if not harvester_ids.is_empty():
                harvester_ids.sort()
                _queue_player_command({
                    "type": Commands.CMD_ASSIGN_HARVEST,
                    "execution_tick": sim.tick_count + 1,
                    "sort_id": hit_id,
                    "field_id": hit_id,
                    "entity_ids": harvester_ids,
                })
                if game_audio != null:
                    game_audio.acknowledge_move()
                _play_click(_move_click_player)
                return
        # Garrisonable structure: selected own infantry move in.
        var hit_tmpl: UnitTemplate = Templates.get_template(entity_types.get(hit_id, &""))
        if hit_tmpl != null and hit_tmpl.garrison_capacity > 0 \
                and (int(entity_owner.get(hit_id, 0)) == 0 or int(entity_owner.get(hit_id, 0)) == local_player_id):
            var garrison_ids: Array = []
            for sel_gid in selected_ids.keys():
                if int(entity_owner.get(sel_gid, 0)) != local_player_id:
                    continue
                var sel_gt: UnitTemplate = Templates.get_template(entity_types.get(sel_gid, &""))
                if sel_gt != null and sel_gt.armor_class == ArmorClass.INFANTRY:
                    garrison_ids.append(int(sel_gid))
            if not garrison_ids.is_empty():
                garrison_ids.sort()
                _queue_player_command({
                    "type": Commands.CMD_GARRISON,
                    "execution_tick": sim.tick_count + 1,
                    "sort_id": hit_id,
                    "structure_id": hit_id,
                    "entity_ids": garrison_ids,
                })
                if game_audio != null:
                    game_audio.acknowledge_move()
                _play_click(_move_click_player)
                return
        if (entity_types.get(hit_id, &"") == &"transport_helo" or entity_types.get(hit_id, &"") == &"naval_transport") \
                and int(entity_owner.get(hit_id, 0)) == local_player_id:
            var infantry_ids: Array = []
            for sel_id in selected_ids.keys():
                if int(entity_owner.get(sel_id, 0)) != local_player_id:
                    continue
                var sel_tmpl: UnitTemplate = Templates.get_template(entity_types.get(sel_id, &""))
                if sel_tmpl != null and sel_tmpl.armor_class == ArmorClass.INFANTRY:
                    infantry_ids.append(int(sel_id))
            if not infantry_ids.is_empty():
                infantry_ids.sort()
                _queue_player_command({
                    "type": Commands.CMD_LOAD_TRANSPORT,
                    "execution_tick": sim.tick_count + 1,
                    "sort_id": hit_id,
                    "transport_id": hit_id,
                    "entity_ids": infantry_ids,
                })
                if game_audio != null:
                    game_audio.acknowledge_move()
                _play_click(_move_click_player)
                return

    var mobile_ids: Array = []
    var rally_building_ids: Array = []
    for id in selected_ids.keys():
        if int(entity_owner.get(id, 0)) != local_player_id:
            continue
        var t: StringName = entity_types.get(id, &"")
        var t_str: String = String(t)
        if t == &"resource_field":
            continue
        if t_str.begins_with("building_"):
            if t == &"building_barracks" or t == &"building_war_factory" or t == &"building_airfield":
                rally_building_ids.append(int(id))
            continue
        mobile_ids.append(int(id))

    if not mobile_ids.is_empty():
        mobile_ids.sort()
        var attack_move: bool = Input.is_key_pressed(KEY_A)
        var patrol: bool = Input.is_key_pressed(KEY_P)
        var queued: bool = Input.is_key_pressed(KEY_SHIFT)
        var cmd_type: int = Commands.CMD_MOVE
        if patrol:
            cmd_type = Commands.CMD_PATROL
        elif attack_move:
            cmd_type = Commands.CMD_ATTACK_MOVE
        _queue_player_command({
            "type": cmd_type,
            "execution_tick": sim.tick_count + 1,
            "sort_id": sim.tick_count * 1000 + mobile_ids.size(),
            "entity_ids": mobile_ids,
            "target_x": tx,
            "target_y": ty,
            "spread": mobile_ids.size() > 1,
            "queued": queued,
        })
        if game_audio != null:
            game_audio.acknowledge_move()
    elif not rally_building_ids.is_empty():
        rally_building_ids.sort()
        for fid in rally_building_ids:
            _queue_player_command({
                "type": Commands.CMD_SET_RALLY,
                "execution_tick": sim.tick_count + 1,
                "sort_id": fid,
                "building_id": fid,
                "target_x": tx,
                "target_y": ty,
            })
    else:
        return

    var marker := MoveMarker.new()
    marker.position = Vector3(target_world.x, target_world.y + 0.06, target_world.z)
    add_child(marker)
    _play_click(_move_click_player)


func _finish_box_select(start: Vector2, end: Vector2) -> void:
    var rect := Rect2(start, end - start).abs()
    if not Input.is_key_pressed(KEY_SHIFT):
        _deselect_all()
    if camera == null:
        return
    var picked: int = 0
    for id in unit_views.keys():
        var view: UnitView = unit_views[id]
        if not is_instance_valid(view):
            continue
        var t: StringName = entity_types.get(id, &"")
        var t_str: String = String(t)
        if t_str.begins_with("building_") or t == &"resource_field":
            continue
        var screen_pos: Vector2 = camera.unproject_position(view.global_position)
        if rect.has_point(screen_pos):
            _select(id)
            picked += 1
    if picked > 0:
        _play_click(_select_click_player)


func _raycast_mouse(screen_pos: Vector2, mask: int) -> Dictionary:
    if camera == null:
        return {}
    var origin: Vector3 = camera.project_ray_origin(screen_pos)
    var direction: Vector3 = camera.project_ray_normal(screen_pos)
    var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 800.0)
    query.collision_mask = mask
    return get_world_3d().direct_space_state.intersect_ray(query)


func _select(entity_id: int) -> void:
    if not unit_views.has(entity_id):
        return
    if not unit_views[entity_id].visible:
        return
    selected_ids[entity_id] = true
    unit_views[entity_id].set_selected(true)


func _deselect_all() -> void:
    for id in selected_ids.keys():
        var v: UnitView = unit_views.get(id)
        if v != null:
            v.set_selected(false)
    selected_ids.clear()


# ============================================================================
# Snapshot -> views
# ============================================================================

func _interpolate_views(alpha_fx: int) -> void:
    if prev_snapshot == null or curr_snapshot == null:
        return
    var prev_pos: Dictionary = {}
    var prev_health: Dictionary = {}
    for ent in prev_snapshot.entities:
        prev_pos[ent.id] = [ent.pos_x, ent.pos_y]
        prev_health[ent.id] = ent.health
    var alive_ids: Dictionary = {}
    for ent in curr_snapshot.entities:
        alive_ids[ent.id] = true
        var view: UnitView = unit_views.get(ent.id)
        if view == null:
            continue
        var pp = prev_pos.get(ent.id, [ent.pos_x, ent.pos_y])
        var ix: int = pp[0] + Fx.mul(ent.pos_x - pp[0], alpha_fx)
        var iy: int = pp[1] + Fx.mul(ent.pos_y - pp[1], alpha_fx)
        var wx: float = float(ix) / Fx.ONE
        var wz: float = float(iy) / Fx.ONE
        var rest: float = entity_y.get(ent.id, 0.3)
        view.position = Vector3(wx, _terrain_height(wx, wz) + rest, wz)
        var moved_dx: int = ent.pos_x - pp[0]
        var moved_dy: int = ent.pos_y - pp[1]
        if moved_dx != 0 or moved_dy != 0:
            view.set_heading(atan2(-float(moved_dx), -float(moved_dy)))
        view.set_moving(moved_dx != 0 or moved_dy != 0)
        var tmpl_v: UnitTemplate = Templates.get_template(entity_types.get(ent.id, &""))
        if tmpl_v != null and tmpl_v.max_health > 0:
            view.set_health_ratio(float(ent.health) / float(tmpl_v.max_health))
        view.set_rank(int(ent.get("rank", 0)))
        if ent.health < int(prev_health.get(ent.id, ent.health)) \
                and int(entity_owner.get(ent.id, 0)) == local_player_id \
                and String(entity_types.get(ent.id, &"")).begins_with("building_"):
            _register_attack_alert(view.position, ent.pos_x >> 16, ent.pos_y >> 16)
        if _observer_full_view() or sim.vision == null:
            view.visible = true
        else:
            var view_pid: int = _view_player_id()
            var owner_id: int = entity_owner.get(ent.id, 0)
            if owner_id == view_pid:
                view.visible = true
            else:
                var vcx: int = ix >> 16
                var vcy: int = iy >> 16
                if owner_id == 0:
                    view.visible = sim.vision.is_explored(view_pid, vcx, vcy)
                else:
                    var t_id: StringName = entity_types.get(ent.id, &"")
                    var tmpl: UnitTemplate = Templates.get_template(t_id)
                    var shown: bool = sim.vision.is_visible(view_pid, vcx, vcy)
                    if shown and tmpl != null and tmpl.is_stealthy:
                        var ent_obj: Entity = sim.find_entity(ent.id)
                        shown = ent_obj != null and sim.is_detected(ent_obj, view_pid)
                    if not shown and String(t_id).begins_with("building_"):
                        shown = sim.vision.is_ghost_known(view_pid, ent.id)
                    view.visible = shown
    for id in unit_views.keys():
        if not alive_ids.has(id) and unit_views[id].visible:
            unit_views[id].visible = false


func _spawn_views_for_new_entities() -> void:
    for e in sim.entities:
        if unit_views.has(e.id):
            continue
        if e.template == null:
            continue
        var t: StringName = e.template.id
        entity_types[e.id] = t
        entity_owner[e.id] = e.owner_player
        var vis: Dictionary = UNIT_VISUAL.get(t, {})
        entity_y[e.id] = float(vis.get("y", 0.3))
        _spawn_view(e, t, e.owner_player)


# ============================================================================
# Sim construction (from MapData)
# ============================================================================

func _build_sim_and_world() -> void:
    sim = SimulationServer.new(0xC0FFEE12345678)
    sim.map_crc_value = map_data.map_crc()
    sim.setup_pathfinding(map_data)
    sim.setup_visibility(map_data)

    var applied_mods: Array = ModLoader.apply_all()
    if not applied_mods.is_empty():
        print("[game_world] Mods applied: %s" % ", ".join(applied_mods))

    if campaign_mission_id != &"" and Campaign.get_mission(campaign_mission_id) != null:
        Campaign.setup_mission(campaign_mission_id, sim, map_data)
        for e_hq in sim.entities:
            if e_hq.owner_player == local_player_id and e_hq.template != null \
                    and e_hq.template.id == &"building_hq":
                construction_yard_id = e_hq.id
                break
        if replay_mode and loaded_replay != null:
            loaded_replay.apply_to(sim)
        if load_mode and loaded_save != null:
            loaded_save.apply_to(sim)
            for _ff in loaded_save.final_tick:
                sim.step()
            print("[game_world] Save resumed at tick %d" % sim.tick_count)
        if not load_mode or sim.tick_count == 0:
            sim.step()
        _spawn_views_for_new_entities()
        prev_snapshot = sim.latest_snapshot
        curr_snapshot = prev_snapshot
        return

    sim.register_player(1, 5000, "Blue Force")
    sim.register_player(2, 5000, "Red Force")

    if net_mode:
        # Faction 2 is the remote human player; no AI brain in a network match.
        pass
    else:
        if not replay_mode and not load_mode and OS.has_environment("PC_AI_DIFFICULTY"):
            ai_difficulty_level = AIDifficulty.from_string(OS.get_environment("PC_AI_DIFFICULTY"))
        if not replay_mode and not load_mode and OS.has_environment("PC_AI_PERSONALITY"):
            ai_personality_id = AIPersonalities.from_string(OS.get_environment("PC_AI_PERSONALITY"))
        sim.register_ai_player(2, ai_difficulty_level, ai_personality_id)

    if not net_mode:
        if player_faction_id != &"":
            sim.set_player_faction(1, player_faction_id)
        if ai_faction_id != &"":
            sim.set_player_faction(2, ai_faction_id)

    # Number of factions in this match: 1 human + N AI opponents in single
    # player (clamped to the generated spawn count), exactly the human player
    # count in LAN matches.
    var faction_count: int = 2
    if net_mode:
        faction_count = clampi(net_player_count, 2, map_data.spawn_points.size())
    else:
        faction_count = clampi(opponents_count + 1, 2, map_data.spawn_points.size())
    # Per-faction presentation bookkeeping must exist for every faction.
    for pid_init in range(1, faction_count + 1):
        if not factory_ids.has(pid_init):
            factory_ids[pid_init] = []
        if not army_ids.has(pid_init):
            army_ids[pid_init] = []
    # Apply the starting-credit option and register any extra AI factions.
    for pid in range(1, faction_count + 1):
        var existing: Player = sim.get_player(pid)
        if existing == null:
            sim.register_player(pid, starting_credits, FACTION_NAMES.get(pid, "Force %d" % pid))
        else:
            existing.credits = starting_credits
            existing.name = FACTION_NAMES.get(pid, existing.name)
        if not net_mode and pid >= 3:
            sim.register_ai_player(pid, ai_difficulty_level, ai_personality_id)
            if ai_faction_id != &"":
                sim.set_player_faction(pid, ai_faction_id)

    var spawn_a := Vector2(float(map_data.spawn_points[0]["cx"]), float(map_data.spawn_points[0]["cy"]))
    var spawn_b := Vector2(float(map_data.spawn_points[1]["cx"]), float(map_data.spawn_points[1]["cy"]))

    # Bases at the generated spawn points (layout A for the human, B for AIs).
    for entry in BUILDING_LAYOUT_A:
        _spawn_entity(entry[0], spawn_a + Vector2(entry[1], entry[2]), 1)
    for pid2 in range(2, faction_count + 1):
        var sp2 := Vector2(float(map_data.spawn_points[pid2 - 1]["cx"]), float(map_data.spawn_points[pid2 - 1]["cy"]))
        for entry2 in BUILDING_LAYOUT_B:
            _spawn_entity(entry2[0], sp2 + Vector2(entry2[1], entry2[2]), pid2)

    # The local player's HQ doubles as the Construction Yard for the build sidebar.
    for e_hq in sim.entities:
        if e_hq.owner_player == local_player_id and e_hq.template != null and e_hq.template.id == &"building_hq":
            construction_yard_id = e_hq.id
            break

    # Resource fields from the generator (per-field credits include biome richness).
    for f in map_data.resource_fields:
        var pos := Vector2(float(int(f["cx"])), float(int(f["cy"])))
        var e: Entity = _spawn_entity(&"resource_field", pos, 0)
        if e != null:
            sim.set_resource_field_credits(e.id, int(f["credits"]))

    # Harvesters near each refinery; they find the nearest field on their own.
    _spawn_entity(&"harvester", spawn_a + Vector2(10,  2), 1)
    _spawn_entity(&"harvester", spawn_a + Vector2(10, -2), 1)
    for pid3 in range(2, faction_count + 1):
        var sp3 := Vector2(float(map_data.spawn_points[pid3 - 1]["cx"]), float(map_data.spawn_points[pid3 - 1]["cy"]))
        _spawn_entity(&"harvester", sp3 + Vector2(-10, -2), pid3)
        _spawn_entity(&"harvester", sp3 + Vector2(-10,  2), pid3)

    # Starting armies around each base.
    var rng := RandomNumberGenerator.new()
    rng.seed = 0x1337C0DE
    for i in STARTING_UNITS_PER_FACTION:
        var t: StringName = STARTING_UNIT_TYPES[i % STARTING_UNIT_TYPES.size()]
        var off := Vector2(rng.randf_range(6.0, 14.0), rng.randf_range(-6.0, 10.0))
        var ea: Entity = _spawn_entity(t, spawn_a + off, 1)
        if ea != null:
            army_ids[1].append(ea.id)
    for pid4 in range(2, faction_count + 1):
        var sp4 := Vector2(float(map_data.spawn_points[pid4 - 1]["cx"]), float(map_data.spawn_points[pid4 - 1]["cy"]))
        for i in STARTING_UNITS_PER_FACTION:
            var t: StringName = STARTING_UNIT_TYPES[i % STARTING_UNIT_TYPES.size()]
            var off := Vector2(-rng.randf_range(6.0, 14.0), -rng.randf_range(-6.0, 10.0))
            var eb: Entity = _spawn_entity(t, sp4 + off, pid4)
            if eb != null and army_ids.has(pid4):
                army_ids[pid4].append(eb.id)

    # Catalogue factories per faction (kept for potential debugging/inspection).
    for e2 in sim.entities:
        var tid: StringName = e2.template.id if e2.template != null else &""
        if tid == &"building_barracks" or tid == &"building_war_factory" or tid == &"building_airfield":
            factory_ids[e2.owner_player].append(e2.id)
            factory_produces_idx[e2.id] = 0

    # No scripted support: the human plays through the command panels
    # (construction sidebar, per-factory production, upgrades, sell/repair)
    # while faction 2 plays through the skirmish AI. The match is decided by
    # the players, not by a script.

    # Optional crates scattered deterministically from the map seed.
    if crates_enabled:
        _scatter_crates()
        sim.crate_respawn_enabled = true

    _scatter_outposts()

    if team_match and not net_mode and faction_count >= 4:
        sim.set_alliance(1, 2)
        sim.set_alliance(3, 4)

    # LAN team pairing: players 1+2 vs 3+4 when the host enabled it.
    if net_mode and net_lan_teams:
        if faction_count >= 3:
            sim.set_alliance(1, 2)
        if faction_count >= 4:
            sim.set_alliance(3, 4)

    # Optional shroud regrowth match rule.
    if shroud_regrowth_enabled and sim.vision != null:
        sim.vision.shroud_regrowth = true

    # Replay playback: feed the recorded command stream into the fresh sim.
    if replay_mode and loaded_replay != null:
        loaded_replay.apply_to(sim)

    # Saved-game resume: apply the recorded commands, fast-forward to the tick
    # the save was taken at, then hand control back to the player.
    if load_mode and loaded_save != null:
        loaded_save.apply_to(sim)
        for _ff in loaded_save.final_tick:
            sim.step()
        print("[game_world] Save resumed at tick %d" % sim.tick_count)

    # Instant snapshot load: replace the freshly built world with the saved one.
    if snapshot_load_mode and not loaded_snapshot.is_empty():
        StateSnapshot.restore_into(sim, loaded_snapshot.get("state", {}))
        for old_view in unit_views.values():
            if old_view != null and is_instance_valid(old_view):
                old_view.queue_free()
        unit_views.clear()
        entity_types.clear()
        entity_owner.clear()
        entity_y.clear()
        selected_ids.clear()
        _ghost_views.clear()
        construction_yard_id = -1
        for e_hq2 in sim.entities:
            if e_hq2.active and e_hq2.owner_player == local_player_id and e_hq2.template != null \
                    and e_hq2.template.id == &"building_hq":
                construction_yard_id = e_hq2.id
                break
        _spawn_views_for_new_entities()
        print("[game_world] Snapshot restored at tick %d" % sim.tick_count)

    # Network match: wrap the sim in the lockstep session. From here on player
    # commands flow through the session and the sim only advances when the
    # bundle for the next tick is available on every peer.
    if net_mode and net_transport != null:
        var remotes: Array = net_transport.peer_ids() if net_is_host else [NetTransport.HOST_PEER_ID]
        net_session = LockstepSession.new(sim, net_transport, net_is_host, remotes)
        if net_is_host:
            # Only wait for ready signals when human opponents were assigned.
            net_ready_count = 0
            net_ready_peers.clear()
            net_peer_ready = net_player_count <= 1
        else:
            # Every joiner asks for the bundle history: empty at a fresh start
            # (harmless), the full catch-up stream after a late join/reconnect.
            net_session.request_catchup()
            if local_player_id >= 2 and not net_late_join:
                net_transport.send(NetTransport.HOST_PEER_ID, {"t": "ready"})
            net_peer_ready = true
            if net_late_join:
                net_catching_up = true

    # Prime snapshots. A resumed save's fast-forward already produced a fresh
    # snapshot; every other path (and a zero-tick save, which fast-forwards
    # nothing) takes the priming step so a real snapshot always exists before
    # the first render frame.
    if not load_mode or sim.tick_count == 0:
        sim.step()
    prev_snapshot = sim.latest_snapshot
    curr_snapshot = prev_snapshot


func _spawn_entity(type_id: StringName, pos: Vector2, owner_id: int) -> Entity:
    var tmpl: UnitTemplate = Templates.get_template(type_id)
    if tmpl == null:
        return null
    var e: Entity = sim.spawn(tmpl, Fx.from_int(int(pos.x)), Fx.from_int(int(pos.y)), owner_id)
    entity_types[e.id] = type_id
    entity_owner[e.id] = owner_id
    var vis: Dictionary = UNIT_VISUAL.get(type_id, {})
    entity_y[e.id] = float(vis.get("y", 0.3))
    _spawn_view(e, type_id, owner_id)
    return e


func _scatter_crates() -> void:
    if map_data == null or sim == null:
        return
    var crate_rng := DetRng.new(map_data.seed_value ^ 0x00C0FFEE)
    var placed: int = 0
    var attempts: int = 0
    while placed < 8 and attempts < 200:
        attempts += 1
        var cx: int = crate_rng.next_int(4, map_data.width - 4)
        var cy: int = crate_rng.next_int(4, map_data.height - 4)
        if not map_data.is_passable(cx, cy):
            continue
        var too_close: bool = false
        for sp in map_data.spawn_points:
            var dx: int = int(sp["cx"]) - cx
            var dy: int = int(sp["cy"]) - cy
            if dx * dx + dy * dy < 18 * 18:
                too_close = true
                break
        if too_close:
            continue
        _spawn_entity(&"crate", Vector2(float(cx), float(cy)), 0)
        placed += 1


func _scatter_outposts() -> void:
    if map_data == null or sim == null:
        return
    var outpost_tmpl: UnitTemplate = Templates.get_template(&"building_outpost")
    if outpost_tmpl == null:
        return
    var rng_o := DetRng.new(map_data.seed_value ^ 0x000B57A0)
    var placed: int = 0
    var attempts: int = 0
    while placed < 4 and attempts < 200:
        attempts += 1
        var cx: int = rng_o.next_int(6, map_data.width - 8)
        var cy: int = rng_o.next_int(6, map_data.height - 8)
        var clear: bool = true
        for dy in 2:
            for dx in 2:
                if map_data.get_terrain(cx + dx, cy + dy) != MapData.CELL_CLEAR:
                    clear = false
        if not clear:
            continue
        if sim.path_grid != null and not sim.path_grid.is_passable_cell(cx, cy):
            continue
        var too_close: bool = false
        for sp in map_data.spawn_points:
            var dxs: int = int(sp["cx"]) - cx
            var dys: int = int(sp["cy"]) - cy
            if dxs * dxs + dys * dys < 22 * 22:
                too_close = true
                break
        if too_close:
            continue
        _spawn_entity(&"building_outpost", Vector2(float(cx + 1), float(cy + 1)), 0)
        placed += 1


func _spawn_view(e: Entity, type_id: StringName, owner_id: int) -> void:
    var view := UnitView.new()
    view.entity_id = e.id
    var vis: Dictionary = UNIT_VISUAL.get(type_id, {})
    view.scale_mult  = float(vis.get("scale", 0.6))
    view.ring_radius = float(vis.get("ring", 0.55))
    view.faction_color = FACTION_COLORS.get(owner_id, Color(0.5, 0.5, 0.5))
    view.is_building = String(type_id).begins_with("building_") or type_id == &"resource_field"
    var anim_tmpl: UnitTemplate = Templates.get_template(type_id)
    if view.is_building:
        view.unit_class = &"building"
    elif anim_tmpl != null and anim_tmpl.is_aircraft:
        view.unit_class = &"aircraft"
    elif anim_tmpl != null and anim_tmpl.is_naval:
        view.unit_class = &"naval"
    elif anim_tmpl != null and anim_tmpl.armor_class == ArmorClass.INFANTRY:
        view.unit_class = &"infantry"
    else:
        view.unit_class = &"vehicle"
    if type_id == &"resource_field":
        view.mesh_scene = resource_mesh
    else:
        view.mesh_scene = mesh_cache.get(type_id, null)
    add_child(view)
    var wx: float = float(e.pos_x) / Fx.ONE
    var wz: float = float(e.pos_y) / Fx.ONE
    view.position = Vector3(wx, _terrain_height(wx, wz) + entity_y.get(e.id, 0.3), wz)
    if game_started and not net_catching_up and sim != null and sim.tick_count > 5:
        view.play_spawn_rise()
    unit_views[e.id] = view


func _total_build_queue(player_id: int) -> int:
    var total: int = 0
    for e in sim.entities:
        if e.owner_player != player_id:
            continue
        for m in e.all_modules:
            if m is ProductionUpdate:
                total += m.queue.size()
                break
    return total


# ============================================================================
# Construction sidebar + build placement (Part 11)
# ============================================================================

func _find_construction_module() -> ConstructionUpdate:
    if sim == null or construction_yard_id < 0:
        return null
    var yard: Entity = sim.find_entity(construction_yard_id)
    if yard == null or not yard.active:
        return null
    for m in yard.all_modules:
        if m is ConstructionUpdate:
            return m
    return null


func _own_construction_yards() -> Array:
    var out: Array = []
    if sim == null:
        return out
    for e in sim.entities:
        if not e.active or e.owner_player != local_player_id or e.template == null:
            continue
        if not String(e.template.id).begins_with("building_"):
            continue
        for m in e.all_modules:
            if m is ConstructionUpdate:
                out.append([e, m])
                break
    return out


func _update_build_menu_ui() -> void:
    if hud == null:
        return
    var yards: Array = _own_construction_yards()
    var p1: Player = sim.get_player(local_player_id)
    if yards.is_empty() or p1 == null:
        hud.update_build_menu("No Construction Yard", false, false, {})
        return
    var status: String = "Idle — select a structure"
    if yards.size() > 1:
        status = "Idle — %d construction yards" % yards.size()
    var show_place: bool = false
    var show_cancel: bool = false
    var any_idle: bool = false
    for pair in yards:
        var cu: ConstructionUpdate = pair[1]
        if not cu.is_busy():
            any_idle = true
    for pair2 in yards:
        var cu2: ConstructionUpdate = pair2[1]
        if cu2.current_type != &"":
            var ct: UnitTemplate = Templates.get_template(cu2.current_type)
            var ct_name: String = ct.display_name if ct != null else String(cu2.current_type)
            status = "Building %s  %d%%" % [ct_name, cu2.progress_percent()]
            show_cancel = true
    for pair3 in yards:
        var cu3: ConstructionUpdate = pair3[1]
        if cu3.ready_type != &"":
            var rt: UnitTemplate = Templates.get_template(cu3.ready_type)
            status = "%s READY" % (rt.display_name if rt != null else String(cu3.ready_type))
            show_place = true
            show_cancel = true
    var disabled: Dictionary = {}
    var hq_tmpl: UnitTemplate = Templates.get_template(&"building_hq")
    if hq_tmpl != null:
        for bid in hq_tmpl.produces:
            var bt: UnitTemplate = Templates.get_template(bid)
            var off: bool = not any_idle
            if bid == &"building_wall":
                off = false
            if bt != null and (bt.tech_level_required > p1.tech_level or bt.cost > p1.credits):
                off = true
            disabled[bid] = off
    hud.update_build_menu(status, show_place, show_cancel, disabled)


func _on_build_item_pressed(building_type: StringName) -> void:
    if replay_mode:
        return
    if sim == null:
        return
    if building_type == &"building_wall":
        if placement_mode:
            _exit_placement_mode()
        _enter_placement_mode(&"building_wall")
        wall_mode = true
        _play_click(_select_click_player)
        return
    var target_yard: int = construction_yard_id
    for pair in _own_construction_yards():
        var cu: ConstructionUpdate = pair[1]
        if not cu.is_busy():
            target_yard = (pair[0] as Entity).id
            break
    if target_yard < 0:
        return
    _queue_player_command({
        "type": Commands.CMD_QUEUE_BUILDING,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "building_id": target_yard,
        "building_type": building_type,
    })
    _play_click(_select_click_player)


func _on_place_pressed() -> void:
    if replay_mode or placement_mode:
        return
    for pair in _own_construction_yards():
        var cu: ConstructionUpdate = pair[1]
        if cu.ready_type != &"":
            _enter_placement_mode(cu.ready_type)
            return


func _on_cancel_build_pressed() -> void:
    if replay_mode:
        return
    if sim == null:
        return
    if placement_mode:
        _exit_placement_mode()
    for pair in _own_construction_yards():
        var cu: ConstructionUpdate = pair[1]
        if cu.is_busy():
            _queue_player_command({
                "type": Commands.CMD_CANCEL_BUILDING,
                "execution_tick": sim.tick_count + 1,
                "sort_id": 1,
                "building_id": (pair[0] as Entity).id,
            })
            _play_click(_select_click_player)
            return


func _enter_placement_mode(building_type: StringName) -> void:
    placement_type = building_type
    placement_mode = true
    placement_valid = false
    var tmpl: UnitTemplate = Templates.get_template(building_type)
    var size: int = tmpl.footprint if tmpl != null and tmpl.footprint > 0 else 2
    placement_ghost = MeshInstance3D.new()
    var box := BoxMesh.new()
    box.size = Vector3(float(size), 0.6, float(size))
    placement_ghost.mesh = box
    placement_ghost_mat = StandardMaterial3D.new()
    placement_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    placement_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    placement_ghost_mat.albedo_color = Color(0.3, 1.0, 0.4, 0.45)
    placement_ghost.material_override = placement_ghost_mat
    add_child(placement_ghost)


func _exit_placement_mode() -> void:
    placement_mode = false
    placement_type = &""
    placement_valid = false
    wall_mode = false
    _wall_dragging = false
    if placement_ghost != null:
        placement_ghost.queue_free()
        placement_ghost = null
    placement_ghost_mat = null


func _update_placement_ghost() -> void:
    if not placement_mode or placement_ghost == null or sim == null:
        return
    var mouse_pos: Vector2 = get_viewport().get_mouse_position()
    var hit := _raycast_mouse(mouse_pos, GROUND_LAYER)
    if hit.is_empty():
        placement_valid = false
        placement_ghost.visible = false
        return
    placement_ghost.visible = true
    var tmpl: UnitTemplate = Templates.get_template(placement_type)
    var size: int = tmpl.footprint if tmpl != null and tmpl.footprint > 0 else 2
    var cx: int = int(floor(hit.position.x)) - size / 2
    var cy: int = int(floor(hit.position.z)) - size / 2
    placement_cell = Vector2i(cx, cy)
    placement_valid = sim.can_place_building(local_player_id, tmpl, cx, cy)
    var centre_x: float = float(cx) + float(size) * 0.5
    var centre_z: float = float(cy) + float(size) * 0.5
    placement_ghost.position = Vector3(centre_x, _terrain_height(centre_x, centre_z) + 0.35, centre_z)
    if placement_valid:
        placement_ghost_mat.albedo_color = Color(0.3, 1.0, 0.4, 0.45)
    else:
        placement_ghost_mat.albedo_color = Color(1.0, 0.25, 0.2, 0.45)


func _confirm_placement() -> void:
    if replay_mode:
        return
    if sim == null or not placement_valid:
        return
    if wall_mode:
        _queue_player_command({
            "type": Commands.CMD_PLACE_WALL,
            "execution_tick": sim.tick_count + 1,
            "sort_id": placement_cell.x * 1000 + placement_cell.y,
            "player_id": local_player_id,
            "cx": placement_cell.x,
            "cy": placement_cell.y,
        })
        _last_wall_cell = placement_cell
        _wall_dragging = true
        _play_click(_move_click_player)
        _swallow_next_lmb_release = true
        return
    var ready_yard: int = construction_yard_id
    for pair in _own_construction_yards():
        var cu: ConstructionUpdate = pair[1]
        if cu.ready_type == placement_type:
            ready_yard = (pair[0] as Entity).id
            break
    _queue_player_command({
        "type": Commands.CMD_PLACE_BUILDING,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "building_id": ready_yard,
        "building_type": placement_type,
        "cx": placement_cell.x,
        "cy": placement_cell.y,
    })
    _play_click(_move_click_player)
    _swallow_next_lmb_release = true
    _exit_placement_mode()


# ============================================================================
# Selected-building command panel (production / upgrades / tech / sell / repair)
# ============================================================================

func _update_selection_panel_ui() -> void:
    if hud == null or sim == null:
        return
    # The first selected own structure drives the panel.
    var building: Entity = null
    for id in selected_ids.keys():
        if int(entity_owner.get(id, 0)) != local_player_id:
            continue
        if not String(entity_types.get(id, &"")).begins_with("building_"):
            continue
        var e: Entity = sim.find_entity(int(id))
        if e != null and e.active:
            building = e
            break
    if building == null or building.template == null:
        # No structure selected: an own MCV gets a deploy panel, an own
        # transport gets an unload panel.
        var mcv: Entity = null
        for id2 in selected_ids.keys():
            if int(entity_owner.get(id2, 0)) != local_player_id:
                continue
            if entity_types.get(id2, &"") != &"mcv":
                continue
            var e2: Entity = sim.find_entity(int(id2))
            if e2 != null and e2.active:
                mcv = e2
                break
        if mcv != null:
            selection_panel_building_id = mcv.id
            hud.update_selection_panel({
                "visible": true,
                "title": "MCV",
                "queue_text": "HP %d / %d — deploy to found a new base" % [mcv.health, mcv.template.max_health],
                "items": [],
                "show_sell": false,
                "show_repair": false,
                "repair_active": false,
                "show_tech": false,
                "show_deploy": true,
            })
            return
        var transport: Entity = null
        for id3 in selected_ids.keys():
            if int(entity_owner.get(id3, 0)) != local_player_id:
                continue
            if entity_types.get(id3, &"") != &"transport_helo" and entity_types.get(id3, &"") != &"naval_transport":
                continue
            var e3: Entity = sim.find_entity(int(id3))
            if e3 != null and e3.active:
                transport = e3
                break
        if transport == null:
            if selected_ids.size() == 1:
                var solo_id: int = int(selected_ids.keys()[0])
                if int(entity_owner.get(solo_id, 0)) == local_player_id:
                    var solo: Entity = sim.find_entity(solo_id)
                    if solo != null and solo.active and solo.template != null \
                            and not String(solo.template.id).begins_with("building_") \
                            and solo.template.id != &"resource_field":
                        var info_lines: Array = []
                        info_lines.append("HP %d / %d" % [solo.health, solo.template.max_health])
                        if solo.template.primary_weapon != null and solo.template.primary_weapon.primary_damage > 0:
                            info_lines.append("Damage %d (%s)   Range %d" % [
                                solo.template.primary_weapon.primary_damage,
                                DamageType.name_of(solo.template.primary_weapon.damage_type),
                                solo.template.primary_weapon.attack_range_cells])
                        else:
                            info_lines.append("Unarmed support unit")
                        if solo.rank > 0:
                            info_lines.append("Veterancy rank %d" % solo.rank)
                        selection_panel_building_id = -1
                        selection_panel_is_garrison = false
                        hud.update_selection_panel({
                            "visible": true,
                            "title": solo.template.display_name,
                            "portrait": _icon_path_for(solo.template.id),
                            "queue_text": "\n".join(info_lines),
                            "items": [],
                            "show_sell": false,
                            "show_repair": false,
                            "repair_active": false,
                            "show_tech": false,
                        })
                        return
            if selected_ids.size() > 1:
                var counts: Dictionary = {}
                for sid in selected_ids.keys():
                    var st: StringName = entity_types.get(sid, &"")
                    counts[st] = int(counts.get(st, 0)) + 1
                var parts: Array = []
                for st2 in counts.keys():
                    var st_tmpl: UnitTemplate = Templates.get_template(st2)
                    parts.append("%d× %s" % [int(counts[st2]), st_tmpl.display_name if st_tmpl != null else String(st2)])
                parts.sort()
                selection_panel_building_id = -1
                hud.update_selection_panel({
                    "visible": true,
                    "title": "Force: %d units" % selected_ids.size(),
                    "queue_text": "\n".join(parts.slice(0, 6)),
                    "items": [],
                    "show_sell": false,
                    "show_repair": false,
                    "repair_active": false,
                    "show_tech": false,
                })
                return
            selection_panel_building_id = -1
            hud.update_selection_panel({"visible": false})
            return
        var tu: TransportUpdate = null
        for tm in transport.all_modules:
            if tm is TransportUpdate:
                tu = tm
        selection_panel_building_id = transport.id
        selection_panel_is_garrison = false
        hud.update_selection_panel({
            "visible": true,
            "title": transport.template.display_name,
            "portrait": _icon_path_for(transport.template.id),
            "queue_text": "Passengers %d / %d   HP %d/%d — right-click it with infantry selected to load" % [
                tu.passenger_count() if tu != null else 0, TransportUpdate.CAPACITY,
                transport.health, transport.template.max_health],
            "items": [],
            "show_sell": false,
            "show_repair": false,
            "repair_active": false,
            "show_tech": false,
            "show_unload": tu != null and tu.passenger_count() > 0,
        })
        return

    selection_panel_building_id = building.id
    selection_panel_is_garrison = false
    var p1: Player = sim.get_player(local_player_id)
    var tid: StringName = building.template.id
    var cfg: Dictionary = {
        "visible": true,
        "title": building.template.display_name,
        "portrait": _icon_path_for(tid),
        "queue_text": "HP %d / %d" % [building.health, building.template.max_health],
        "items": [],
        "show_sell": true,
        "show_repair": true,
        "repair_active": building.repairing,
        "show_tech": false,
    }

    if building.template.garrison_capacity > 0:
        var gu: GarrisonUpdate = null
        for gm in building.all_modules:
            if gm is GarrisonUpdate:
                gu = gm
        if gu != null:
            selection_panel_is_garrison = true
            cfg["queue_text"] = "Occupants %d / %d   HP %d/%d" % [
                gu.occupant_count(), building.template.garrison_capacity,
                building.health, building.template.max_health]
            cfg["show_sell"] = false
            cfg["show_repair"] = false
            cfg["show_unload"] = gu.occupant_count() > 0

    if tid == &"building_barracks" or tid == &"building_war_factory" or tid == &"building_airfield":
        var pm: ProductionUpdate = null
        for mod in building.all_modules:
            if mod is ProductionUpdate:
                pm = mod
        var queue_size: int = pm.queue.size() if pm != null else 0
        cfg["queue_text"] = "Queue %d/%d   HP %d/%d" % [
            queue_size, ProductionUpdate.MAX_QUEUE, building.health, building.template.max_health]
        cfg["show_cancel_unit"] = queue_size > 0
        var items: Array = []
        for uid in building.template.produces:
            var ut: UnitTemplate = Templates.get_template(uid)
            if ut == null:
                continue
            var off: bool = queue_size >= ProductionUpdate.MAX_QUEUE
            if p1 != null and (ut.tech_level_required > p1.tech_level or ut.cost > p1.credits):
                off = true
            items.append({"id": uid, "label": "%s  $%d" % [ut.display_name, ut.cost], "disabled": off,
                "tooltip": _template_tooltip(ut), "icon": _icon_path_for(uid)})
        cfg["items"] = items
    elif tid == &"building_research":
        var ru: ResearchUpdate = null
        for mod in building.all_modules:
            if mod is ResearchUpdate:
                ru = mod
        var rqueue: int = ru.queue.size() if ru != null else 0
        cfg["queue_text"] = "Research queue %d   HP %d/%d" % [
            rqueue, building.health, building.template.max_health]
        cfg["show_tech"] = p1 != null and p1.tech_level < 3
        var items2: Array = []
        for uid2 in Upgrades.all().keys():
            var ud: UpgradeDef = Upgrades.get_upgrade(uid2)
            if ud == null:
                continue
            if p1 != null and p1.researched_upgrades.get(uid2, false):
                continue
            var off2: bool = false
            if p1 != null and (ud.tech_level_required > p1.tech_level or ud.cost > p1.credits):
                off2 = true
            items2.append({"id": uid2, "label": "%s  $%d" % [ud.display_name, ud.cost], "disabled": off2,
                "tooltip": "%s — $%d\nResearch time: %d s\nRequires tech level %d" % [
                    ud.display_name, ud.cost, ud.research_time_ticks / 30, ud.tech_level_required]})
        cfg["items"] = items2

    hud.update_selection_panel(cfg)


func _on_production_item_pressed(item_id: StringName) -> void:
    if replay_mode:
        return
    if sim == null or selection_panel_building_id < 0:
        return
    var b: Entity = sim.find_entity(selection_panel_building_id)
    if b == null or b.template == null:
        return
    var cmd: Dictionary = {
        "type": Commands.CMD_QUEUE_UNIT,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "building_id": selection_panel_building_id,
    }
    if b.template.id == &"building_research":
        cmd["type"] = Commands.CMD_QUEUE_UPGRADE
        cmd["upgrade_id"] = item_id
    else:
        cmd["unit_type"] = item_id
    _queue_player_command(cmd)
    _play_click(_select_click_player)


func _on_sell_pressed() -> void:
    if replay_mode:
        return
    if sim == null or selection_panel_building_id < 0:
        return
    _queue_player_command({
        "type": Commands.CMD_SELL_BUILDING,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "building_id": selection_panel_building_id,
    })
    _play_click(_select_click_player)


func _on_cancel_unit_pressed() -> void:
    if replay_mode:
        return
    if sim == null or selection_panel_building_id < 0:
        return
    _queue_player_command({
        "type": Commands.CMD_CANCEL_UNIT,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "building_id": selection_panel_building_id,
    })
    _play_click(_select_click_player)


func _on_repair_pressed() -> void:
    if replay_mode:
        return
    if sim == null or selection_panel_building_id < 0:
        return
    _queue_player_command({
        "type": Commands.CMD_REPAIR_BUILDING,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "building_id": selection_panel_building_id,
    })
    _play_click(_select_click_player)


func _on_tech_up_pressed() -> void:
    if replay_mode:
        return
    if sim == null:
        return
    _queue_player_command({
        "type": Commands.CMD_RESEARCH,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "player_id": local_player_id,
    })
    _play_click(_select_click_player)


func _on_deploy_pressed() -> void:
    if replay_mode:
        return
    if sim == null or selection_panel_building_id < 0:
        return
    _queue_player_command({
        "type": Commands.CMD_DEPLOY_MCV,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "entity_id": selection_panel_building_id,
    })
    _play_click(_move_click_player)


func _on_unload_pressed() -> void:
    if replay_mode:
        return
    if sim == null or selection_panel_building_id < 0:
        return
    if selection_panel_is_garrison:
        _queue_player_command({
            "type": Commands.CMD_UNGARRISON,
            "execution_tick": sim.tick_count + 1,
            "sort_id": 1,
            "structure_id": selection_panel_building_id,
        })
        _play_click(_move_click_player)
        return
    _queue_player_command({
        "type": Commands.CMD_UNLOAD_TRANSPORT,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "transport_id": selection_panel_building_id,
    })
    _play_click(_move_click_player)


func _update_power_buttons_ui(p1: Player) -> void:
    if hud == null:
        return
    if p1 == null or replay_mode or spectator_mode:
        hud.update_power_buttons([])
        return
    var entries: Array = []
    for pid in SpecialPowers.available_for(p1):
        var def: Dictionary = SpecialPowers.get_power(pid)
        if def.is_empty():
            continue
        var full: int = int(def.get("charge_ticks", 1800))
        var charge: int = int(p1.power_charges.get(pid, 0))
        var power_name: String = String(def.get("display_name", String(pid)))
        if full > 0 and charge >= full:
            entries.append({"id": pid, "label": "%s — READY" % power_name, "ready": true})
        else:
            var pct: int = 0
            if full > 0:
                pct = (charge * 100) / full
            entries.append({"id": pid, "label": "%s  %d%%" % [power_name, pct], "ready": false})
    hud.update_power_buttons(entries)


func _update_superweapon_warning_ui() -> void:
    if hud == null or sim == null:
        return
    if replay_mode or spectator_mode:
        hud.set_superweapon_warning("")
        return
    var worst_pct: int = 0
    for i in sim.players.size():
        var p: Player = sim.players[i]
        if p == null or p.id == local_player_id or p.id <= 0:
            continue
        if sim.is_ally(p.id, local_player_id):
            continue
        var charge: int = int(p.power_charges.get(&"orbital_strike", 0))
        var def: Dictionary = SpecialPowers.get_power(&"orbital_strike")
        var full: int = int(def.get("charge_ticks", 7200))
        if full > 0:
            var pct: int = (charge * 100) / full
            if pct > worst_pct:
                worst_pct = pct
    if worst_pct >= 50:
        hud.set_superweapon_warning(Locale.t("WARNING — ENEMY SUPERWEAPON CHARGING: %d%%") % worst_pct)
    else:
        hud.set_superweapon_warning("")


func _update_mission_panel_ui() -> void:
    if hud == null or sim == null or sim.mission == null:
        return
    var lines: Array = []
    for o in sim.mission.objectives:
        var marker: String = "[  ]"
        if int(o["state"]) == ScriptEngine.OBJECTIVE_COMPLETE:
            marker = "[OK]"
        elif int(o["state"]) == ScriptEngine.OBJECTIVE_FAILED:
            marker = "[X]"
        lines.append("%s %s" % [marker, String(o["text"])])
        var oid: String = String(o["id"])
        var ostate: int = int(o["state"])
        var prev: int = int(_objective_states.get(oid, -1))
        if prev != ostate:
            _objective_states[oid] = ostate
            if game_audio != null and not replay_mode and not spectator_mode:
                if prev == -1 and ostate == ScriptEngine.OBJECTIVE_ACTIVE:
                    game_audio.play_ui(&"objective_new", -6.0)
                elif ostate == ScriptEngine.OBJECTIVE_COMPLETE:
                    game_audio.play_ui(&"objective_done", 0.0)
    for msg in sim.mission.take_messages():
        _mission_messages.append("» " + String(msg))
    while _mission_messages.size() > 4:
        _mission_messages.pop_front()
    hud.update_mission_panel(lines, _mission_messages)


func _on_power_pressed(power_id: StringName) -> void:
    if replay_mode or spectator_mode or sim == null or power_id == &"":
        return
    power_target_mode = true
    power_target_id = power_id
    if hud != null:
        hud.set_net_status("SELECT TARGET — %s  (right-click to cancel)" % String(power_id))


func _exit_power_target_mode() -> void:
    power_target_mode = false
    power_target_id = &""
    if hud != null and net_session == null:
        hud.set_net_status("")


func _fire_power_at(mouse_pos: Vector2) -> void:
    if sim == null or power_target_id == &"":
        _exit_power_target_mode()
        return
    var hit := _raycast_mouse(mouse_pos, GROUND_LAYER)
    if hit.is_empty():
        return
    _queue_player_command({
        "type": Commands.CMD_USE_POWER,
        "execution_tick": sim.tick_count + 1,
        "sort_id": 1,
        "player_id": local_player_id,
        "power_id": power_target_id,
        "target_x": int(round(hit.position.x * Fx.ONE)),
        "target_y": int(round(hit.position.z * Fx.ONE)),
    })
    _play_click(_move_click_player)
    _exit_power_target_mode()


func _build_score_text() -> String:
    var lines: Array = []
    for i in sim.players.size():
        var p: Player = sim.players[i]
        if p == null:
            continue
        var faction_name: String = "no faction"
        if p.faction_id != &"":
            var fdef: FactionDef = Factions.get_faction(p.faction_id)
            if fdef != null:
                faction_name = fdef.display_name
        lines.append("%s  (player %d, %s)" % [p.name, p.id, faction_name])
        lines.append("    kills %d    losses %d    units built %d    structures built %d    credits harvested %d"
            % [p.kills, p.losses, p.units_built, p.structures_built, p.credits_harvested])
    return "\n".join(lines)


# ============================================================================
# Scene infrastructure
# ============================================================================

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_CLOSE_REQUEST:
        _save_replay()


# Save the recorded command stream as a replay JSON under user://replays/.
func _save_replay() -> void:
    if replay_mode or _replay_saved or sim == null:
        return
    _replay_saved = true
    var rec: Replay = Replay.capture(sim, map_params, ai_difficulty_level, ai_personality_id, {
        "campaign": campaign_mission_id,
        "player_faction": player_faction_id,
        "ai_faction": ai_faction_id,
        "opponents": opponents_count,
        "starting_credits": starting_credits,
        "crates": crates_enabled,
        "shroud_regrowth": shroud_regrowth_enabled,
        "team_match": team_match,
    })
    DirAccess.make_dir_recursive_absolute("user://replays")
    var path: String = "user://replays/match_%d.json" % int(Time.get_unix_time_from_system())
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f != null:
        f.store_string(rec.to_json())
        f.close()
        print("[game_world] Replay saved: %s (%d commands)" % [path, rec.commands.size()])


func _build_environment() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color(0.27, 0.44, 0.74)
    sky_mat.sky_horizon_color = Color(0.70, 0.74, 0.76)
    sky_mat.ground_bottom_color = Color(0.10, 0.10, 0.13)
    sky_mat.ground_horizon_color = Color(0.45, 0.50, 0.52)
    var sky := Sky.new()
    sky.sky_material = sky_mat
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.48
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)

    var light := DirectionalLight3D.new()
    light.transform = Transform3D(Basis.from_euler(Vector3(-PI / 3.0, PI / 4.0, 0.0)), Vector3.ZERO)
    light.light_energy = 1.05
    light.shadow_enabled = true
    light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    light.directional_shadow_max_distance = 150.0
    add_child(light)


func _build_camera() -> void:
    camera = RtsCamera.new()
    camera.focus = Vector3(map_size * 0.5, 0.0, map_size * 0.5)
    camera.distance = clampf(38.0 + map_size * 0.06, 42.0, 68.0)
    camera.min_distance = 14.0
    camera.pitch_deg = 50.0
    camera.fov = 60.0
    camera.pan_speed *= clampf(float(GameSettings.get_value("pan_speed")), 0.4, 2.5)
    add_child(camera)
    camera.set_bounds(Vector3(2.0, 0.0, 2.0), Vector3(map_size - 2.0, 0.0, map_size - 2.0))


func _build_map_view() -> void:
    var result: Dictionary = MapView.build(self, map_data)
    minimap_texture = result.get("minimap", null)
    if minimap_texture != null:
        minimap_base_image = minimap_texture.get_image()

    # Spectators observe with full visibility — no fog overlay for them.
    if not spectator_mode:
        fog_overlay = FogOverlay.new()
        fog_overlay.setup(map_data.width, map_data.height, local_player_id)
        add_child(fog_overlay)


func _build_hud() -> void:
    hud = Hud.new()
    add_child(hud)
    if minimap_texture != null:
        hud.set_minimap(minimap_texture)
    var biome: MapBiomeDef = Biomes.get_biome(map_data.biome_id)
    var biome_name: String = biome.display_name if biome != null else String(map_data.biome_id)
    if net_mode:
        var role_text: String = "host" if net_is_host else ("spectator" if spectator_mode else "player %d" % local_player_id)
        hud.set_map_info("MAP: %s %s  seed %d  NET: %s" % [
            biome_name, MapGenParams.size_name(map_data.width), map_data.seed_value, role_text])
    elif campaign_mission_id != &"":
        var mdef: MissionDef = Campaign.get_mission(campaign_mission_id)
        var mission_title: String = mdef.title if mdef != null else String(campaign_mission_id)
        hud.set_map_info("CAMPAIGN: %s" % mission_title)
    else:
        var faction_suffix: String = ""
        if player_faction_id != &"" or ai_faction_id != &"":
            faction_suffix = "  %s vs %s" % [_faction_label(player_faction_id), _faction_label(ai_faction_id)]
        hud.set_map_info("MAP: %s %s  seed %d  AI: %s %s%s" % [
            biome_name, MapGenParams.size_name(map_data.width), map_data.seed_value,
            AIDifficulty.name_of(ai_difficulty_level),
            String(AIPersonalities.get_personality(ai_personality_id).display_name),
            faction_suffix])

    # Construction sidebar entries come from the HQ's buildable list.
    var hq_tmpl: UnitTemplate = Templates.get_template(&"building_hq")
    if hq_tmpl != null:
        var entries: Array = []
        for bid in hq_tmpl.produces:
            var bt: UnitTemplate = Templates.get_template(bid)
            if bt != null:
                entries.append({"id": bid, "name": bt.display_name, "cost": bt.cost,
                    "tooltip": _template_tooltip(bt), "icon": _icon_path_for(bid)})
        hud.setup_build_menu(entries)
    hud.build_item_pressed.connect(_on_build_item_pressed)
    hud.place_pressed.connect(_on_place_pressed)
    hud.cancel_build_pressed.connect(_on_cancel_build_pressed)
    hud.production_item_pressed.connect(_on_production_item_pressed)
    hud.sell_pressed.connect(_on_sell_pressed)
    hud.repair_pressed.connect(_on_repair_pressed)
    hud.tech_up_pressed.connect(_on_tech_up_pressed)
    hud.deploy_pressed.connect(_on_deploy_pressed)
    hud.cancel_unit_pressed.connect(_on_cancel_unit_pressed)
    hud.unload_pressed.connect(_on_unload_pressed)
    hud.play_again_pressed.connect(_on_play_again_pressed)
    hud.main_menu_pressed.connect(_on_main_menu_pressed)
    hud.power_pressed.connect(_on_power_pressed)
    hud.chat_submitted.connect(_on_chat_submitted)
    hud.minimap_clicked.connect(_on_minimap_clicked)
    hud.resume_pressed.connect(_on_resume_pressed)
    hud.quit_pressed.connect(_on_quit_pressed)
    hud.speed_pressed.connect(_on_speed_pressed)
    hud.save_game_pressed.connect(_save_game)
    hud.set_chat_enabled(net_mode)


func _faction_label(faction_id: StringName) -> String:
    if faction_id == &"":
        return "Full roster"
    var fdef: FactionDef = Factions.get_faction(faction_id)
    return fdef.display_name if fdef != null else String(faction_id)


# Send a chat line through the lockstep session and echo it locally.
func _on_chat_submitted(text: String) -> void:
    if net_session == null or text.strip_edges().is_empty():
        return
    var sender: String = "Host"
    if not net_is_host:
        sender = "Spectator" if spectator_mode else "Player %d" % local_player_id
    net_session.send_chat(sender, text)
    hud.add_chat_line("%s (you): %s" % [sender, text])


func _build_audio() -> void:
    game_audio = GameAudio.new()
    add_child(game_audio)
    add_child(MusicPlayer.new())
    _select_click_player = _make_oneshot_player(SELECT_CLICK_SOUND, -8.0)
    _move_click_player   = _make_oneshot_player(MOVE_CLICK_SOUND,   -4.0)
    if _select_click_player != null:
        print("[game_world] Audio: Kenney CC0 UI clicks loaded.")


func _template_tooltip(t: UnitTemplate) -> String:
    if t == null:
        return ""
    var lines: Array = []
    lines.append("%s — $%d" % [t.display_name, t.cost])
    lines.append("Build time: %d s    HP: %d" % [t.build_time_ticks / 30, t.max_health])
    if t.primary_weapon != null and t.primary_weapon.primary_damage > 0:
        lines.append("Damage: %d (%s)   Range: %d" % [
            t.primary_weapon.primary_damage,
            DamageType.name_of(t.primary_weapon.damage_type),
            t.primary_weapon.attack_range_cells])
    if t.tech_level_required > 1:
        lines.append("Requires tech level %d" % t.tech_level_required)
    if t.power_generated > 0:
        lines.append("Generates %d power" % t.power_generated)
    elif t.power_drain > 0:
        lines.append("Drains %d power" % t.power_drain)
    return "\n".join(lines)


func _icon_path_for(template_id: StringName) -> String:
    var mesh_path: String = String(UNIT_MESH_PATHS.get(template_id,
        BUILDING_MESH_PATHS.get(template_id, "")))
    if mesh_path.is_empty():
        return ""
    var icon_path: String = mesh_path.replace("/Models/GLB format/", "/Previews/").replace(".glb", ".png")
    if ResourceLoader.exists(icon_path):
        return icon_path
    return ""


func _make_oneshot_player(path: String, volume_db: float) -> AudioStreamPlayer:
    if not ResourceLoader.exists(path):
        return null
    var stream = ResourceLoader.load(path)
    if not (stream is AudioStream):
        return null
    var p := AudioStreamPlayer.new()
    p.stream = stream
    p.volume_db = volume_db
    add_child(p)
    return p


func _play_click(player: AudioStreamPlayer) -> void:
    if player != null:
        player.play()


# ============================================================================
# Mesh preloading
# ============================================================================

func _preload_meshes() -> void:
    var u_loaded: int = 0
    for type_id in UNIT_MESH_PATHS.keys():
        var p: String = UNIT_MESH_PATHS[type_id]
        if ResourceLoader.exists(p):
            var r = ResourceLoader.load(p)
            if r is PackedScene:
                mesh_cache[type_id] = r
                u_loaded += 1
    print("[game_world] Unit meshes: %d/%d Kenney CC0 models loaded." % [u_loaded, UNIT_MESH_PATHS.size()])

    var b_loaded: int = 0
    for type_id in BUILDING_MESH_PATHS.keys():
        var p: String = BUILDING_MESH_PATHS[type_id]
        if ResourceLoader.exists(p):
            var r = ResourceLoader.load(p)
            if r is PackedScene:
                mesh_cache[type_id] = r
                b_loaded += 1
    print("[game_world] Building meshes: %d/%d Kenney CC0 models loaded." % [b_loaded, BUILDING_MESH_PATHS.size()])

    if ResourceLoader.exists(RESOURCE_MESH_PATH):
        var r = ResourceLoader.load(RESOURCE_MESH_PATH)
        if r is PackedScene:
            resource_mesh = r
            print("[game_world] Resource crystal mesh loaded.")


# ============================================================================
# Headless screenshot
# ============================================================================

func _maybe_save_screenshot() -> void:
    if not OS.has_environment("PC_SCREENSHOT_PATH"):
        return
    if Engine.get_frames_drawn() < 240:
        return
    var path: String = OS.get_environment("PC_SCREENSHOT_PATH")
    var img := get_viewport().get_texture().get_image()
    var err := img.save_png(path)
    if err == OK:
        print("[game_world] Screenshot saved to: %s" % path)
    else:
        push_error("[game_world] Screenshot save failed: err=%d path=%s" % [err, path])
    get_tree().quit()


func _update_minimap() -> void:
    if minimap_base_image == null or hud == null or sim == null or sim.vision == null:
        return
    # Observers in ALL mode get the full picture: no radar gate, no fog, every blip.
    if _observer_full_view():
        var img_s: Image = minimap_base_image.duplicate()
        var w_s: int = img_s.get_width()
        var h_s: int = img_s.get_height()
        for e_s in sim.entities:
            if not e_s.active or e_s.template == null:
                continue
            var sx: int = e_s.pos_x >> 16
            var sy: int = e_s.pos_y >> 16
            if sx < 0 or sy < 0 or sx >= w_s or sy >= h_s:
                continue
            var col_s: Color
            if e_s.owner_player == 0:
                col_s = Color(0.25, 1.0, 0.6)
            else:
                col_s = FACTION_COLORS.get(e_s.owner_player, Color(1, 0.4, 0.3))
            img_s.set_pixel(sx, sy, col_s)
            if sx + 1 < w_s:
                img_s.set_pixel(sx + 1, sy, col_s)
            if sy + 1 < h_s:
                img_s.set_pixel(sx, sy + 1, col_s)
        hud.set_minimap(ImageTexture.create_from_image(img_s))
        return
    var view_pid: int = _view_player_id()
    var radar_active: bool = false
    var p1_radar: Player = sim.get_player(view_pid)
    if p1_radar != null and p1_radar.has_sufficient_power():
        for e_r in sim.entities:
            if e_r.active and e_r.owner_player == view_pid and e_r.template != null \
                    and e_r.template.id == &"building_hq":
                radar_active = true
                break
    if not radar_active:
        var dark: Image = minimap_base_image.duplicate()
        for cy_d in dark.get_height():
            for cx_d in dark.get_width():
                var c_d: Color = dark.get_pixel(cx_d, cy_d)
                dark.set_pixel(cx_d, cy_d, Color(c_d.r * 0.25, c_d.g * 0.25, c_d.b * 0.25))
        hud.set_minimap(ImageTexture.create_from_image(dark))
        return
    var img: Image = minimap_base_image.duplicate()
    var w: int = img.get_width()
    var h: int = img.get_height()
    for cy in h:
        for cx in w:
            if sim.vision.is_visible(view_pid, cx, cy):
                continue
            if sim.vision.is_explored(view_pid, cx, cy):
                var c: Color = img.get_pixel(cx, cy)
                img.set_pixel(cx, cy, Color(c.r * 0.55, c.g * 0.55, c.b * 0.55))
            else:
                img.set_pixel(cx, cy, Color(0.04, 0.04, 0.05))
    for e in sim.entities:
        if not e.active or e.template == null:
            continue
        var cx2: int = e.pos_x >> 16
        var cy2: int = e.pos_y >> 16
        if cx2 < 0 or cy2 < 0 or cx2 >= w or cy2 >= h:
            continue
        var col: Color
        if e.owner_player == view_pid:
            col = FACTION_COLORS.get(view_pid, Color(0.3, 0.65, 1.0))
        elif e.owner_player == 0:
            if not sim.vision.is_explored(view_pid, cx2, cy2):
                continue
            col = Color(0.25, 1.0, 0.6)
        else:
            if not sim.vision.is_visible(view_pid, cx2, cy2):
                continue
            if e.template.is_stealthy and not sim.is_detected(e, view_pid):
                continue
            col = FACTION_COLORS.get(e.owner_player, Color(1, 0.4, 0.3))
        img.set_pixel(cx2, cy2, col)
        if cx2 + 1 < w:
            img.set_pixel(cx2 + 1, cy2, col)
        if cy2 + 1 < h:
            img.set_pixel(cx2, cy2 + 1, col)
    if _attack_ping_cell.x >= 0 and sim.tick_count < _attack_ping_until_tick \
            and ((sim.tick_count / 8) % 2) == 0:
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                var px: int = _attack_ping_cell.x + dx
                var py: int = _attack_ping_cell.y + dy
                if px >= 0 and py >= 0 and px < w and py < h and (absi(dx) == 2 or absi(dy) == 2):
                    img.set_pixel(px, py, Color(1.0, 0.2, 0.15))
    hud.set_minimap(ImageTexture.create_from_image(img))