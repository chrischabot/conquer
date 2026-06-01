# MapView — builds the visual representation of a generated MapData.
#
# Presentation-only: float math is fine here, nothing feeds back into the sim.
# Components built under a single parent node:
#   * Terraced heightmap ArrayMesh (smooth normals) + splat-map ShaderMaterial
#   * HeightMapShape3D ground collider (accurate ray picking on slopes)
#   * Translucent water plane over depressed water cells
#   * Prop scattering from MapData.props — MultiMesh per mesh variant where
#     possible, scene instancing as a fallback; wrecks/debris get a charred
#     material override
#   * A minimap ImageTexture for the HUD
#
# Height model: vertex height = average of adjacent cell levels * LEVEL_HEIGHT,
# with water cells depressed so the global water plane only floods them.
# height_at() reproduces the same surface for unit/prop placement.

class_name MapView
extends RefCounted

const LEVEL_HEIGHT: float = 1.4
const WATER_DEPRESS: float = 0.85
const WATER_SURFACE_Y: float = -0.25
const GROUND_LAYER: int = 1 << 0

const SHADER_PATH: String = "res://presentation/shaders/terrain_splatmap.gdshader"
const WATER_SHADER_PATH: String = "res://presentation/shaders/water.gdshader"
const POLYHAVEN_DIR: String = "res://art/polyhaven/%s/%s_"

# Texture set per biome: [base, rough/marsh, cliff/rock, accent].
const BIOME_TEXTURE_SETS: Dictionary = {
    &"plains":      ["aerial_grass_rock", "aerial_mud_1", "aerial_rocks_02", "aerial_sand"],
    &"mountainous": ["aerial_grass_rock", "aerial_rocks_02", "aerial_rocks_02", "aerial_mud_1"],
    &"swamp":       ["aerial_mud_1", "aerial_grass_rock", "aerial_rocks_02", "aerial_sand"],
    &"desert":      ["aerial_sand", "aerial_mud_1", "aerial_rocks_02", "aerial_grass_rock"],
}

const BIOME_FALLBACK_COLOR: Dictionary = {
    &"plains": Color(0.30, 0.45, 0.24),
    &"mountainous": Color(0.42, 0.42, 0.40),
    &"swamp": Color(0.26, 0.33, 0.22),
    &"desert": Color(0.72, 0.62, 0.42),
}

const BIOME_TINT: Dictionary = {
    &"plains": Color(0.80, 0.94, 0.74),
    &"mountainous": Color(0.88, 0.89, 0.87),
    &"swamp": Color(0.86, 0.97, 0.78),
    &"desert": Color(1.0, 0.94, 0.80),
}

const NATURE: String = "res://art/kenney/nature-kit/Models/GLTF format/"
const CARS: String = "res://art/kenney/car-kit/Models/GLB format/"
const TOWER: String = "res://art/kenney/tower-defense-kit/Models/GLB format/"

