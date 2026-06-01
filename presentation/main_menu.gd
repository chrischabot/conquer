# MainMenu — the lobby / skirmish-setup screen (Part 13 §2.4).
#
# Shown by GameWorld at startup whenever no PC_* environment configuration is
# present. The player picks a mode (skirmish vs AI, host, join, spectate) and
# the map/AI options; for network games the menu opens the ENet transport,
# shows the hosting/connecting status, and hands the live transport to the
# game world through `start_requested` so the match starts without re-dialing.
#
# Presentation-only: nothing in here touches the simulation.

class_name MainMenu
extends CanvasLayer

signal start_requested(config: Dictionary)

const ORBITRON_PATH: String = "res://art/fonts/Orbitron-VariableFont_wght.ttf"
const DEFAULT_PORT: int = 38473

const STATE_MAIN: int = 0
const STATE_HOSTING: int = 1
const STATE_CONNECTING: int = 2
const STATE_BRIEFING: int = 3

const MISSION_IDS: Array[StringName] = [
    &"m0_bootcamp", &"m1_foothold", &"m2_counterstrike", &"m3_hammerfall",
    &"m4_tidal", &"m5_endgame"]
const MISSION_LABELS: Array[String] = [
    "0 — Boot Camp (tutorial)", "1 — Foothold (plains)", "2 — Counterstrike (desert)",
    "3 — Hammerfall (mountains)", "4 — Tidal Lock (swamp)", "5 — Endgame (plains)"]

var _state: int = STATE_MAIN
var _font: Font = null
var _transport: ENetTransport = null

var mode_option: OptionButton
var mission_option: OptionButton
var faction_option: OptionButton
var ai_faction_option: OptionButton
var biome_option: OptionButton
var size_option: OptionButton
var seed_edit: LineEdit
var difficulty_option: OptionButton
var personality_option: OptionButton
var port_edit: LineEdit
var address_edit: LineEdit
var status_label: Label
var start_button: Button
var cancel_button: Button

var opponents_option: OptionButton
var credits_option: OptionButton
var crates_check: CheckBox
var regrowth_check: CheckBox
var lan_teams_check: CheckBox
var saves_option: OptionButton
var options_button: Button
var options_panel: Panel
var mods_button: Button
var mods_panel: Panel
var _save_paths: Array = []

var _rebind_action: String = ""
var _keybind_buttons: Dictionary = {}
const KEYBIND_ACTIONS: Array = [
    ["stop", "Stop units"],
    ["stance", "Cycle stance"],
    ["select_army", "Select army"],
    ["center_base", "Center on base"],
    ["direct_control", "Direct control"],
]


