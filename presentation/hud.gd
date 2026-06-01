# Hud — the in-game overlay. CanvasLayer so it renders above the 3D world,
# unaffected by camera. Built procedurally in _ready().

class_name Hud
extends CanvasLayer

signal build_item_pressed(building_type: StringName)
signal place_pressed
signal cancel_build_pressed
signal production_item_pressed(item_id: StringName)
signal sell_pressed
signal repair_pressed
signal tech_up_pressed
signal deploy_pressed
signal cancel_unit_pressed
signal unload_pressed
signal chat_submitted(text: String)
signal power_pressed(power_id: StringName)
signal minimap_clicked(norm_pos: Vector2)
signal resume_pressed
signal quit_pressed
signal speed_pressed
signal save_game_pressed
signal play_again_pressed
signal main_menu_pressed

const ORBITRON_PATH: String = "res://art/fonts/Orbitron-VariableFont_wght.ttf"

var tick_label: Label
var fps_label: Label
var sel_label: Label
var credits_label: Label
var power_label: Label
var tech_label: Label
var upg_label: Label
var queue_label: Label
var kills_label: Label
var map_label: Label
var help_label: Label
var game_over_label: Label
var selection_overlay: SelectionOverlay
var minimap_rect: TextureRect
var build_status_label: Label
var place_button: Button
var cancel_button: Button
var _build_list_vbox: VBoxContainer
var _build_buttons: Dictionary = {}

# Selected-building command panel (left side).
var sel_panel: Panel
var sel_title_label: Label
var sel_portrait: TextureRect
var sel_queue_label: Label
var _sel_items_vbox: VBoxContainer
var _sel_item_buttons: Dictionary = {}
var _sel_item_ids: Array = []
var sell_button: Button
var repair_button: Button
var tech_button: Button
var deploy_button: Button
var cancel_unit_button: Button
var unload_button: Button

# Network status banner + in-game chat (network matches only).
var net_status_label: Label
var chat_log_label: Label
var chat_input: LineEdit
var _chat_lines: Array = []
var _chat_enabled: bool = false

# Mission objectives panel (campaign missions, Part 14).
var mission_panel: Panel
var mission_label: Label

# Observer panel (Part 16): live per-player stats while spectating / replaying.
var observer_panel: Panel
var observer_label: Label

# Direct-control hint (Part 16).
var control_hint_label: Label

var pause_panel: Panel
var pause_speed_button: Button
var pause_save_button: Button
var pause_note_label: Label

var alert_label: Label

var superweapon_warning_label: Label

# Support-power bar (Parts 15/19) — one charge button per available power.
var power_bar: VBoxContainer
var _power_row: HBoxContainer = null
var _power_buttons: Array = []

# End-of-match score screen (Part 14).
var score_panel: Panel
var score_label: Label

var _font: Font = null