# Abstract prop type -> candidate mesh paths (existence-checked at runtime).
const PROP_MESHES: Dictionary = {
    &"tree_temperate": [
        NATURE + "tree_default.glb", NATURE + "tree_detailed.glb",
        NATURE + "tree_oak.glb", NATURE + "tree_simple.glb", NATURE + "tree_thin.glb",
    ],
    &"tree_pine": [
        NATURE + "tree_pineTallB_detailed.glb", NATURE + "tree_pineRoundA.glb",
        NATURE + "tree_pineTallA.glb", NATURE + "tree_pineSmallB.glb",
        NATURE + "tree_pineDefaultA.glb",
    ],
    &"tree_swamp": [
        NATURE + "tree_palm.glb", NATURE + "tree_palmShort.glb",
        NATURE + "tree_palmDetailedShort.glb", NATURE + "plant_bushLarge.glb",
    ],
    &"cactus": [
        NATURE + "cactus_short.glb", NATURE + "cactus_tall.glb",
        NATURE + "plant_bushSmall.glb",
    ],
    &"bush": [
        NATURE + "plant_bushDetailed.glb", NATURE + "plant_bush.glb",
        NATURE + "plant_bushSmall.glb",
    ],
    &"dry_bush": [
        NATURE + "plant_bushSmall.glb", NATURE + "grass_dense.glb", NATURE + "grass.glb",
    ],
    &"grass_tuft": [
        NATURE + "grass.glb", NATURE + "grass_dense.glb", NATURE + "grass_leafs.glb",
    ],
    &"mushroom": [
        NATURE + "mushroom_red.glb", NATURE + "mushroom_brown.glb",
        NATURE + "mushroom_redGroup.glb",
    ],
    &"rock_small": [
        NATURE + "rock_smallFlatA.glb", NATURE + "stone_smallI.glb",
        NATURE + "rock_smallA.glb", NATURE + "stone_smallA.glb",
    ],
    &"rock_large": [
        NATURE + "stone_largeE.glb", NATURE + "rock_largeA.glb",
        NATURE + "stone_largeA.glb", NATURE + "cliff_blockQuarter_rock.glb",
    ],
    &"stump": [
        NATURE + "stump_round.glb", NATURE + "stump_square.glb", NATURE + "log.glb",
    ],
    &"wreck_vehicle": [
        CARS + "ambulance.glb", CARS + "sedan.glb", CARS + "suv.glb",
        CARS + "truck.glb", CARS + "van.glb", CARS + "race.glb",
        CARS + "taxi.glb", CARS + "police.glb", CARS + "delivery.glb",
        CARS + "firetruck.glb", CARS + "tractor.glb", CARS + "hatchback-sports.glb",
    ],
    &"wreck_aircraft": [
        TOWER + "enemy-ufo-d.glb", TOWER + "enemy-ufo-c.glb", TOWER + "enemy-ufo-b.glb",
    ],
    &"debris_rubble": [
        TOWER + "detail-rocks.glb", TOWER + "detail-rocks-large.glb",
        TOWER + "detail-dirt.glb", TOWER + "detail-dirt-large.glb",
    ],
}

const MINIMAP_BASE: Dictionary = {
    &"plains": Color(0.32, 0.50, 0.25),
    &"mountainous": Color(0.46, 0.45, 0.42),
    &"swamp": Color(0.25, 0.36, 0.22),
    &"desert": Color(0.76, 0.66, 0.45),
}

const MINIMAP_ROUGH: Dictionary = {
    &"plains": Color(0.45, 0.42, 0.28),
    &"mountainous": Color(0.55, 0.50, 0.42),
    &"swamp": Color(0.33, 0.36, 0.26),
    &"desert": Color(0.65, 0.52, 0.36),
}


# ============================================================================
# Public API
# ============================================================================

# Builds all visual map components under `parent`. Returns { "minimap": ImageTexture }.
static func build(parent: Node3D, map: MapData) -> Dictionary:
    var heights: PackedFloat32Array = _vertex_heights(map)
    _build_terrain_mesh(parent, map, heights)
    _build_ground_collider(parent, map, heights)
    _build_water(parent, map)
    var prop_count: int = _scatter_props(parent, map)
    print("[map_view] Built %dx%d %s map: %d props, %d resource fields." %
        [map.width, map.height, String(map.biome_id), prop_count, map.resource_fields.size()])
    return {"minimap": _build_minimap(map)}


# Terrain surface height (world units) at a world-space XZ position.
static func height_at(map: MapData, wx: float, wz: float) -> float:
    var fx: float = clampf(wx, 0.0, float(map.width) - 0.001)
    var fz: float = clampf(wz, 0.0, float(map.height) - 0.001)
    var x0: int = int(fx)
    var z0: int = int(fz)
    var tx: float = fx - float(x0)
    var tz: float = fz - float(z0)
    var h00: float = _vertex_height(map, x0, z0)
    var h10: float = _vertex_height(map, x0 + 1, z0)
    var h01: float = _vertex_height(map, x0, z0 + 1)
    var h11: float = _vertex_height(map, x0 + 1, z0 + 1)
    var a: float = lerpf(h00, h10, tx)
    var b: float = lerpf(h01, h11, tx)
    return lerpf(a, b, tz)