func _ready() -> void:
    layer = 10
    GameSettings.apply()
    add_child(MusicPlayer.new())
    if ResourceLoader.exists(ORBITRON_PATH):
        var f = ResourceLoader.load(ORBITRON_PATH)
        if f is Font:
            _font = f

    var backdrop := Panel.new()
    backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.07, 0.08, 0.10)
    backdrop.add_theme_stylebox_override("panel", style)
    add_child(backdrop)

    var center := CenterContainer.new()
    center.set_anchors_preset(Control.PRESET_FULL_RECT)
    backdrop.add_child(center)

    var vbox := VBoxContainer.new()
    vbox.custom_minimum_size = Vector2(520, 0)
    vbox.add_theme_constant_override("separation", 8)
    center.add_child(vbox)

    vbox.add_child(_label("PROJECT CONQUER", 34))
    vbox.add_child(_label(Locale.t("Version %s — skirmish setup") % "1.4", 15))
    vbox.add_child(_label(CareerProfile.summary(), 12))
    vbox.add_child(HSeparator.new())

    mode_option = _option(["Skirmish vs AI", "Host LAN game", "Join LAN game", "Spectate LAN game", "Campaign mission", "Load saved game"])
    vbox.add_child(_row(Locale.t("Mode"), mode_option))

    mission_option = _option([
        "0 — Boot Camp (tutorial)", "1 — Foothold (plains)", "2 — Counterstrike (desert)",
        "3 — Hammerfall (mountains)", "4 — Tidal Lock (swamp)", "5 — Endgame (plains)"])
    vbox.add_child(_row(Locale.t("Campaign mission"), mission_option))
    _refresh_mission_locks()

    faction_option = _option(["None (full roster)", "Vanguard Combine", "Crimson Pact"])
    vbox.add_child(_row(Locale.t("Your faction"), faction_option))

    ai_faction_option = _option(["None (full roster)", "Vanguard Combine", "Crimson Pact"])
    vbox.add_child(_row(Locale.t("Enemy faction"), ai_faction_option))

    biome_option = _option(["Random", "Plains", "Mountainous", "Swamp", "Desert"])
    vbox.add_child(_row(Locale.t("Terrain"), biome_option))

    size_option = _option(["Small", "Medium", "Large", "Extra-Large"])
    size_option.select(1)
    vbox.add_child(_row(Locale.t("Map size"), size_option))

    seed_edit = LineEdit.new()
    seed_edit.placeholder_text = "random"
    vbox.add_child(_row(Locale.t("Map seed"), seed_edit))

    difficulty_option = _option(["Easy", "Normal", "Hard", "Brutal"])
    difficulty_option.select(1)
    vbox.add_child(_row(Locale.t("AI difficulty"), difficulty_option))

    personality_option = _option(["Balanced", "Rusher", "Turtle"])
    vbox.add_child(_row(Locale.t("AI personality"), personality_option))

    opponents_option = _option([
        "1 AI opponent", "2 AI opponents (FFA)", "3 AI opponents (FFA)",
        "2v2 — you + AI ally vs 2 AIs"])
    vbox.add_child(_row(Locale.t("Opponents"), opponents_option))

    credits_option = _option(["Start: $2500", "Start: $5000", "Start: $10000"])
    credits_option.select(1)
    vbox.add_child(_row(Locale.t("Starting credits"), credits_option))

    var toggles := HBoxContainer.new()
    toggles.add_theme_constant_override("separation", 18)
    crates_check = CheckBox.new()
    crates_check.text = Locale.t("Crates")
    toggles.add_child(crates_check)
    regrowth_check = CheckBox.new()
    regrowth_check.text = Locale.t("Shroud regrowth")
    toggles.add_child(regrowth_check)
    lan_teams_check = CheckBox.new()
    lan_teams_check.text = "LAN teams (1+2 vs 3+4)"
    toggles.add_child(lan_teams_check)
    vbox.add_child(_row(Locale.t("Match options"), toggles))

    saves_option = _option(["(no saves found)"])
    vbox.add_child(_row(Locale.t("Saved game (load mode)"), saves_option))
    _refresh_saves_list()

    port_edit = LineEdit.new()
    port_edit.text = str(DEFAULT_PORT)
    vbox.add_child(_row(Locale.t("Port (host/join)"), port_edit))

    address_edit = LineEdit.new()
    address_edit.text = "127.0.0.1"
    vbox.add_child(_row(Locale.t("Host address (join)"), address_edit))

    vbox.add_child(HSeparator.new())
    status_label = _label("", 13)
    status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    vbox.add_child(status_label)

    var buttons := HBoxContainer.new()
    buttons.add_theme_constant_override("separation", 10)
    vbox.add_child(buttons)

    start_button = Button.new()
    start_button.text = Locale.t("START")
    start_button.custom_minimum_size = Vector2(180, 40)
    start_button.pressed.connect(_on_start_pressed)
    buttons.add_child(start_button)

    options_button = Button.new()
    options_button.text = Locale.t("OPTIONS")
    options_button.custom_minimum_size = Vector2(120, 40)
    options_button.pressed.connect(_toggle_options_panel)
    buttons.add_child(options_button)

    mods_button = Button.new()
    mods_button.text = Locale.t("MODS")
    mods_button.custom_minimum_size = Vector2(110, 40)
    mods_button.pressed.connect(_toggle_mods_panel)
    buttons.add_child(mods_button)

    cancel_button = Button.new()
    cancel_button.text = Locale.t("CANCEL")
    cancel_button.custom_minimum_size = Vector2(120, 40)
    cancel_button.visible = false
    cancel_button.pressed.connect(_on_cancel_pressed)
    buttons.add_child(cancel_button)

    vbox.add_child(_label("In game: LMB select · RMB move · A+RMB attack-move · P+RMB patrol · G stance · H stop · F army · T direct control · Esc menu · F5 save · Enter chat (LAN)", 11))

    _build_options_panel()
    _build_mods_panel()


