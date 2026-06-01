# RtsCamera — a classic 3D-RTS camera that orbits a "focus" point.
#
# Controls:
#   WASD / Arrow keys — pan focus (yaw-relative, so 'W' always means away)
#   Q / E             — rotate yaw
#   Mouse wheel       — zoom (clamped between min/max distance)
#
# The focus point is clamped to the configured map bounds so the camera can't
# fly off the edge. Discipline: this lives entirely in the presentation layer.
# It never reads from or writes to the simulation.

class_name RtsCamera
extends Camera3D

@export var focus: Vector3 = Vector3(60.0, 0.0, 60.0)
@export var distance: float = 38.0
@export var min_distance: float = 10.0
@export var max_distance: float = 90.0
@export var pitch_deg: float = 55.0
@export var yaw_deg: float = 0.0
@export var pan_speed: float = 28.0
@export var zoom_step: float = 5.0
@export var rotate_speed_deg: float = 90.0

# Bounds the focus point in the X/Z plane. Set by GameWorld at build time.
@export var bounds_min: Vector3 = Vector3(0.0, 0.0, 0.0)
@export var bounds_max: Vector3 = Vector3(120.0, 0.0, 120.0)

@export var edge_scroll_enabled: bool = true
@export var edge_scroll_margin: float = 14.0
var _shake: float = 0.0


func _ready() -> void:
    current = true
    _apply_transform()


func add_shake(amount: float) -> void:
    _shake = minf(_shake + amount, 1.2)


func _process(delta: float) -> void:
    var pan_input := Vector3.ZERO
    if Input.is_action_pressed("ui_up") or Input.is_key_pressed(KEY_W):
        pan_input.z -= 1
    if Input.is_action_pressed("ui_down") or Input.is_key_pressed(KEY_S):
        pan_input.z += 1
    if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
        pan_input.x -= 1
    if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
        pan_input.x += 1

    # Screen-edge scrolling: pushing the mouse against the window edge pans.
    if edge_scroll_enabled and get_window().has_focus():
        var mouse: Vector2 = get_viewport().get_mouse_position()
        var vsize: Vector2 = get_viewport().get_visible_rect().size
        if mouse.x >= 0.0 and mouse.y >= 0.0 and mouse.x <= vsize.x and mouse.y <= vsize.y:
            if mouse.x <= edge_scroll_margin:
                pan_input.x -= 1
            elif mouse.x >= vsize.x - edge_scroll_margin:
                pan_input.x += 1
            if mouse.y <= edge_scroll_margin:
                pan_input.z -= 1
            elif mouse.y >= vsize.y - edge_scroll_margin:
                pan_input.z += 1

    if pan_input.length() > 0.0:
        var yaw_rad := deg_to_rad(yaw_deg)
        var c := cos(yaw_rad)
        var s := sin(yaw_rad)
        var rotated := Vector3(
            pan_input.x * c - pan_input.z * s,
            0.0,
            pan_input.x * s + pan_input.z * c
        )
        focus += rotated.normalized() * pan_speed * delta
        _clamp_focus()
        _apply_transform()

    var rot_input := 0.0
    if Input.is_key_pressed(KEY_Q):
        rot_input -= 1.0
    if Input.is_key_pressed(KEY_E):
        rot_input += 1.0
    if rot_input != 0.0:
        yaw_deg += rot_input * rotate_speed_deg * delta
        _apply_transform()

    if _shake > 0.0:
        _shake = maxf(0.0, _shake - delta * 2.2)
        _apply_transform()


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP:
            distance = max(min_distance, distance - zoom_step)
            _apply_transform()
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
            distance = min(max_distance, distance + zoom_step)
            _apply_transform()


func set_bounds(bmin: Vector3, bmax: Vector3) -> void:
    bounds_min = bmin
    bounds_max = bmax
    _clamp_focus()
    _apply_transform()


func _clamp_focus() -> void:
    focus.x = clampf(focus.x, bounds_min.x, bounds_max.x)
    focus.z = clampf(focus.z, bounds_min.z, bounds_max.z)


func _apply_transform() -> void:
    var yaw_rad := deg_to_rad(yaw_deg)
    var pitch_rad := deg_to_rad(pitch_deg)
    var horiz := distance * cos(pitch_rad)
    var vert := distance * sin(pitch_rad)
    var cam_pos := focus + Vector3(
        -sin(yaw_rad) * horiz,
        vert,
        -cos(yaw_rad) * horiz
    )
    if _shake > 0.001:
        var t: float = Time.get_ticks_msec() / 1000.0
        cam_pos += Vector3(
            sin(t * 47.0) * 0.35,
            sin(t * 53.0 + 1.7) * 0.25,
            cos(t * 41.0 + 0.8) * 0.35
        ) * _shake
    look_at_from_position(cam_pos, focus, Vector3.UP)