# ThreatMap — coarse influence map of mobile combat strength (Part 12 §2.1).
#
# The map is divided into SECTOR_CELLS x SECTOR_CELLS sectors; each rebuild
# sums the cost-weighted strength of armed MOBILE units per sector, split into
# enemy-of and friendly-to the owning AI player. Buildings and unarmed units
# are excluded (they are threats to attack, not threats in motion).
#
# Used by AIPlayer for the base-defense trigger and for scoring attack targets
# (prefer enemy structures sitting in weakly defended sectors).
#
# Determinism: integer sums over the entity list in spawn order.

class_name ThreatMap
extends RefCounted

const SECTOR_CELLS: int = 16

var sectors_w: int = 0
var sectors_h: int = 0
var enemy_strength: PackedInt32Array = PackedInt32Array()
var friendly_strength: PackedInt32Array = PackedInt32Array()


func rebuild(sim, for_player: int) -> void:
    var map_cells: int = 256
    if sim.map_data != null:
        map_cells = sim.map_data.width
    sectors_w = (map_cells + SECTOR_CELLS - 1) / SECTOR_CELLS
    if sectors_w < 1:
        sectors_w = 1
    sectors_h = sectors_w
    var total: int = sectors_w * sectors_h
    enemy_strength.resize(total)
    enemy_strength.fill(0)
    friendly_strength.resize(total)
    friendly_strength.fill(0)

    for e in sim.entities:
        if not e.active or e.template == null or e.owner_player <= 0:
            continue
        if String(e.template.id).begins_with("building_") or e.template.id == &"resource_field":
            continue
        if e.template.primary_weapon == null or e.template.primary_weapon.primary_damage <= 0:
            continue
        var strength: int = e.template.cost
        if strength <= 0:
            strength = 100
        var sx: int = clampi((e.pos_x >> 16) / SECTOR_CELLS, 0, sectors_w - 1)
        var sy: int = clampi((e.pos_y >> 16) / SECTOR_CELLS, 0, sectors_h - 1)
        var i: int = sy * sectors_w + sx
        if e.owner_player == for_player:
            friendly_strength[i] += strength
        else:
            enemy_strength[i] += strength


# Total enemy strength in all sectors overlapping a square of half-size
# `radius_cells` around the given cell.
func enemy_strength_near(cx: int, cy: int, radius_cells: int) -> int:
    if sectors_w <= 0:
        return 0
    var s_rad: int = (radius_cells + SECTOR_CELLS - 1) / SECTOR_CELLS
    var scx: int = clampi(cx / SECTOR_CELLS, 0, sectors_w - 1)
    var scy: int = clampi(cy / SECTOR_CELLS, 0, sectors_h - 1)
    var total: int = 0
    for sy in range(scy - s_rad, scy + s_rad + 1):
        if sy < 0 or sy >= sectors_h:
            continue
        for sx in range(scx - s_rad, scx + s_rad + 1):
            if sx < 0 or sx >= sectors_w:
                continue
            total += enemy_strength[sy * sectors_w + sx]
    return total