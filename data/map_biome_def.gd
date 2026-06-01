# MapBiomeDef — one terrain type ("biome") as data.
#
# The generator consumes only these knobs; adding a new terrain type is a new
# instance in sim/mapgen/biomes.gd (or a .tres), no generator changes.
# Values follow the preset table in CnC_Godot_Proposal/06_Map_Generation.md §6.3.
#
# Fixed-point fields use 16.16 (65536 = 1.0).

class_name MapBiomeDef
extends Resource

@export var id: StringName
@export var display_name: String = ""

# ---- Elevation character ----
@export var elevation_levels: int = 3          # number of terraced height levels
@export var ridged_blend_fx: int = 6554        # 0..ONE blend of ridged noise into fBm
@export var feature_size_cells: int = 40       # base noise feature size (octave 0 spacing)
@export var warp_amp_cells: int = 6            # domain-warp amplitude

# ---- Water & rough ground ----
@export var water_cutoff_fx: int = 5243        # raw elevation below this floods (0 = no water)
@export var rough_band_fx: int = 6554          # width of the moisture band converted to ROUGH
@export var marsh_rings_water: bool = false    # swamp: ring water with ROUGH marsh

# ---- Decoration densities (per 10,000 land cells) ----
@export var forest_clumps_per_10kcell: int = 12
@export var forest_clump_radius: int = 5
@export var scatter_per_10kcell: int = 120     # lone trees / rocks / bushes
@export var wreck_sites_per_10kcell: int = 4   # battle-site / debris clusters

# ---- Resources ----
@export var resource_richness_fx: int = 65536  # multiplier on field credits

# ---- Abstract prop palettes (presentation maps these to meshes) ----
@export var tree_types: Array[StringName] = []
@export var scatter_types: Array[StringName] = []
@export var debris_types: Array[StringName] = []