func _ready() -> void:
    layer = 5
    if ResourceLoader.exists(ORBITRON_PATH):
        var f = ResourceLoader.load(ORBITRON_PATH)
        if f is Font:
            _font = f

    # ---- Top bar (everything in one wide HBox) -----------------------------
    var top := Panel.new()
    top.set_anchors_preset(Control.PRESET_TOP_WIDE)
    top.offset_bottom = 48
    add_child(top)

    var hbox := HBoxContainer.new()
    hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    hbox.offset_left = 16
    hbox.offset_right = -16
    hbox.add_theme_constant_override("separation", 28)
    hbox.alignment = BoxContainer.ALIGNMENT_BEGIN
    top.add_child(hbox)

    tick_label    = _make_label("TICK: 0",      16)
    fps_label     = _make_label("FPS: 0",       16)
    sel_label     = _make_label("SEL: 0",       16)
    credits_label = _make_label("$0",           18)
    power_label   = _make_label("PWR 0/0",      16)
    tech_label    = _make_label("TECH 1",       16)
    upg_label     = _make_label("UPG: 0",       16)
    queue_label   = _make_label("BUILD: 0",     16)
    kills_label   = _make_label("K:0 L:0",      16)
    map_label     = _make_label("",             14)
    hbox.add_child(tick_label)
    hbox.add_child(fps_label)
    hbox.add_child(sel_label)
    hbox.add_child(credits_label)
    hbox.add_child(power_label)
    hbox.add_child(tech_label)
    hbox.add_child(upg_label)
    hbox.add_child(queue_label)
    hbox.add_child(kills_label)
    hbox.add_child(map_label)

    # ---- Bottom controls reminder ------------------------------------------
    var bot := Panel.new()
    bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
    bot.offset_top = -36
    add_child(bot)

    help_label = _make_label(
        "[LMB] select  [RMB] move  [A+RMB] attack-move  [P+RMB] patrol  [Shift+RMB] queue  [H] stop  [G] stance  [T] direct control (IJKL)  [F5] save  [Ctrl+1-9/1-9] groups  Left panel: produce/upgrade/repair/sell  Right panel: construct  [WASD] pan  [Q/E] rotate  [Scroll] zoom",
        13
    )
    help_label.set_anchors_preset(Control.PRESET_FULL_RECT)
    help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    help_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    bot.add_child(help_label)

    # ---- Box-select overlay (full-screen, non-input-capturing) -------------
    selection_overlay = SelectionOverlay.new()
    add_child(selection_overlay)

    # ---- Minimap (bottom-right) ---------------------------------------------
    var mini_panel := Panel.new()
    mini_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    mini_panel.offset_left = -196
    mini_panel.offset_top = -240
    mini_panel.offset_right = -8
    mini_panel.offset_bottom = -44
    mini_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(mini_panel)

    minimap_rect = TextureRect.new()
    minimap_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
    minimap_rect.offset_left = 4
    minimap_rect.offset_top = 4
    minimap_rect.offset_right = -4
    minimap_rect.offset_bottom = -4
    minimap_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    minimap_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    minimap_rect.mouse_filter = Control.MOUSE_FILTER_STOP
    minimap_rect.gui_input.connect(_on_minimap_gui_input)
    mini_panel.add_child(minimap_rect)

    # ---- Construction sidebar (right side, above the minimap) ----------------
    var build_panel := Panel.new()
    build_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    build_panel.offset_left = -196
    build_panel.offset_top = 56
    build_panel.offset_right = -8
    build_panel.offset_bottom = 466
    add_child(build_panel)

    var build_vbox := VBoxContainer.new()
    build_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    build_vbox.offset_left = 6
    build_vbox.offset_top = 6
    build_vbox.offset_right = -6
    build_vbox.offset_bottom = -6
    build_vbox.add_theme_constant_override("separation", 2)
    build_panel.add_child(build_vbox)

    build_vbox.add_child(_make_label(Locale.t("CONSTRUCTION"), 13))
    build_status_label = _make_label(Locale.t("Idle — select a structure"), 12)
    build_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    build_vbox.add_child(build_status_label)

    place_button = Button.new()
    place_button.text = Locale.t("PLACE")
    place_button.add_theme_font_size_override("font_size", 12)
    place_button.visible = false
    place_button.pressed.connect(func() -> void: place_pressed.emit())
    build_vbox.add_child(place_button)

    cancel_button = Button.new()
    cancel_button.text = Locale.t("CANCEL")
    cancel_button.add_theme_font_size_override("font_size", 12)
    cancel_button.visible = false
    cancel_button.pressed.connect(func() -> void: cancel_build_pressed.emit())
    build_vbox.add_child(cancel_button)

    _build_list_vbox = VBoxContainer.new()
    _build_list_vbox.add_theme_constant_override("separation", 2)
    build_vbox.add_child(_build_list_vbox)

    # ---- Selected-building command panel (left side) -------------------------
    sel_panel = Panel.new()
    sel_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
    sel_panel.offset_left = 8
    sel_panel.offset_top = 56
    sel_panel.offset_right = 206
    sel_panel.offset_bottom = 470
    sel_panel.visible = false
    add_child(sel_panel)

    var sel_vbox := VBoxContainer.new()
    sel_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    sel_vbox.offset_left = 6
    sel_vbox.offset_top = 6
    sel_vbox.offset_right = -6
    sel_vbox.offset_bottom = -6
    sel_vbox.add_theme_constant_override("separation", 2)
    sel_panel.add_child(sel_vbox)

    sel_title_label = _make_label("", 13)
    sel_vbox.add_child(sel_title_label)

    sel_portrait = TextureRect.new()
    sel_portrait.custom_minimum_size = Vector2(0, 72)
    sel_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    sel_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    sel_portrait.visible = false
    sel_vbox.add_child(sel_portrait)

    sel_queue_label = _make_label("", 11)
    sel_vbox.add_child(sel_queue_label)

    _sel_items_vbox = VBoxContainer.new()
    _sel_items_vbox.add_theme_constant_override("separation", 2)
    sel_vbox.add_child(_sel_items_vbox)

    cancel_unit_button = Button.new()
    cancel_unit_button.text = Locale.t("CANCEL LAST (refund)")
    cancel_unit_button.add_theme_font_size_override("font_size", 11)
    cancel_unit_button.visible = false
    cancel_unit_button.pressed.connect(func() -> void: cancel_unit_pressed.emit())
    sel_vbox.add_child(cancel_unit_button)

    tech_button = Button.new()
    tech_button.text = Locale.t("RESEARCH NEXT TECH TIER")
    tech_button.add_theme_font_size_override("font_size", 11)
    tech_button.visible = false
    tech_button.pressed.connect(func() -> void: tech_up_pressed.emit())
    sel_vbox.add_child(tech_button)

    deploy_button = Button.new()
    deploy_button.text = Locale.t("DEPLOY")
    deploy_button.add_theme_font_size_override("font_size", 11)
    deploy_button.visible = false
    deploy_button.pressed.connect(func() -> void: deploy_pressed.emit())
    sel_vbox.add_child(deploy_button)

    unload_button = Button.new()
    unload_button.text = Locale.t("UNLOAD")
    unload_button.add_theme_font_size_override("font_size", 11)
    unload_button.visible = false
    unload_button.pressed.connect(func() -> void: unload_pressed.emit())
    sel_vbox.add_child(unload_button)

    repair_button = Button.new()
    repair_button.text = Locale.t("REPAIR")
    repair_button.add_theme_font_size_override("font_size", 11)
    repair_button.visible = false
    repair_button.pressed.connect(func() -> void: repair_pressed.emit())
    sel_vbox.add_child(repair_button)

    sell_button = Button.new()
    sell_button.text = Locale.t("SELL (50%)")
    sell_button.add_theme_font_size_override("font_size", 11)
    sell_button.visible = false
    sell_button.pressed.connect(func() -> void: sell_pressed.emit())
    sel_vbox.add_child(sell_button)

    # ---- Network status banner (waiting / connection lost) -------------------
    net_status_label = _make_label("", 20)
    net_status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    net_status_label.offset_top = 58
    net_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    net_status_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
    add_child(net_status_label)

    # ---- Alert banner --------------------------------------------------------
    alert_label = _make_label("", 22)
    alert_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    alert_label.offset_top = 86
    alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    alert_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3))
    alert_label.visible = false
    add_child(alert_label)

    # ---- Enemy superweapon countdown warning ----------------------------------
    superweapon_warning_label = _make_label("", 16)
    superweapon_warning_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    superweapon_warning_label.offset_top = 116
    superweapon_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    superweapon_warning_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.2))
    superweapon_warning_label.visible = false
    add_child(superweapon_warning_label)

    # ---- Mission objectives panel (campaign missions, Part 14) ----------------
    mission_panel = Panel.new()
    mission_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
    mission_panel.offset_left = 8
    mission_panel.offset_top = 478
    mission_panel.offset_right = 320
    mission_panel.offset_bottom = 640
    mission_panel.visible = false
    mission_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(mission_panel)

    var mission_vbox := VBoxContainer.new()
    mission_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    mission_vbox.offset_left = 6
    mission_vbox.offset_top = 6
    mission_vbox.offset_right = -6
    mission_vbox.offset_bottom = -6
    mission_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
    mission_panel.add_child(mission_vbox)

    mission_vbox.add_child(_make_label(Locale.t("OBJECTIVES"), 13))
    mission_label = _make_label("", 12)
    mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    mission_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    mission_vbox.add_child(mission_label)

    # ---- Observer panel (Part 16: spectators / replay viewers) -----------------
    observer_panel = Panel.new()
    observer_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
    observer_panel.offset_left = 8
    observer_panel.offset_top = 56
    observer_panel.offset_right = 330
    observer_panel.offset_bottom = 260
    observer_panel.visible = false
    observer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(observer_panel)

    var observer_vbox := VBoxContainer.new()
    observer_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    observer_vbox.offset_left = 6
    observer_vbox.offset_top = 6
    observer_vbox.offset_right = -6
    observer_vbox.offset_bottom = -6
    observer_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
    observer_panel.add_child(observer_vbox)

    observer_vbox.add_child(_make_label(Locale.t("OBSERVER"), 13))
    observer_label = _make_label("", 12)
    observer_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    observer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    observer_vbox.add_child(observer_label)

    # ---- Direct-control hint (Part 16) -------------------------------------------
    control_hint_label = _make_label("", 14)
    control_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
    control_hint_label.offset_left = -320
    control_hint_label.offset_right = 320
    control_hint_label.offset_top = -110
    control_hint_label.offset_bottom = -86
    control_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    control_hint_label.add_theme_color_override("font_color", Color(0.5, 1.0, 0.6))
    control_hint_label.visible = false
    add_child(control_hint_label)

    # ---- Special-power bar (Parts 15/19, bottom centre) --------------------
    power_bar = VBoxContainer.new()
    power_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
    power_bar.offset_left = -510
    power_bar.offset_right = 510
    power_bar.offset_top = -82
    power_bar.offset_bottom = -42
    power_bar.alignment = BoxContainer.ALIGNMENT_END
    power_bar.add_theme_constant_override("separation", 2)
    add_child(power_bar)
    _power_row = HBoxContainer.new()
    _power_row.alignment = BoxContainer.ALIGNMENT_CENTER
    _power_row.add_theme_constant_override("separation", 6)
    power_bar.add_child(_power_row)

    # ---- End-of-match score screen (Part 14) ----------------------------------
    score_panel = Panel.new()
    score_panel.set_anchors_preset(Control.PRESET_CENTER)
    score_panel.custom_minimum_size = Vector2(560, 280)
    score_panel.offset_left = -280
    score_panel.offset_top = -60
    score_panel.offset_right = 280
    score_panel.offset_bottom = 220
    score_panel.visible = false
    add_child(score_panel)

    var score_vbox := VBoxContainer.new()
    score_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    score_vbox.offset_left = 14
    score_vbox.offset_top = 10
    score_vbox.offset_right = -14
    score_vbox.offset_bottom = -10
    score_panel.add_child(score_vbox)

    score_vbox.add_child(_make_label(Locale.t("MATCH RESULTS"), 16))
    score_label = _make_label("", 13)
    score_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    score_vbox.add_child(score_label)

    var score_buttons := HBoxContainer.new()
    score_buttons.add_theme_constant_override("separation", 12)
    score_vbox.add_child(score_buttons)

    var play_again_btn := Button.new()
    play_again_btn.text = Locale.t("PLAY AGAIN")
    play_again_btn.custom_minimum_size = Vector2(160, 36)
    play_again_btn.pressed.connect(func() -> void: play_again_pressed.emit())
    score_buttons.add_child(play_again_btn)

    var menu_btn := Button.new()
    menu_btn.text = Locale.t("MAIN MENU")
    menu_btn.custom_minimum_size = Vector2(160, 36)
    menu_btn.pressed.connect(func() -> void: main_menu_pressed.emit())
    score_buttons.add_child(menu_btn)

    # ---- In-game chat (bottom-left, network matches only) --------------------
    var chat_box := VBoxContainer.new()
    chat_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    chat_box.offset_left = 8
    chat_box.offset_top = -210
    chat_box.offset_right = 470
    chat_box.offset_bottom = -44
    chat_box.alignment = BoxContainer.ALIGNMENT_END
    chat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(chat_box)

    chat_log_label = _make_label("", 12)
    chat_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    chat_log_label.visible = false
    chat_log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    chat_box.add_child(chat_log_label)

    chat_input = LineEdit.new()
    chat_input.placeholder_text = "Press Enter to chat"
    chat_input.visible = false
    chat_input.text_submitted.connect(_on_chat_text_submitted)
    chat_box.add_child(chat_input)

    # ---- Game-over banner (hidden until the match ends) ----------------------
    game_over_label = _make_label("", 54)
    game_over_label.set_anchors_preset(Control.PRESET_CENTER)
    game_over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    game_over_label.visible = false
    add_child(game_over_label)

    # ---- Pause / system menu -------------------------------------------------
    pause_panel = Panel.new()
    pause_panel.set_anchors_preset(Control.PRESET_CENTER)
    pause_panel.offset_left = -170
    pause_panel.offset_top = -130
    pause_panel.offset_right = 170
    pause_panel.offset_bottom = 130
    pause_panel.visible = false
    add_child(pause_panel)

    var pause_vbox := VBoxContainer.new()
    pause_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
    pause_vbox.offset_left = 18
    pause_vbox.offset_top = 14
    pause_vbox.offset_right = -18
    pause_vbox.offset_bottom = -14
    pause_vbox.add_theme_constant_override("separation", 10)
    pause_panel.add_child(pause_vbox)

    pause_vbox.add_child(_make_label(Locale.t("GAME MENU"), 20))
    pause_note_label = _make_label("", 12)
    pause_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    pause_vbox.add_child(pause_note_label)

    var resume_btn := Button.new()
    resume_btn.text = Locale.t("RESUME  [Esc]")
    resume_btn.custom_minimum_size = Vector2(0, 38)
    resume_btn.pressed.connect(func() -> void: resume_pressed.emit())
    pause_vbox.add_child(resume_btn)

    pause_speed_button = Button.new()
    pause_speed_button.text = "GAME SPEED: 1.0x"
    pause_speed_button.custom_minimum_size = Vector2(0, 38)
    pause_speed_button.pressed.connect(func() -> void: speed_pressed.emit())
    pause_vbox.add_child(pause_speed_button)

    pause_save_button = Button.new()
    pause_save_button.text = Locale.t("SAVE GAME  [F5]")
    pause_save_button.custom_minimum_size = Vector2(0, 38)
    pause_save_button.pressed.connect(func() -> void: save_game_pressed.emit())
    pause_vbox.add_child(pause_save_button)

    var quit_btn := Button.new()
    quit_btn.text = Locale.t("SAVE REPLAY & QUIT")
    quit_btn.custom_minimum_size = Vector2(0, 38)
    quit_btn.pressed.connect(func() -> void: quit_pressed.emit())
    pause_vbox.add_child(quit_btn)