func _process(_delta: float) -> void:
    if _transport != null:
        _transport.poll()
    match _state:
        STATE_HOSTING:
            var count: int = _transport.peer_ids().size() if _transport != null else 0
            status_label.text = "Hosting on port %s — %d player(s) connected. Press START MATCH when ready." \
                % [port_edit.text, count]
            start_button.disabled = count == 0
        STATE_CONNECTING:
            if _transport != null and _transport.connection_ready():
                _emit_start()
    _maybe_menu_screenshot()


# ---- Buttons -----------------------------------------------------------------

func _on_start_pressed() -> void:
    match _state:
        STATE_MAIN:
            match mode_option.selected:
                0:
                    _emit_start()
                4:
                    _show_briefing()
                5:
                    _emit_start()
                1:
                    _begin_hosting()
                2, 3:
                    _begin_joining()
        STATE_BRIEFING:
            _emit_start()
        STATE_HOSTING:
            if _transport != null and not _transport.peer_ids().is_empty():
                _emit_start()


func _on_cancel_pressed() -> void:
    if _transport != null:
        _transport.close()
        _transport = null
    _state = STATE_MAIN
    status_label.text = ""
    start_button.text = Locale.t("START")
    start_button.disabled = false
    cancel_button.visible = false


func _refresh_mission_locks() -> void:
    if mission_option == null:
        return
    for i in MISSION_IDS.size():
        if i >= mission_option.item_count:
            break
        var label: String = MISSION_LABELS[i]
        var unlocked: bool = CampaignProgress.is_unlocked(MISSION_IDS[i])
        if CampaignProgress.is_completed(MISSION_IDS[i]):
            label += "   [DONE]"
        elif not unlocked:
            label += "   [LOCKED]"
        mission_option.set_item_text(i, label)
        mission_option.set_item_disabled(i, not unlocked)


func _show_briefing() -> void:
    var idx: int = clampi(mission_option.selected, 0, MISSION_IDS.size() - 1)
    if not CampaignProgress.is_unlocked(MISSION_IDS[idx]):
        status_label.text = "That mission is still locked — finish the previous one first."
        return
    var def: MissionDef = Campaign.get_mission(MISSION_IDS[idx])
    if def == null:
        _emit_start()
        return
    _state = STATE_BRIEFING
    status_label.text = "%s\n\n%s" % [def.title, def.briefing]
    start_button.text = Locale.t("START MISSION")
    cancel_button.visible = true


func _begin_hosting() -> void:
    var port: int = int(port_edit.text)
    if port <= 0:
        port = DEFAULT_PORT
    _transport = ENetTransport.new()
    if _transport.host(port) != OK:
        status_label.text = "Could not open port %d." % port
        _transport = null
        return
    _state = STATE_HOSTING
    start_button.text = Locale.t("START MATCH")
    start_button.disabled = true
    cancel_button.visible = true


func _begin_joining() -> void:
    var port: int = int(port_edit.text)
    if port <= 0:
        port = DEFAULT_PORT
    var address: String = address_edit.text.strip_edges()
    if address.is_empty():
        address = "127.0.0.1"
    _transport = ENetTransport.new()
    if _transport.join(address, port) != OK:
        status_label.text = "Could not start a connection to %s:%d." % [address, port]
        _transport = null
        return
    _state = STATE_CONNECTING
    status_label.text = "Connecting to %s:%d ..." % [address, port]
    start_button.disabled = true
    cancel_button.visible = true


