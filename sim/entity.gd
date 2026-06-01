# Entity — the simulation-side object. Deliberately NOT a Godot Node:
#   * Nodes are heavy (signals, tree membership, name lookup), and we want to
#     scale to thousands of units.
#   * The sim and the presentation layer must be cleanly separable for
#     determinism — Entity has no transform, no _process, no scene-tree state.
#
# Cached module interfaces (`body`, `ai`) mirror SAGE's `m_body`/`m_ai` pattern:
# heavily-queried subsystems get O(1) typed access without walking the module list.

class_name Entity
extends RefCounted

# ---- Identity & ownership ----
var id: int = 0
var owner_player: int = 0
var template: UnitTemplate = null

# ---- Spatial state (16.16 fixed-point) ----
var pos_x: int = 0
var pos_y: int = 0
var target_x: int = 0
var target_y: int = 0
var has_target: bool = false
var facing16: int = 0   # 16-direction integer facing

# ---- Order state — behavioural, not part of the CRC ----
const ORDER_NONE: int = 0
const ORDER_MOVE: int = 1
const ORDER_ATTACK_MOVE: int = 2
const ORDER_PATROL: int = 3
var order_type: int = ORDER_NONE
var order_x: int = 0
var order_y: int = 0

const STANCE_AGGRESSIVE: int = 0
const STANCE_HOLD_POSITION: int = 1
const STANCE_HOLD_FIRE: int = 2
var stance: int = STANCE_AGGRESSIVE

var patrol_return_x: int = 0
var patrol_return_y: int = 0

var anchor_x: int = 0
var anchor_y: int = 0
var has_anchor: bool = false

var order_queue: Array = []

# Paid repair in progress (buildings; toggled by CMD_REPAIR_BUILDING).
var repairing: bool = false

# Gate state (building_gate only): true while the gate stands open (footprint
# unstamped) because an owner/ally unit is nearby. Recomputed by the sim's
# deterministic gate pass.
var gate_open: bool = false

# ---- Veterancy ----
var experience: int = 0
var rank: int = 0

var shield_until_tick: int = 0

# ---- Health ----
var health: int = 100

# ---- Cached module interfaces (constructed by ModuleFactory) ----
var body                       # BodyModule or null
var ai                         # AIUpdate or null
var combat                     # CombatUpdate or null
var locomotor                  # LocomotorUpdate or null

# ---- Ordered module lists ----
var update_modules: Array = [] # subset that participates in per-tick update
var all_modules: Array = []    # full set for cross-cutting broadcasts

# ---- Lifecycle ----
var active: bool = true


func _init(id_in: int, template_in: UnitTemplate) -> void:
    id = id_in
    template = template_in
    if template != null:
        health = template.max_health