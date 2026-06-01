# UnitView — the presentation-side avatar of one simulation Entity.
#
# Constructed by the GameWorld after a sim entity is spawned. The GameWorld
# updates `position` each render frame by interpolating between the previous
# and current snapshot, and feeds health / rank / facing so the view can show
# a health bar, veterancy stars, damage smoke and smooth rotation. Selection
# state is purely visual; the player input layer flips it via set_selected().
#
# Per-type customisation:
#   * mesh_scene  — glTF model for this unit type
#   * scale_mult  — mesh + collider scale (small scouts vs heavy tanks)
#   * ring_radius — selection ring radius (and faction disc radius)
#   * faction_color — colour of the small ground disc that always shows
#   * is_building — buildings do not rotate with movement and rise on placement

class_name UnitView
extends Node3D

const UNIT_LAYER: int = 1 << 1

@export var entity_id: int = 0
@export var mesh_scene: PackedScene = null
@export var scale_mult: float = 0.6
@export var ring_radius: float = 0.55
@export var faction_color: Color = Color(0.35, 0.75, 1.00)   # default = friendly blue
@export var is_building: bool = false
@export var unit_class: StringName = &"vehicle"

const RING_THICK: float = 0.07
const TURN_SPEED: float = 9.0          # radians/sec toward the target yaw
const RISE_TIME: float = 0.55          # construction / production rise-in
const PARTICLE_DIR: String = "res://art/kenney/particle-pack/PNG (Transparent)/"

var _selected: bool = false
var _ring: MeshInstance3D
var _faction_disc: MeshInstance3D

# Mesh root (rotated for facing, scaled for the rise-in animation).
var _mesh_root: Node3D = null
var _target_yaw: float = 0.0
var _has_target_yaw: bool = false
var _rise_left: float = 0.0

# Health bar / rank / damage smoke.
var _bar_holder: Node3D = null
var _bar_bg: MeshInstance3D = null
var _bar_fg: MeshInstance3D = null
var _bar_fg_mat: StandardMaterial3D = null
var _bar_width: float = 1.0
var _bar_height_y: float = 1.2
var _health_ratio: float = 1.0
var _rank_sprites: Array = []
var _rank: int = 0
var _smoke: Sprite3D = null

var _moving: bool = false
var _move_phase: float = 0.0
var _idle_phase: float = 0.0
var _recoil: float = 0.0
var _dying: bool = false
var _death_time: float = 0.0
const DEATH_TIME: float = 0.9


func _ready() -> void:
    _bar_width = max(0.7, ring_radius * 1.6)
    _bar_height_y = max(0.85, ring_radius * 1.35) + (0.55 if is_building else 0.0)
    _idle_phase = float((entity_id * 137) % 628) / 100.0

    # Primary mesh (or BoxMesh fallback if asset missing) under a dedicated
    # root so facing rotation and rise-in scaling never disturb the collider.
    _mesh_root = Node3D.new()
    add_child(_mesh_root)
    if mesh_scene != null:
        var inst: Node3D = mesh_scene.instantiate()
        inst.scale = Vector3(scale_mult, scale_mult, scale_mult)
        _mesh_root.add_child(inst)
    else:
        var box := MeshInstance3D.new()
        box.mesh = BoxMesh.new()
        box.scale = Vector3(scale_mult * 0.8, scale_mult * 0.8, scale_mult * 0.8)
        _mesh_root.add_child(box)

    # Faction disc — small flat cylinder on the ground in faction colour.
    _faction_disc = MeshInstance3D.new()
    var disc := CylinderMesh.new()
    disc.height = 0.02
    disc.top_radius = ring_radius * 0.95
    disc.bottom_radius = ring_radius * 0.95
    _faction_disc.mesh = disc
    _faction_disc.position = Vector3(0.0, 0.01, 0.0)
    var dm := StandardMaterial3D.new()
    dm.albedo_color = Color(faction_color.r, faction_color.g, faction_color.b, 0.55)
    dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _faction_disc.material_override = dm
    add_child(_faction_disc)

    # Selection ring (green TorusMesh; hidden by default).
    _ring = MeshInstance3D.new()
    var torus := TorusMesh.new()
    torus.inner_radius = ring_radius - RING_THICK
    torus.outer_radius = ring_radius
    _ring.mesh = torus
    _ring.position = Vector3(0.0, 0.04, 0.0)
    var rm := StandardMaterial3D.new()
    rm.albedo_color = Color(0.25, 1.00, 0.35)
    rm.emission_enabled = true
    rm.emission = Color(0.15, 0.55, 0.20)
    rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _ring.material_override = rm
    _ring.visible = false
    add_child(_ring)

    # Picking collider — sized to ring_radius so big buildings are easy to click.
    var body := StaticBody3D.new()
    body.collision_layer = UNIT_LAYER
    body.collision_mask = 0
    body.set_meta("entity_id", entity_id)
    var shape := CollisionShape3D.new()
    var sph := SphereShape3D.new()
    sph.radius = max(0.4, ring_radius)
    shape.shape = sph
    shape.position = Vector3(0.0, max(0.3, ring_radius * 0.6), 0.0)
    body.add_child(shape)
    add_child(body)

    _build_health_bar()
    _build_smoke()