# ---- Config emission -----------------------------------------------------------

func _emit_start() -> void:
    var roles: Array[String] = ["single", "host", "join", "spectate", "single", "load"]
    var biomes: Array[StringName] = [&"", &"plains", &"mountainous", &"swamp", &"desert"]
    var sizes: Array[int] = [
        MapGenParams.SIZE_SMALL, MapGenParams.SIZE_MEDIUM,
        MapGenParams.SIZE_LARGE, MapGenParams.SIZE_XLARGE,
    ]
    var difficulties: Array[int] = [
        AIDifficulty.EASY, AIDifficulty.NORMAL, AIDifficulty.HARD, AIDifficulty.BRUTAL,
    ]
    var personalities: Array[StringName] = [&"balanced", &"rusher", &"turtle"]
    var factions: Array[StringName] = [&"", &"vanguard", &"crimson"]
    var missions: Array[StringName] = MISSION_IDS

    var seed_val: int = 0
    if not seed_edit.text.strip_edges().is_empty():
        seed_val = int(seed_edit.text)

    var is_skirmish: bool = mode_option.selected == 0
    var team_selected: bool = is_skirmish and opponents_option.selected == 3
    var opponents_n: int = 1
    if is_skirmish:
        opponents_n = 3 if team_selected else opponents_option.selected + 1

    var config: Dictionary = {
        "role": roles[mode_option.selected],
        "seed": seed_val,
        "biome": biomes[biome_option.selected],
        "size_cells": sizes[size_option.selected],
        "players": (opponents_n + 1) if is_skirmish else 2,
        "opponents": opponents_n,
        "team_match": team_selected,
        "starting_credits": [2500, 5000, 10000][credits_option.selected],
        "crates": crates_check.button_pressed,
        "shroud_regrowth": regrowth_check.button_pressed,
        "lan_teams": lan_teams_check.button_pressed,
        "ai_difficulty": difficulties[difficulty_option.selected],
        "ai_personality": personalities[personality_option.selected],
        "player_faction": factions[faction_option.selected],
        "ai_faction": factions[ai_faction_option.selected],
        "campaign": missions[mission_option.selected] if mode_option.selected == 4 else &"",
        "spectate": mode_option.selected == 3,
        "transport": _transport,
    }
    if mode_option.selected == 5 and not _save_paths.is_empty():
        config["save_path"] = _save_paths[clampi(saves_option.selected, 0, _save_paths.size() - 1)]
    var t := _transport
    _transport = null   # ownership moves to the game world
    if t == null and config["role"] != "single" and config["role"] != "load":
        config["role"] = "single"
    start_requested.emit(config)


# ---- Options panel -----------------------------------------------------