func _make_label(text_in: String, font_size: int) -> Label:
    var l := Label.new()
    l.text = text_in
    if _font != null:
        l.add_theme_font_override("font", _font)
    l.add_theme_font_size_override("font_size", font_size)
    return l


# ---- Public update API -----------------------------------------------------

func set_tick(n: int) -> void:    tick_label.text = "TICK: %d" % n
func set_fps(n: int) -> void:     fps_label.text  = "FPS: %d" % n
func set_selected(n: int) -> void: sel_label.text = "SEL: %d" % n
func set_credits(n: int, capped: bool = false) -> void:
    credits_label.text = "$%d" % n
    if capped:
        credits_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
        credits_label.tooltip_text = "Silos needed — harvested credits above storage are lost"
    else:
        credits_label.add_theme_color_override("font_color", Color(1, 1, 1))
        credits_label.tooltip_text = ""
func set_power(drain: int, generated: int, low: bool = false) -> void:
    power_label.text = "PWR %d/%d" % [drain, generated]
    if low:
        power_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
        power_label.tooltip_text = "Low power — production is slowed"
    else:
        power_label.add_theme_color_override("font_color", Color(1, 1, 1))
        power_label.tooltip_text = ""
func set_tech(n: int) -> void:    tech_label.text = "TECH %d" % n
func set_upgrades(n: int) -> void: upg_label.text = "UPG: %d" % n
func set_queue(n: int) -> void:   queue_label.text = "BUILD: %d" % n
func set_kills(k: int, l: int) -> void: kills_label.text = "K:%d L:%d" % [k, l]
func set_map_info(s: String) -> void: map_label.text = s
func show_game_over(text_in: String, color: Color) -> void:
    if game_over_label == null:
        return
    game_over_label.text = text_in
    game_over_label.add_theme_color_override("font_color", color)
    game_over_label.visible = true
