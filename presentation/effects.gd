# Effects — presentation-side VFX factory (Part 17 release polish).
#
# Every effect is a small self-animating, self-freeing Node3D built from the
# Kenney CC0 particle-pack billboard textures (with an emissive quad fallback
# when the pack is not downloaded). Effects are spawned by GameWorld from the
# sim's frame_events feed; nothing in here touches the simulation.

class_name Effects
extends RefCounted

const PARTICLE_DIR: String = "res://art/kenney/particle-pack/PNG (Transparent)/"

# Candidate textures per effect kind (first existing file wins).
const TEXTURE_CANDIDATES: Dictionary = {
    &"explosion": ["explosion_04.png", "explosion_01.png", "explosion_07.png", "flame_05.png", "fire_02.png", "flare_01.png"],
    &"muzzle":    ["muzzle_01.png", "muzzle_02.png", "spark_05.png", "flare_01.png"],
    &"spark":     ["spark_04.png", "spark_03.png", "spark_05.png", "star_05.png"],
    &"smoke":     ["smoke_05.png", "smoke_03.png", "smoke_08.png", "smoke_06.png"],
    &"dust":      ["smoke_08.png", "smoke_04.png", "smoke_06.png"],
    &"scorch":    ["scorch_03.png", "scorch_01.png", "scorch_02.png"],
    &"flash":     ["flare_01.png", "light_01.png", "circle_05.png"],
}

static var _texture_cache: Dictionary = {}


static func _texture_for(kind: StringName) -> Texture2D:
    if _texture_cache.has(kind):
        return _texture_cache[kind]
    var tex: Texture2D = null
    for fname in TEXTURE_CANDIDATES.get(kind, []):
        var path: String = PARTICLE_DIR + String(fname)
        if ResourceLoader.exists(path):
            var loaded = ResourceLoader.load(path)
            if loaded is Texture2D:
                tex = loaded
                break
    _texture_cache[kind] = tex
    return tex


# ---- Public factory API -------------------------------------------------------

# A muzzle flash at the firing position, slightly toward the target.
static func muzzle_flash(parent: Node3D, pos: Vector3, toward: Vector3) -> void:
    var dir: Vector3 = (toward - pos)
    dir.y = 0.0
    if dir.length() > 0.01:
        dir = dir.normalized()
    var p: Vector3 = pos + dir * 0.45 + Vector3(0, 0.35, 0)
    parent.add_child(Puff.create(_texture_for(&"muzzle"), p, Color(1.0, 0.92, 0.55), 0.8, 0.14, 1.6))


# A small impact spark (direct-fire hit).
static func impact_spark(parent: Node3D, pos: Vector3) -> void:
    parent.add_child(Puff.create(_texture_for(&"spark"), pos + Vector3(0, 0.35, 0), Color(1.0, 0.85, 0.45), 0.7, 0.18, 1.7))


# An explosion scaled by splash radius (cells); leaves a brief smoke puff.
static func explosion(parent: Node3D, pos: Vector3, splash_cells: int = 0) -> void:
    var size: float = 1.2 + float(splash_cells) * 0.9
    parent.add_child(Puff.create(_texture_for(&"explosion"), pos + Vector3(0, 0.45, 0), Color(1.0, 0.78, 0.35), size, 0.32, 2.2))
    parent.add_child(Puff.create(_texture_for(&"smoke"), pos + Vector3(0, 0.8, 0), Color(0.35, 0.33, 0.31, 0.85), size * 0.9, 0.9, 1.3))
    if splash_cells >= 2:
        parent.add_child(Puff.create(_texture_for(&"flash"), pos + Vector3(0, 0.5, 0), Color(1.0, 0.95, 0.7), size * 1.5, 0.12, 1.2))


# A unit or structure death blast (bigger for structures).
static func death_blast(parent: Node3D, pos: Vector3, big: bool) -> void:
    var size: float = 2.6 if big else 1.4
    parent.add_child(Puff.create(_texture_for(&"explosion"), pos + Vector3(0, 0.5, 0), Color(1.0, 0.7, 0.3), size, 0.38, 2.0))
    parent.add_child(Puff.create(_texture_for(&"smoke"), pos + Vector3(0, 1.0, 0), Color(0.3, 0.28, 0.27, 0.9), size * 1.1, 1.2, 1.25))
    if big:
        parent.add_child(Puff.create(_texture_for(&"flash"), pos + Vector3(0, 0.6, 0), Color(1.0, 0.95, 0.75), size * 1.6, 0.15, 1.2))


