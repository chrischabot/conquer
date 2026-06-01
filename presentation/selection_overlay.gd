# SelectionOverlay — full-screen 2D Control that draws the RTS box-select
# rectangle during a mouse drag. Doesn't capture input (mouse_filter = IGNORE)
# so all clicks still flow into the 3D world's _unhandled_input.

class_name SelectionOverlay
extends Control

const FILL_COLOR: Color = Color(0.20, 1.00, 0.30, 0.18)
const BORDER_COLOR: Color = Color(0.20, 1.00, 0.30, 0.90)
const MIN_DRAG_SIZE: float = 5.0

var _rect: Rect2 = Rect2()
var _visible_rect: bool = false


func _init() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
    set_anchors_preset(Control.PRESET_FULL_RECT)


# Called by GameWorld while the user is dragging an LMB selection box.
func set_drag(start: Vector2, end: Vector2) -> void:
    var r := Rect2(start, end - start).abs()
    if r.size.length() < MIN_DRAG_SIZE:
        _visible_rect = false
    else:
        _rect = r
        _visible_rect = true
    queue_redraw()


# Called by GameWorld when the drag ends or is cancelled.
func clear() -> void:
    _visible_rect = false
    queue_redraw()


func _draw() -> void:
    if not _visible_rect:
        return
    draw_rect(_rect, FILL_COLOR)
    draw_rect(_rect, BORDER_COLOR, false, 1.5)