func set_minimap(tex: Texture2D) -> void:
    if minimap_rect != null:
        minimap_rect.texture = tex


func _on_minimap_gui_input(event: InputEvent) -> void:
    if not (event is InputEventMouseButton):
        return
    if not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
        return
    if minimap_rect.texture == null:
        return
    var ctrl_size: Vector2 = minimap_rect.size
    var tex_size: Vector2 = minimap_rect.texture.get_size()
    if tex_size.x <= 0.0 or tex_size.y <= 0.0:
        return
    var scale_f: float = minf(ctrl_size.x / tex_size.x, ctrl_size.y / tex_size.y)
    var draw_size: Vector2 = tex_size * scale_f
    var origin: Vector2 = (ctrl_size - draw_size) * 0.5
    var local: Vector2 = (event.position - origin) / draw_size
    if local.x < 0.0 or local.y < 0.0 or local.x > 1.0 or local.y > 1.0:
        return
    minimap_clicked.emit(local)


func show_pause_menu(show_menu: bool, note: String = "", show_speed: bool = true) -> void:
    if pause_panel == null:
        return
    pause_panel.visible = show_menu
    if pause_note_label != null:
        pause_note_label.text = note
    if pause_speed_button != null:
        pause_speed_button.visible = show_speed
    if pause_save_button != null:
        pause_save_button.visible = show_speed


