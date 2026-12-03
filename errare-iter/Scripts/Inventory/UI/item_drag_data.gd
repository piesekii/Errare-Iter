class_name ItemDragData
extends RefCounted
## O que está sendo arrastado na UI do inventário.

var item: InventoryItem
## Slot de origem (Equipment.SlotId) ou -1 quando vem do grid.
var from_slot: int = -1
## Rotação que o item vai ter ao soltar (R durante o arrasto troca).
var rotated: bool = false
## Prévia que segue o mouse (redesenhada ao girar).
var preview: ItemDragPreview


func _init(p_item: InventoryItem, p_from_slot: int, cell_px: float) -> void:
	item = p_item
	from_slot = p_from_slot
	rotated = p_item.rotated
	preview = ItemDragPreview.new(self, cell_px)


func toggle_rotation() -> void:
	if item.data.can_rotate and item.data.size.x != item.data.size.y:
		rotated = not rotated
		preview.queue_redraw()


func size() -> Vector2i:
	return item.size_for(rotated)
