# MoveMarker — a 0.6 s expanding-fading ring rendered at a right-click move
# destination. Spawned by GameWorld; self-removes when its lifetime ends.

class_name MoveMarker
extends Node3D

const LIFETIME: float = 0.6

var _life: float = 0.0
var _ring: MeshInstance3D = null
var _mat: StandardMaterial3D = null


func _ready() -> void:
    _ring = MeshInstance3D.new()
    var torus := TorusMesh.new()
    torus.inner_radius = 0.32
    torus.outer_radius = 0.42
    _ring.mesh = torus
    _ring.position = Vector3(0.0, 0.05, 0.0)
    _mat = StandardMaterial3D.new()
    _mat.albedo_color = Color(1.0, 0.85, 0.10, 1.0)
    _mat.emission_enabled = true
    _mat.emission = Color(0.95, 0.65, 0.10)
    _mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _ring.material_override = _mat
    add_child(_ring)


func _process(delta: float) -> void:
    _life += delta
    var t: float = _life / LIFETIME
    if t >= 1.0:
        queue_free()
        return
    var s: float = 1.0 + t * 1.8
    _ring.scale = Vector3(s, 1.0, s)
    _mat.albedo_color.a = 1.0 - t
    _mat.emission_energy_multiplier = (1.0 - t) * 1.5