func is_pause_menu_open() -> bool:
    return pause_panel != null and pause_panel.visible


func set_speed_label(text_in: String) -> void:
    if pause_speed_button != null:
        pause_speed_button.text = text_in


# ---- Network status + chat API ------------------------------------------------

func set_net_status(s: String) -> void:
    if net_status_label != null:
        net_status_label.text = s


func set_alert(s: String) -> void:
    if alert_label == null:
        return
    alert_label.text = s
    alert_label.visible = not s.is_empty()


func set_superweapon_warning(s: String) -> void:
    if superweapon_warning_label == null:
        return
    superweapon_warning_label.text = s
    superweapon_warning_label.visible = not s.is_empty()


# ---- Mission / power / score API (Parts 14-15) ---------------------------------

func update_mission_panel(objective_lines: Array, message_lines: Array) -> void:
    if mission_panel == null:
        return
    if objective_lines.is_empty() and message_lines.is_empty():
        mission_panel.visible = false
        return
    mission_panel.visible = true
    var text: String = "\n".join(objective_lines)
    if not message_lines.is_empty():
        if not text.is_empty():
            text += "\n\n"
        text += "\n".join(message_lines)
    mission_label.text = text


# Support-power bar (Part 19): one button per entry {"id", "label", "ready"}.
func update_power_buttons(entries: Array) -> void:
    if power_bar == null or _power_row == null:
        return
    while _power_buttons.size() < entries.size():
        var btn := Button.new()
        btn.add_theme_font_size_override("font_size", 11)
        btn.custom_minimum_size = Vector2(150, 34)
        btn.pressed.connect(_on_power_bar_pressed.bind(_power_buttons.size()))
        _power_row.add_child(btn)
        _power_buttons.append(btn)
    for i in _power_buttons.size():
        var b: Button = _power_buttons[i]
        if i >= entries.size():
            b.visible = false
            continue
        var entry: Dictionary = entries[i]
        b.visible = true
        b.text = String(entry.get("label", ""))
        b.disabled = not bool(entry.get("ready", false))
        b.set_meta("power_id", entry.get("id", &""))