# ---- Health bar / rank / smoke construction -------------------------------------

func _build_health_bar() -> void:
    _bar_holder = Node3D.new()
    _bar_holder.position = Vector3(0.0, _bar_height_y, 0.0)
    _bar_holder.visible = false
    add_child(_bar_holder)

    _bar_bg = MeshInstance3D.new()
    var bg_quad := QuadMesh.new()
    bg_quad.size = Vector2(_bar_width, 0.10)
    _bar_bg.mesh = bg_quad
    var bg_mat := StandardMaterial3D.new()
    bg_mat.albedo_color = Color(0.05, 0.05, 0.06, 0.85)
    bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    bg_mat.no_depth_test = true
    _bar_bg.material_override = bg_mat
    _bar_holder.add_child(_bar_bg)

    _bar_fg = MeshInstance3D.new()
    var fg_quad := QuadMesh.new()
    fg_quad.size = Vector2(_bar_width, 0.075)
    _bar_fg.mesh = fg_quad
    _bar_fg.position = Vector3(0.0, 0.0, 0.012)
    _bar_fg_mat = StandardMaterial3D.new()
    _bar_fg_mat.albedo_color = Color(0.25, 0.95, 0.3)
    _bar_fg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _bar_fg_mat.no_depth_test = true
    _bar_fg.material_override = _bar_fg_mat
    _bar_holder.add_child(_bar_fg)


func _build_smoke() -> void:
    var smoke_path: String = PARTICLE_DIR + "smoke_05.png"
    if not ResourceLoader.exists(smoke_path):
        return
    _smoke = Sprite3D.new()
    _smoke.texture = ResourceLoader.load(smoke_path)
    _smoke.modulate = Color(0.25, 0.24, 0.23, 0.8)
    _smoke.shaded = false
    _smoke.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    _smoke.pixel_size = 0.0035 * max(1.0, ring_radius)
    _smoke.position = Vector3(0.12, _bar_height_y * 0.75, 0.0)
    _smoke.visible = false
    add_child(_smoke)


# ---- Public API ------------------------------------------------------------------

func set_selected(s: bool) -> void:
    _selected = s
    if _ring != null:
        _ring.visible = s and not _dying
    _update_bar_visibility()


func is_selected() -> bool:
    return _selected


# Health ratio in [0, 1]; drives the bar, its colour and the damage smoke.
func set_health_ratio(ratio: float) -> void:
    _health_ratio = clampf(ratio, 0.0, 1.0)
    if _bar_fg != null:
        _bar_fg.scale = Vector3(max(0.02, _health_ratio), 1.0, 1.0)
        _bar_fg.position.x = -(1.0 - _health_ratio) * _bar_width * 0.5
        if _health_ratio > 0.66:
            _bar_fg_mat.albedo_color = Color(0.25, 0.95, 0.3)
        elif _health_ratio > 0.33:
            _bar_fg_mat.albedo_color = Color(0.95, 0.85, 0.2)
        else:
            _bar_fg_mat.albedo_color = Color(0.95, 0.3, 0.2)
    if _smoke != null:
        _smoke.visible = _health_ratio < 0.4 and _health_ratio > 0.0
    _update_bar_visibility()


# Veterancy rank (0..2) shown as small stars above the health bar.
func set_rank(rank: int) -> void:
    if rank == _rank:
        return
    _rank = rank
    for s in _rank_sprites:
        if is_instance_valid(s):
            s.queue_free()
    _rank_sprites.clear()
    if rank <= 0:
        return
    var star_path: String = PARTICLE_DIR + "star_05.png"
    if not ResourceLoader.exists(star_path):
        return
    var tex: Texture2D = ResourceLoader.load(star_path)
    var col: Color = Color(0.85, 0.85, 0.9) if rank == 1 else Color(1.0, 0.84, 0.25)
    for i in rank:
        var star := Sprite3D.new()
        star.texture = tex
        star.modulate = col
        star.shaded = false
        star.billboard = BaseMaterial3D.BILLBOARD_ENABLED
        star.no_depth_test = true
        star.pixel_size = 0.0009
        star.position = Vector3(-0.12 + 0.24 * i, _bar_height_y + 0.18, 0.0)
        add_child(star)
        _rank_sprites.append(star)


# Smoothly turn the mesh toward a world-space heading (radians around Y).
func set_heading(yaw: float) -> void:
    _target_yaw = yaw
    _has_target_yaw = true


# Instantly face a world point (used when firing).
func face_point(world_target: Vector3) -> void:
    var d: Vector3 = world_target - global_position
    if Vector2(d.x, d.z).length() < 0.05:
        return
    set_heading(atan2(-d.x, -d.z))