# ============================================================================
# Heights
# ============================================================================

static func _cell_height(map: MapData, cx: int, cy: int) -> float:
    var h: float = float(map.get_elevation(cx, cy)) * LEVEL_HEIGHT
    if map.get_terrain(cx, cy) == MapData.CELL_WATER:
        h -= WATER_DEPRESS
    return h


static func _vertex_height(map: MapData, vx: int, vy: int) -> float:
    var total: float = 0.0
    var count: int = 0
    for cy in range(vy - 1, vy + 1):
        for cx in range(vx - 1, vx + 1):
            if not map.in_bounds(cx, cy):
                continue
            total += _cell_height(map, cx, cy)
            count += 1
    if count == 0:
        return 0.0
    return total / float(count)


static func _vertex_heights(map: MapData) -> PackedFloat32Array:
    var w1: int = map.width + 1
    var h1: int = map.height + 1
    var heights: PackedFloat32Array = PackedFloat32Array()
    heights.resize(w1 * h1)
    for vy in h1:
        for vx in w1:
            heights[vy * w1 + vx] = _vertex_height(map, vx, vy)
    return heights


# ============================================================================
# Terrain mesh + material
# ============================================================================

static func _build_terrain_mesh(parent: Node3D, map: MapData, heights: PackedFloat32Array) -> void:
    var w1: int = map.width + 1
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for cy in map.height:
        for cx in map.width:
            var v00 := Vector3(float(cx), heights[cy * w1 + cx], float(cy))
            var v10 := Vector3(float(cx + 1), heights[cy * w1 + cx + 1], float(cy))
            var v01 := Vector3(float(cx), heights[(cy + 1) * w1 + cx], float(cy + 1))
            var v11 := Vector3(float(cx + 1), heights[(cy + 1) * w1 + cx + 1], float(cy + 1))
            st.add_vertex(v00)
            st.add_vertex(v10)
            st.add_vertex(v11)
            st.add_vertex(v00)
            st.add_vertex(v11)
            st.add_vertex(v01)
    st.index()
    st.generate_normals()
    var mesh: ArrayMesh = st.commit()

    var mi := MeshInstance3D.new()
    mi.mesh = mesh
    mi.material_override = _make_terrain_material(map)
    parent.add_child(mi)


static func _make_terrain_material(map: MapData) -> Material:
    var sets: Array = BIOME_TEXTURE_SETS.get(map.biome_id, BIOME_TEXTURE_SETS[&"plains"])
    var shader_ok: bool = ResourceLoader.exists(SHADER_PATH)
    var textures_ok: bool = true
    for asset_id in sets:
        if not ResourceLoader.exists(POLYHAVEN_DIR % [asset_id, asset_id] + "diff_2k.jpg"):
            textures_ok = false
            break
    if not (shader_ok and textures_ok):
        var flat := StandardMaterial3D.new()
        flat.albedo_color = BIOME_FALLBACK_COLOR.get(map.biome_id, Color(0.3, 0.4, 0.3))
        return flat

    var smat := ShaderMaterial.new()
    smat.shader = ResourceLoader.load(SHADER_PATH)
    var slots: Array = ["mat1", "mat2", "mat3", "mat4"]
    for i in 4:
        var asset_id: String = sets[i]
        var base: String = POLYHAVEN_DIR % [asset_id, asset_id]
        smat.set_shader_parameter("%s_albedo" % slots[i], ResourceLoader.load(base + "diff_2k.jpg"))
        smat.set_shader_parameter("%s_normal" % slots[i], ResourceLoader.load(base + "nor_gl_2k.jpg"))
        smat.set_shader_parameter("%s_rough" % slots[i], ResourceLoader.load(base + "rough_2k.jpg"))
    smat.set_shader_parameter("splatmap", _build_splatmap(map))
    smat.set_shader_parameter("map_size", Vector2(float(map.width), float(map.height)))
    var tint: Color = BIOME_TINT.get(map.biome_id, Color(1, 1, 1))
    smat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
    return smat