func _build_options_panel() -> void:
    options_panel = Panel.new()
    options_panel.set_anchors_preset(Control.PRESET_CENTER)
    options_panel.offset_left = -260
    options_panel.offset_top = -300
    options_panel.offset_right = 260
    options_panel.offset_bottom = 300
    options_panel.visible = false
    add_child(options_panel)

    var ovbox := VBoxContainer.new()
    ovbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    ovbox.offset_left = 16
    ovbox.offset_top = 12
    ovbox.offset_right = -16
    ovbox.offset_bottom = -12
    ovbox.add_theme_constant_override("separation", 8)
    options_panel.add_child(ovbox)

    ovbox.add_child(_label(Locale.t("OPTIONS"), 20))
    ovbox.add_child(_options_slider(Locale.t("Master volume"), "master_volume"))
    ovbox.add_child(_options_slider(Locale.t("Effects volume"), "sfx_volume"))
    ovbox.add_child(_options_slider(Locale.t("Voice volume"), "voice_volume"))
    ovbox.add_child(_options_slider(Locale.t("Music volume"), "music_volume"))
    ovbox.add_child(_options_slider(Locale.t("Camera pan speed"), "pan_speed", 0.4, 2.5))

    var fullscreen := CheckBox.new()
    fullscreen.text = Locale.t("Fullscreen")
    fullscreen.button_pressed = bool(GameSettings.get_value("fullscreen"))
    fullscreen.toggled.connect(func(on: bool) -> void: GameSettings.set_value("fullscreen", on))
    ovbox.add_child(fullscreen)

    var lang_row := HBoxContainer.new()
    lang_row.add_theme_constant_override("separation", 12)
    var lang_label := _label(Locale.t("Language"), 13)
    lang_label.custom_minimum_size = Vector2(170, 0)
    lang_row.add_child(lang_label)
    var lang_option := OptionButton.new()
    for code in Locale.LANGUAGES:
        lang_option.add_item(String(Locale.LANGUAGE_NAMES.get(code, code)))
    lang_option.select(Locale.LANGUAGES.find(String(GameSettings.get_value("language"))))
    lang_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    lang_option.item_selected.connect(func(idx: int) -> void:
        GameSettings.set_value("language", String(Locale.LANGUAGES[clampi(idx, 0, Locale.LANGUAGES.size() - 1)])))
    lang_row.add_child(lang_option)
    ovbox.add_child(lang_row)

    ovbox.add_child(_label(Locale.t("HOTKEYS (click, then press a key)"), 13))
    for action_entry in KEYBIND_ACTIONS:
        ovbox.add_child(_keybind_row(String(action_entry[0]), Locale.t(String(action_entry[1]))))

    var close_btn := Button.new()
    close_btn.text = Locale.t("CLOSE")
    close_btn.custom_minimum_size = Vector2(0, 36)
    close_btn.pressed.connect(_toggle_options_panel)
    ovbox.add_child(close_btn)


func _keybind_row(action: String, label_text: String) -> HBoxContainer:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    var l := _label(label_text, 12)
    l.custom_minimum_size = Vector2(170, 0)
    row.add_child(l)
    var btn := Button.new()
    btn.text = GameSettings.keybind_label(action)
    btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    btn.pressed.connect(func() -> void:
        _rebind_action = action
        btn.text = Locale.t("Press a key..."))
    row.add_child(btn)
    _keybind_buttons[action] = btn
    return row


func _input(event: InputEvent) -> void:
    if _rebind_action == "" or not (event is InputEventKey) or not event.pressed:
        return
    if event.keycode == KEY_ESCAPE:
        if _keybind_buttons.has(_rebind_action):
            _keybind_buttons[_rebind_action].text = GameSettings.keybind_label(_rebind_action)
        _rebind_action = ""
        get_viewport().set_input_as_handled()
        return
    GameSettings.set_keybind(_rebind_action, event.keycode)
    if _keybind_buttons.has(_rebind_action):
        _keybind_buttons[_rebind_action].text = OS.get_keycode_string(event.keycode)
    _rebind_action = ""
    get_viewport().set_input_as_handled()


func _options_slider(label_text: String, key: String, min_v: float = 0.0, max_v: float = 1.0) -> HBoxContainer:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    var l := _label(label_text, 13)
    l.custom_minimum_size = Vector2(170, 0)
    row.add_child(l)
    var slider := HSlider.new()
    slider.min_value = min_v
    slider.max_value = max_v
    slider.step = 0.05
    slider.value = float(GameSettings.get_value(key))
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.value_changed.connect(func(v: float) -> void: GameSettings.set_value(key, v))
    row.add_child(slider)
    return row


func _toggle_options_panel() -> void:
    if options_panel != null:
        options_panel.visible = not options_panel.visible