# Construction / production rise-in.
func play_spawn_rise() -> void:
    _rise_left = RISE_TIME
    if _mesh_root != null:
        _mesh_root.scale = Vector3(0.05, 0.05, 0.05)


func set_moving(m: bool) -> void:
    _moving = m


func play_fire_recoil() -> void:
    _recoil = 1.0


func play_death() -> void:
    if _dying:
        return
    _dying = true
    _selected = false
    if _ring != null:
        _ring.visible = false
    if _bar_holder != null:
        _bar_holder.visible = false
    if _smoke != null:
        _smoke.visible = false
    for s in _rank_sprites:
        if is_instance_valid(s):
            s.visible = false
    for child in get_children():
        if child is StaticBody3D:
            (child as StaticBody3D).collision_layer = 0


# ---- Per-frame animation -----------------------------------------------------------

func _process(delta: float) -> void:
    _idle_phase += delta

    # Death animation runs to completion and frees the view.
    if _dying:
        _death_time += delta
        var dt: float = _death_time / DEATH_TIME
        if dt >= 1.0:
            queue_free()
            return
        if _mesh_root != null:
            if unit_class == &"aircraft":
                position.y = maxf(position.y - delta * 7.0, 0.15)
                _mesh_root.rotation.z += delta * 4.0
                _mesh_root.rotation.x += delta * 1.5
            elif is_building:
                var collapse: float = maxf(0.06, 1.0 - dt * dt)
                _mesh_root.scale = Vector3(1.0 + dt * 0.15, collapse, 1.0 + dt * 0.15)
            else:
                _mesh_root.rotation.z = minf(dt * 2.2, 1.35)
                _mesh_root.position.y = -dt * 0.3
        return

    # Smooth facing (mobile units only).
    if _has_target_yaw and not is_building and _mesh_root != null:
        var current: float = _mesh_root.rotation.y
        var diff: float = wrapf(_target_yaw - current, -PI, PI)
        var step: float = TURN_SPEED * delta
        if absf(diff) <= step:
            _mesh_root.rotation.y = _target_yaw
        else:
            _mesh_root.rotation.y = current + signf(diff) * step

    # Rise-in animation.
    if _rise_left > 0.0 and _mesh_root != null:
        _rise_left = maxf(0.0, _rise_left - delta)
        var t: float = 1.0 - _rise_left / RISE_TIME
        var s: float = 0.05 + 0.95 * t * t
        _mesh_root.scale = Vector3(s, s, s)

    # Procedural movement / idle motion + recoil.
    if _recoil > 0.0:
        _recoil = maxf(0.0, _recoil - delta * 6.5)
    if _mesh_root != null and not is_building:
        var bob: float = 0.0
        var roll: float = 0.0
        var pitch: float = 0.0
        match unit_class:
            &"infantry":
                if _moving:
                    _move_phase += delta * 11.0
                    bob = absf(sin(_move_phase)) * 0.07
                    roll = sin(_move_phase * 0.5) * 0.07
                else:
                    bob = sin(_idle_phase * 1.7) * 0.015
            &"aircraft":
                bob = sin(_idle_phase * 2.3) * 0.14
                roll = sin(_idle_phase * 1.4) * 0.04
                if _moving:
                    pitch = -0.10
                    bob += 0.05
            &"naval":
                bob = sin(_idle_phase * 1.3) * 0.05
                roll = sin(_idle_phase * 0.85) * 0.05
                if _moving:
                    pitch = -0.03
            _:
                if _moving:
                    _move_phase += delta * 15.0
                    bob = absf(sin(_move_phase)) * 0.025
                    pitch = -0.05
                else:
                    bob = sin(_idle_phase * 1.1) * 0.006
        pitch += _recoil * 0.10
        _mesh_root.position.y = bob
        _mesh_root.rotation.x = pitch
        _mesh_root.rotation.z = roll
    elif _mesh_root != null and is_building and _rise_left <= 0.0:
        _mesh_root.position.y = 0.0

    # Selection ring pulse.
    if _ring != null and _ring.visible:
        var pulse: float = 1.0 + sin(_idle_phase * 4.5) * 0.06
        _ring.scale = Vector3(pulse, 1.0, pulse)

    # Camera-facing health bar / smoke drift.
    if _bar_holder != null and _bar_holder.visible:
        var cam: Camera3D = get_viewport().get_camera_3d()
        if cam != null:
            _bar_holder.global_rotation = cam.global_rotation
    if _smoke != null and _smoke.visible:
        _smoke.position.y = _bar_height_y * 0.75 + sin(Time.get_ticks_msec() * 0.004) * 0.06


func _update_bar_visibility() -> void:
    if _bar_holder == null:
        return
    _bar_holder.visible = visible and not _dying and (_health_ratio < 0.999 or _selected) and _health_ratio > 0.0