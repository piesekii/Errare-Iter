class_name ItemDragPreview
extends Control
## Item que segue o mouse durante o arrasto. O mouse fica no centro da PRIMEIRA célula do item
## (canto superior esquerdo), que é a célula usada como destino ao soltar.

var drag: ItemDragData
var cell_px: float


func _init(p_drag: ItemDragData, p_cell_px: float) -> void:
	drag = p_drag
	cell_px = p_cell_px
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate = Color(1, 1, 1, 0.85)


func _draw() -> void:
	var s := Vector2(drag.size()) * cell_px
	var rect := Rect2(Vector2(-cell_px, -cell_px) * 0.5, s)
	ItemIcon.draw_item(self, rect, drag.item.data, drag.item.count, drag.rotated, false, drag.item.charges)