func _build_mods_panel() -> void:
    mods_panel = Panel.new()
    mods_panel.set_anchors_preset(Control.PRESET_CENTER)
    mods_panel.offset_left = -260
    mods_panel.offset_top = -220
    mods_panel.offset_right = 260
    mods_panel.offset_bottom = 220
    mods_panel.visible = false
    add_child(mods_panel)

    var mvbox := VBoxContainer.new()
    mvbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    mvbox.offset_left = 16
    mvbox.offset_top = 12
    mvbox.offset_right = -16
    mvbox.offset_bottom = -12
    mvbox.add_theme_constant_override("separation", 8)
    mods_panel.add_child(mvbox)

    mvbox.add_child(_label(Locale.t("MODS"), 20))
    mvbox.add_child(_label("Data mods change unit and building stats (and can add new ones via .tres packs).\nChanges apply to the next match. LAN peers must enable the same mods.", 11))

    var mods: Array = ModLoader.discover()
    if mods.is_empty():
        mvbox.add_child(_label("No mods found. Drop a mod folder into mods/ or user://mods/ — see mods/README.md.", 12))
    for mod in mods:
        var row := HBoxContainer.new()
        row.add_theme_constant_override("separation", 12)
        var check := CheckBox.new()
        var mod_name: String = String(mod.get("name", "unnamed mod"))
        check.text = "%s  (v%s)" % [mod_name, String(mod.get("version", "?"))]
        check.button_pressed = ModLoader.is_enabled(mod)
        check.toggled.connect(func(on: bool) -> void: ModLoader.set_enabled(mod_name, on))
        row.add_child(check)
        mvbox.add_child(row)
        var desc: String = String(mod.get("description", ""))
        if not desc.is_empty():
            var dlabel := _label(desc, 11)
            dlabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
            mvbox.add_child(dlabel)

    var close_btn := Button.new()
    close_btn.text = Locale.t("CLOSE")
    close_btn.custom_minimum_size = Vector2(0, 36)
    close_btn.pressed.connect(_toggle_mods_panel)
    mvbox.add_child(close_btn)


func _toggle_mods_panel() -> void:
    if mods_panel != null:
        mods_panel.visible = not mods_panel.visible


func _refresh_saves_list() -> void:
    _save_paths.clear()
    saves_option.clear()
    var dir := DirAccess.open("user://saves")
    var found: Array = []
    if dir != null:
        dir.list_dir_begin()
        var entry: String = dir.get_next()
        while entry != "":
            if not dir.current_is_dir() and entry.ends_with(".json"):
                var path: String = "user://saves/" + entry
                found.append([FileAccess.get_modified_time(path), path, entry])
            entry = dir.get_next()
        dir.list_dir_end()
    found.sort_custom(func(a, b) -> bool: return int(a[0]) > int(b[0]))
    for item in found:
        _save_paths.append(String(item[1]))
        saves_option.add_item(String(item[2]))
    if _save_paths.is_empty():
        saves_option.add_item("(no saves found)")


# ---- Helpers --------------------------------------------------------------------

func _label(text_in: String, size: int) -> Label:
    var l := Label.new()
    l.text = text_in
    if _font != null:
        l.add_theme_font_override("font", _font)
    l.add_theme_font_size_override("font_size", size)
    return l


func _option(entries: Array) -> OptionButton:
    var o := OptionButton.new()
    for e in entries:
        o.add_item(String(e))
    o.custom_minimum_size = Vector2(240, 0)
    return o


func _row(label_text: String, control: Control) -> HBoxContainer:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    var l := _label(label_text, 13)
    l.custom_minimum_size = Vector2(190, 0)
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    row.add_child(l)
    control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(control)
    return row


# Documentation helper: PC_MENU_SCREENSHOT=<path> captures the lobby and quits.
var _shot_frames: int = 0
var _shot_taken: bool = false
func _maybe_menu_screenshot() -> void:
    if _shot_taken or not OS.has_environment("PC_MENU_SCREENSHOT"):
        return
    _shot_frames += 1
    if _shot_frames < 90:
        return
    _shot_taken = true
    var path: String = OS.get_environment("PC_MENU_SCREENSHOT")
    var img := get_viewport().get_texture().get_image()
    if img.save_png(path) == OK:
        print("[main_menu] Menu screenshot saved to: %s" % path)
    get_tree().quit()