func _on_power_bar_pressed(index: int) -> void:
    if index < 0 or index >= _power_buttons.size():
        return
    var pid = _power_buttons[index].get_meta("power_id")
    if pid != null and StringName(String(pid)) != &"":
        power_pressed.emit(StringName(String(pid)))


func update_observer_panel(text_in: String) -> void:
    if observer_panel == null:
        return
    if text_in.is_empty():
        observer_panel.visible = false
        return
    observer_panel.visible = true
    observer_label.text = text_in


func set_control_hint(text_in: String) -> void:
    if control_hint_label == null:
        return
    control_hint_label.text = text_in
    control_hint_label.visible = not text_in.is_empty()


func show_score_screen(text_in: String) -> void:
    if score_panel == null:
        return
    score_label.text = text_in
    score_panel.visible = true


func set_chat_enabled(enabled: bool) -> void:
    _chat_enabled = enabled
    if chat_log_label != null:
        chat_log_label.visible = enabled and not _chat_lines.is_empty()
    if not enabled and chat_input != null:
        chat_input.visible = false


func add_chat_line(line: String) -> void:
    _chat_lines.append(line)
    while _chat_lines.size() > 6:
        _chat_lines.pop_front()
    if chat_log_label != null:
        chat_log_label.text = "\n".join(_chat_lines)
        chat_log_label.visible = _chat_enabled


func activate_chat() -> void:
    if not _chat_enabled or chat_input == null:
        return
    chat_input.visible = true
    chat_input.grab_focus()


func is_chat_active() -> bool:
    return chat_input != null and chat_input.visible


func _on_chat_text_submitted(text: String) -> void:
    chat_input.clear()
    chat_input.visible = false
    chat_input.release_focus()
    if not text.strip_edges().is_empty():
        chat_submitted.emit(text)