# Construction dust when a structure is placed or rises.
static func build_dust(parent: Node3D, pos: Vector3, footprint: float = 2.0) -> void:
    parent.add_child(Puff.create(_texture_for(&"dust"), pos + Vector3(0, 0.35, 0), Color(0.62, 0.58, 0.5, 0.85), footprint * 0.9, 0.8, 1.5))


# A persistent-ish scorch decal that fades out slowly (left by big explosions).
static func scorch_mark(parent: Node3D, pos: Vector3, size: float = 1.6) -> void:
    var tex: Texture2D = _texture_for(&"scorch")
    if tex == null:
        return
    var decal := Puff.create(tex, pos + Vector3(0, 0.06, 0), Color(0.12, 0.11, 0.1, 0.85), size, 8.0, 1.0)
    decal.flat_on_ground = true
    parent.add_child(decal)


# ---- Inner classes --------------------------------------------------------------

# Puff — one billboard sprite that scales up and fades out, then frees itself.
class Puff:
    extends Node3D

    var lifetime: float = 0.3
    var grow: float = 1.6
    var start_scale: float = 1.0
    var color: Color = Color.WHITE
    var flat_on_ground: bool = false
    var _life: float = 0.0
    var _sprite: Sprite3D = null
    var _quad: MeshInstance3D = null
    var _quad_mat: StandardMaterial3D = null

    static func create(tex: Texture2D, pos: Vector3, col: Color, size: float, life: float, grow_in: float) -> Puff:
        var p := Puff.new()
        p.position = pos
        p.color = col
        p.lifetime = max(0.05, life)
        p.grow = grow_in
        p.start_scale = size
        p._build(tex)
        return p

    func _build(tex: Texture2D) -> void:
        if tex != null:
            _sprite = Sprite3D.new()
            _sprite.texture = tex
            _sprite.modulate = color
            _sprite.shaded = false
            _sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
            _sprite.no_depth_test = false
            _sprite.pixel_size = 0.004 * start_scale
            if flat_on_ground:
                _sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
                _sprite.rotation_degrees = Vector3(-90, 0, 0)
            add_child(_sprite)
        else:
            _quad = MeshInstance3D.new()
            var quad := QuadMesh.new()
            quad.size = Vector2(start_scale, start_scale)
            _quad.mesh = quad
            _quad_mat = StandardMaterial3D.new()
            _quad_mat.albedo_color = color
            _quad_mat.emission_enabled = true
            _quad_mat.emission = color
            _quad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
            _quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
            _quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
            _quad.material_override = _quad_mat
            add_child(_quad)

    func _process(delta: float) -> void:
        _life += delta
        var t: float = _life / lifetime
        if t >= 1.0:
            queue_free()
            return
        var s: float = 1.0 + t * (grow - 1.0)
        var fade: float = 1.0 - t * t
        if _sprite != null:
            _sprite.pixel_size = 0.004 * start_scale * s
            _sprite.modulate = Color(color.r, color.g, color.b, color.a * fade)
        elif _quad != null:
            _quad.scale = Vector3(s, s, s)
            _quad_mat.albedo_color = Color(color.r, color.g, color.b, color.a * fade)


# Tracer — a small glowing bolt reused frame-to-frame for in-flight projectiles.
# GameWorld owns a pool of these and repositions them every render frame from
# the sim's projectile list.
class Tracer:
    extends MeshInstance3D

    var _mat: StandardMaterial3D = null

    func _init() -> void:
        var sphere := SphereMesh.new()
        sphere.radius = 0.09
        sphere.height = 0.18
        mesh = sphere
        scale = Vector3(1.0, 1.0, 2.4)
        _mat = StandardMaterial3D.new()
        _mat.albedo_color = Color(1.0, 0.85, 0.4)
        _mat.emission_enabled = true
        _mat.emission = Color(1.0, 0.75, 0.3)
        _mat.emission_energy_multiplier = 2.2
        _mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        material_override = _mat
        visible = false

    func set_bolt_color(c: Color) -> void:
        _mat.albedo_color = c
        _mat.emission = c