static func _build_splatmap(map: MapData) -> ImageTexture:
    var img := Image.create(map.width, map.height, false, Image.FORMAT_RGBA8)
    var max_level: int = 1
    for i in map.elevation.size():
        if map.elevation[i] > max_level:
            max_level = map.elevation[i]
    for cy in map.height:
        for cx in map.width:
            var t: int = map.get_terrain(cx, cy)
            var lv: int = map.get_elevation(cx, cy)
            var w := Color(0, 0, 0, 0)
            match t:
                MapData.CELL_WATER:
                    w.g = 1.0
                MapData.CELL_CLIFF:
                    w.b = 1.0
                MapData.CELL_RAMP:
                    w.b = 0.55
                    w.r = 0.45
                MapData.CELL_ROUGH:
                    w.g = 1.0
                _:
                    var accent: float = float(lv) / float(max_level) * 0.35
                    var jitter: float = float((cx * 73856093 ^ cy * 19349663) & 0xFF) / 255.0 * 0.15
                    w.r = 1.0 - accent
                    w.a = accent + jitter
            img.set_pixel(cx, cy, w)
    return ImageTexture.create_from_image(img)


# ============================================================================
# Ground collider + water
# ============================================================================

static func _build_ground_collider(parent: Node3D, map: MapData, heights: PackedFloat32Array) -> void:
    var shape := HeightMapShape3D.new()
    shape.map_width = map.width + 1
    shape.map_depth = map.height + 1
    shape.map_data = heights
    var col := CollisionShape3D.new()
    col.shape = shape
    var body := StaticBody3D.new()
    body.collision_layer = GROUND_LAYER
    body.collision_mask = 0
    body.position = Vector3(float(map.width) * 0.5, 0.0, float(map.height) * 0.5)
    body.add_child(col)
    parent.add_child(body)


static func _build_water(parent: Node3D, map: MapData) -> void:
    var has_water: bool = false
    for i in map.terrain.size():
        if map.terrain[i] == MapData.CELL_WATER:
            has_water = true
            break
    if not has_water:
        return
    var plane := PlaneMesh.new()
    plane.size = Vector2(float(map.width), float(map.height))
    plane.subdivide_width = 48
    plane.subdivide_depth = 48
    var mi := MeshInstance3D.new()
    mi.mesh = plane
    mi.position = Vector3(float(map.width) * 0.5, WATER_SURFACE_Y, float(map.height) * 0.5)
    if ResourceLoader.exists(WATER_SHADER_PATH):
        var wmat := ShaderMaterial.new()
        wmat.shader = ResourceLoader.load(WATER_SHADER_PATH)
        mi.material_override = wmat
    else:
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.10, 0.28, 0.42, 0.78)
        mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        mat.roughness = 0.12
        mat.metallic = 0.25
        mi.material_override = mat
    parent.add_child(mi)


# ============================================================================
# Props
# ============================================================================

static func _scatter_props(parent: Node3D, map: MapData) -> int:
    if map.props.is_empty():
        return 0
    var root := Node3D.new()
    root.name = "Props"
    parent.add_child(root)

    # Bucket props by (type, variant path).
    var buckets: Dictionary = {}
    var missing_types: Dictionary = {}
    for i in map.props.size():
        var p: Dictionary = map.props[i]
        var type: StringName = p["type"]
        var candidates: Array = PROP_MESHES.get(type, [])
        var available: Array = []
        for c in candidates:
            if ResourceLoader.exists(c):
                available.append(c)
        if available.is_empty():
            missing_types[type] = true
            continue
        var variant: String = available[i % available.size()]
        if not buckets.has(variant):
            buckets[variant] = {"type": type, "props": []}
        buckets[variant]["props"].append(p)

    var placed: int = 0
    for variant in buckets.keys():
        var entry: Dictionary = buckets[variant]
        var type2: StringName = entry["type"]
        var plist: Array = entry["props"]
        var transforms: Array = []
        for p2 in plist:
            transforms.append(_prop_transform(map, p2))
        placed += transforms.size()

        var scene: PackedScene = ResourceLoader.load(variant)
        if scene == null:
            continue
        var mesh: Mesh = _extract_mesh(scene)
        var dark: bool = String(type2).begins_with("wreck") or String(type2).begins_with("debris")
        if mesh != null:
            var mm := MultiMesh.new()
            mm.transform_format = MultiMesh.TRANSFORM_3D
            mm.mesh = mesh
            mm.instance_count = transforms.size()
            for ti in transforms.size():
                mm.set_instance_transform(ti, transforms[ti])
            var mmi := MultiMeshInstance3D.new()
            mmi.multimesh = mm
            if dark:
                mmi.material_override = _charred_material()
            root.add_child(mmi)
        else:
            for t in transforms:
                var inst: Node3D = scene.instantiate()
                inst.transform = t
                root.add_child(inst)

    if not missing_types.is_empty():
        print("[map_view] No meshes found for prop types: %s" % str(missing_types.keys()))
    return placed