# ---- Construction sidebar API ------------------------------------------------

# entries: [{ "id": StringName, "name": String, "cost": int, "tooltip": String }]
func setup_build_menu(entries: Array) -> void:
    if _build_list_vbox == null:
        return
    for child in _build_list_vbox.get_children():
        child.queue_free()
    _build_buttons.clear()
    for entry in entries:
        var bid: StringName = entry["id"]
        var btn := Button.new()
        btn.text = "%s  $%d" % [String(entry["name"]), int(entry["cost"])]
        btn.add_theme_font_size_override("font_size", 11)
        btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
        btn.tooltip_text = String(entry.get("tooltip", ""))
        _apply_button_icon(btn, String(entry.get("icon", "")))
        btn.pressed.connect(func() -> void: build_item_pressed.emit(bid))
        _build_list_vbox.add_child(btn)
        _build_buttons[bid] = btn


func _apply_button_icon(btn: Button, icon_path: String) -> void:
    if icon_path.is_empty() or not ResourceLoader.exists(icon_path):
        return
    var tex = ResourceLoader.load(icon_path)
    if tex is Texture2D:
        btn.icon = tex
        btn.expand_icon = true
        btn.add_theme_constant_override("icon_max_width", 26)


func update_build_menu(status: String, show_place: bool, show_cancel: bool, disabled: Dictionary) -> void:
    if build_status_label != null:
        build_status_label.text = status
    if place_button != null:
        place_button.visible = show_place
    if cancel_button != null:
        cancel_button.visible = show_cancel
    for bid in _build_buttons.keys():
        var btn: Button = _build_buttons[bid]
        if is_instance_valid(btn):
            btn.disabled = bool(disabled.get(bid, false))


# ---- Selected-building command panel API --------------------------------------

# cfg: { "visible": bool, "title": String, "queue_text": String,
#        "items": [{ "id": StringName, "label": String, "disabled": bool }],
#        "show_sell": bool, "show_repair": bool, "repair_active": bool,
#        "show_tech": bool, "show_deploy": bool, "show_cancel_unit": bool,
#        "show_unload": bool }
func update_selection_panel(cfg: Dictionary) -> void:
    if sel_panel == null:
        return
    var vis: bool = bool(cfg.get("visible", false))
    sel_panel.visible = vis
    if not vis:
        return
    sel_title_label.text = String(cfg.get("title", ""))
    sel_queue_label.text = String(cfg.get("queue_text", ""))

    var portrait_path: String = String(cfg.get("portrait", ""))
    if sel_portrait != null:
        if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
            var tex = ResourceLoader.load(portrait_path)
            if tex is Texture2D:
                sel_portrait.texture = tex
                sel_portrait.visible = true
            else:
                sel_portrait.texture = null
                sel_portrait.visible = false
        else:
            sel_portrait.texture = null
            sel_portrait.visible = false

    var items: Array = cfg.get("items", [])
    var ids: Array = []
    for it in items:
        ids.append(it["id"])
    if ids != _sel_item_ids:
        _sel_item_ids = ids.duplicate()
        for child in _sel_items_vbox.get_children():
            child.queue_free()
        _sel_item_buttons.clear()
        for it in items:
            var iid: StringName = it["id"]
            var btn := Button.new()
            btn.text = String(it["label"])
            btn.add_theme_font_size_override("font_size", 11)
            btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
            btn.tooltip_text = String(it.get("tooltip", ""))
            _apply_button_icon(btn, String(it.get("icon", "")))
            btn.pressed.connect(func() -> void: production_item_pressed.emit(iid))
            _sel_items_vbox.add_child(btn)
            _sel_item_buttons[iid] = btn
    for it in items:
        var btn2: Button = _sel_item_buttons.get(it["id"])
        if btn2 != null and is_instance_valid(btn2):
            btn2.disabled = bool(it.get("disabled", false))

    tech_button.visible = bool(cfg.get("show_tech", false))
    repair_button.visible = bool(cfg.get("show_repair", false))
    repair_button.text = Locale.t("STOP REPAIR") if bool(cfg.get("repair_active", false)) else Locale.t("REPAIR")
    sell_button.visible = bool(cfg.get("show_sell", false))
    deploy_button.visible = bool(cfg.get("show_deploy", false))
    cancel_unit_button.visible = bool(cfg.get("show_cancel_unit", false))
    unload_button.visible = bool(cfg.get("show_unload", false))