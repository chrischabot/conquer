# Biomes — registry of MapBiomeDef presets (plains / mountainous / swamp / desert).
#
# Same pattern as Templates / Upgrades: a static registry of programmatic
# Resources. Values follow CnC_Godot_Proposal/06_Map_Generation.md §6.3.

class_name Biomes
extends RefCounted

static var _registry: Dictionary = {}
static var _initialized: bool = false


static func get_biome(id: StringName) -> MapBiomeDef:
    _ensure_init()
    return _registry.get(id)


static func all_ids() -> Array:
    _ensure_init()
    var ids: Array = _registry.keys()
    ids.sort()
    return ids


static func _ensure_init() -> void:
    if _initialized:
        return

    # ---- Plains: gentle, green, a few lakes, clumped woods --------------------
    var plains := MapBiomeDef.new()
    plains.id = &"plains"
    plains.display_name = "Plains"
    plains.elevation_levels = 3
    plains.ridged_blend_fx = 6554          # 0.10
    plains.feature_size_cells = 44
    plains.warp_amp_cells = 6
    plains.water_cutoff_fx = 7864          # ~12% of the raw range -> 5-10% cells
    plains.rough_band_fx = 4587            # 0.07
    plains.marsh_rings_water = false
    plains.forest_clumps_per_10kcell = 12
    plains.forest_clump_radius = 5
    plains.scatter_per_10kcell = 110
    plains.wreck_sites_per_10kcell = 4
    plains.resource_richness_fx = 65536
    plains.tree_types = [&"tree_temperate"]
    plains.scatter_types = [&"bush", &"rock_small", &"grass_tuft"]
    plains.debris_types = [&"wreck_vehicle", &"debris_rubble"]
    _registry[plains.id] = plains

    # ---- Mountainous: plateaus, ridges, guarded ramps, conifer pockets --------
    var mountains := MapBiomeDef.new()
    mountains.id = &"mountainous"
    mountains.display_name = "Mountainous"
    mountains.elevation_levels = 5
    mountains.ridged_blend_fx = 39322      # 0.60
    mountains.feature_size_cells = 36
    mountains.warp_amp_cells = 8
    mountains.water_cutoff_fx = 3932       # rare tarns
    mountains.rough_band_fx = 6554         # scree patches
    mountains.marsh_rings_water = false
    mountains.forest_clumps_per_10kcell = 8
    mountains.forest_clump_radius = 4
    mountains.scatter_per_10kcell = 150
    mountains.wreck_sites_per_10kcell = 4
    mountains.resource_richness_fx = 58982 # -10%
    mountains.tree_types = [&"tree_pine"]
    mountains.scatter_types = [&"rock_large", &"rock_small", &"stump"]
    mountains.debris_types = [&"wreck_aircraft", &"debris_rubble"]
    _registry[mountains.id] = mountains

    # ---- Swamp: low, wet, dense vegetation, fords instead of cliffs ------------
    var swamp := MapBiomeDef.new()
    swamp.id = &"swamp"
    swamp.display_name = "Swamp"
    swamp.elevation_levels = 2
    swamp.ridged_blend_fx = 0
    swamp.feature_size_cells = 30
    swamp.warp_amp_cells = 10
    swamp.water_cutoff_fx = 19661          # ~30% of the raw range
    swamp.rough_band_fx = 13107            # broad marsh band
    swamp.marsh_rings_water = true
    swamp.forest_clumps_per_10kcell = 18
    swamp.forest_clump_radius = 6
    swamp.scatter_per_10kcell = 170
    swamp.wreck_sites_per_10kcell = 6
    swamp.resource_richness_fx = 72090     # +10%
    swamp.tree_types = [&"tree_swamp"]
    swamp.scatter_types = [&"bush", &"mushroom", &"grass_tuft"]
    swamp.debris_types = [&"wreck_vehicle", &"debris_rubble"]
    _registry[swamp.id] = swamp

    # ---- Desert: open, dry, mesas, derelict convoys, contested riches ----------
    var desert := MapBiomeDef.new()
    desert.id = &"desert"
    desert.display_name = "Desert"
    desert.elevation_levels = 4
    desert.ridged_blend_fx = 22938         # 0.35
    desert.feature_size_cells = 40
    desert.warp_amp_cells = 7
    desert.water_cutoff_fx = 0             # dry
    desert.rough_band_fx = 6554            # dune patches
    desert.marsh_rings_water = false
    desert.forest_clumps_per_10kcell = 2
    desert.forest_clump_radius = 4
    desert.scatter_per_10kcell = 70
    desert.wreck_sites_per_10kcell = 8
    desert.resource_richness_fx = 78643    # +20%
    desert.tree_types = [&"cactus"]
    desert.scatter_types = [&"rock_small", &"rock_large", &"dry_bush"]
    desert.debris_types = [&"wreck_vehicle", &"debris_rubble"]
    _registry[desert.id] = desert

    _initialized = true