static func _prop_transform(map: MapData, p: Dictionary) -> Transform3D:
    var wx: float = float(int(p["cx_fx"])) / 65536.0
    var wz: float = float(int(p["cy_fx"])) / 65536.0
    var wy: float = height_at(map, wx, wz)
    var s: float = float(int(p["scale_fx"])) / 65536.0
    var rot: float = float(int(p["rot16"])) * TAU / 16.0
    var basis := Basis(Vector3.UP, rot).scaled(Vector3(s, s, s))
    return Transform3D(basis, Vector3(wx, wy, wz))


static func _extract_mesh(scene: PackedScene) -> Mesh:
    var inst: Node = scene.instantiate()
    var mesh: Mesh = null
    var stack: Array = [inst]
    while not stack.is_empty():
        var node: Node = stack.pop_back()
        if node is MeshInstance3D and mesh == null:
            mesh = (node as MeshInstance3D).mesh
        for child in node.get_children():
            stack.append(child)
    inst.free()
    return mesh


static func _charred_material() -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.16, 0.14, 0.13)
    mat.roughness = 0.95
    mat.metallic = 0.05
    return mat


# ============================================================================
# Minimap
# ============================================================================

static func _build_minimap(map: MapData) -> ImageTexture:
    var base: Color = MINIMAP_BASE.get(map.biome_id, Color(0.3, 0.45, 0.25))
    var rough_c: Color = MINIMAP_ROUGH.get(map.biome_id, Color(0.45, 0.42, 0.3))
    var max_level: int = 1
    for i in map.elevation.size():
        if map.elevation[i] > max_level:
            max_level = map.elevation[i]

    var img := Image.create(map.width, map.height, false, Image.FORMAT_RGBA8)
    for cy in map.height:
        for cx in map.width:
            var t: int = map.get_terrain(cx, cy)
            var c: Color
            match t:
                MapData.CELL_WATER:
                    c = Color(0.13, 0.30, 0.52)
                MapData.CELL_CLIFF:
                    c = Color(0.24, 0.21, 0.19)
                MapData.CELL_RAMP:
                    c = Color(0.46, 0.40, 0.30)
                MapData.CELL_ROUGH:
                    c = rough_c
                _:
                    var lv: float = float(map.get_elevation(cx, cy)) / float(max_level)
                    c = base.lerp(Color(0.95, 0.95, 0.9), lv * 0.38)
            img.set_pixel(cx, cy, c)

    for f in map.resource_fields:
        _stamp(img, int(f["cx"]), int(f["cy"]), 1, Color(0.25, 1.0, 0.6))
    for s in map.spawn_points:
        _stamp(img, int(s["cx"]), int(s["cy"]), 2, Color(1.0, 1.0, 1.0))

    return ImageTexture.create_from_image(img)


static func _stamp(img: Image, cx: int, cy: int, radius: int, color: Color) -> void:
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            var x: int = cx + dx
            var y: int = cy + dy
            if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
                img.set_pixel(x, y, color)