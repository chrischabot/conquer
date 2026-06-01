# FogOverlay — presentation-side fog of war veil (Part 9).
#
# A single transparent plane above the battlefield samples a one-texel-per-cell
# fog texture for the local player: unexplored cells render as near-black
# shroud, explored-but-fogged cells as a dark tint, visible cells as clear.
# The texture is rebuilt only when the sim VisionSystem's version changes
# (every VisionSystem.UPDATE_INTERVAL ticks), reading the packed layers
# directly for speed. Presentation-only; never feeds back into the sim.

class_name FogOverlay
extends Node3D

const PLANE_HEIGHT: float = 9.0
const PLANE_MARGIN: float = 90.0
const SHADER_PATH: String = "res://presentation/shaders/fog_overlay.gdshader"

const BYTE_UNEXPLORED: int = 8
const BYTE_FOGGED: int = 160
const BYTE_VISIBLE: int = 255

var _map_w: int = 0
var _map_h: int = 0
var _player_id: int = 1
var _texture: ImageTexture = null
var _bytes: PackedByteArray = PackedByteArray()
var _last_version: int = -1


func setup(map_w: int, map_h: int, player_id: int) -> void:
    _map_w = map_w
    _map_h = map_h
    _player_id = player_id

    _bytes.resize(map_w * map_h)
    _bytes.fill(BYTE_UNEXPLORED)
    var img := Image.create_from_data(map_w, map_h, false, Image.FORMAT_R8, _bytes)
    _texture = ImageTexture.create_from_image(img)

    var plane := PlaneMesh.new()
    plane.size = Vector2(float(map_w) + PLANE_MARGIN * 2.0, float(map_h) + PLANE_MARGIN * 2.0)
    var mi := MeshInstance3D.new()
    mi.mesh = plane
    mi.position = Vector3(float(map_w) * 0.5, PLANE_HEIGHT, float(map_h) * 0.5)
    var mat := ShaderMaterial.new()
    if ResourceLoader.exists(SHADER_PATH):
        mat.shader = ResourceLoader.load(SHADER_PATH)
    mat.set_shader_parameter("fogmap", _texture)
    mat.set_shader_parameter("map_size", Vector2(float(map_w), float(map_h)))
    mi.material_override = mat
    add_child(mi)


# Rebuild the fog texture if the sim's vision state advanced.
func update_from(vision) -> void:
    if vision == null or _texture == null:
        return
    if vision.version == _last_version:
        return
    _last_version = vision.version

    var layer_base: int = _player_id * vision.height
    for cy in _map_h:
        var src_row: int = (layer_base + cy) * vision.width
        var dst_row: int = cy * _map_w
        for cx in _map_w:
            var b: int = BYTE_UNEXPLORED
            if vision.visible_flat[src_row + cx] != 0:
                b = BYTE_VISIBLE
            elif vision.explored_flat[src_row + cx] != 0:
                b = BYTE_FOGGED
            _bytes[dst_row + cx] = b

    var img := Image.create_from_data(_map_w, _map_h, false, Image.FORMAT_R8, _bytes)
    _texture.update(img)