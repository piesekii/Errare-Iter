@tool
class_name EquipmentSlotView
extends Control
## Um slot de equipamento (cabeça, mão direita, anel 3...). Aceita itens arrastados que combinem.
## Escolha o slot no Inspector; o tamanho é o custom_minimum_size.

signal item_hovered(item: InventoryItem)
signal item_clicked(item: InventoryItem)
signal item_context(item: InventoryItem, screen_position: Vector2)

@export var slot: Equipment.SlotId = Equipment.SlotId.HEAD:
	set(value):
		slot = value
		tooltip_text = Equipment.SLOT_NAMES.get(slot, "")
		queue_redraw()

@export_group("Texturas")
## Moldura do slot. Vazio = desenha com as cores abaixo.
@export var slot_texture: Texture2D:
	set(value):
		slot_texture = value
		queue_redraw()
## Escurece a textura quando o slot está bloqueado.
@export var blocked_tint := Color(0, 0, 0, 0.65)
## Sombra atrás do slot (0,0 = sem sombra).
@export var shadow_offset := Vector2.ZERO:
	set(value):
		shadow_offset = value
		queue_redraw()
@export var shadow_color := Color(0, 0, 0, 0.55)

@export_group("Cores")
@export var bg_color := Color(0.11, 0.1, 0.09, 0.95)
@export var blocked_color := Color(0.05, 0.05, 0.05, 0.9)
@export var line_color := Color(0.45, 0.39, 0.28)
@export var label_color := Color(0.5, 0.46, 0.4)
@export var drop_ok_color := Color(0.3, 0.8, 0.35, 0.35)

var inventory: PlayerInventory
## Tamanho de célula usado na prévia ao arrastar daqui para o grid.
var drag_cell_size: float = 56.0
var _drop_highlight := false


func bind(p_inventory: PlayerInventory, p_drag_cell_size: float) -> void:
	inventory = p_inventory
	drag_cell_size = p_drag_cell_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	inventory.equipment_changed.connect(func(_s: int) -> void: queue_redraw())
	ItemIconRenderer.redraw_on_ready(self)
	queue_redraw()


func item() -> InventoryItem:
	return inventory.equipment.get_item(slot) if inventory != null else null


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var blocked := inventory != null and inventory.equipment.is_blocked(slot)
	if shadow_offset != Vector2.ZERO:
		draw_rect(Rect2(shadow_offset, size), shadow_color)
	if slot_texture != null:
		draw_texture_rect(slot_texture, r, false)
		if blocked:
			draw_rect(r, blocked_tint)
	else:
		draw_rect(r, blocked_color if blocked else bg_color)
		draw_rect(r, line_color, false, 1.0)
	var it := item()
	if it != null:
		ItemIcon.draw_item(self, r, it.data, it.count, false, true, it.charges)
	else:
		var label: String = Equipment.SLOT_NAMES.get(slot, "")
		if blocked:
			label += "\n(bloqueado)"
		draw_multiline_string(ThemeDB.fallback_font, Vector2(4, 14), label, HORIZONTAL_ALIGNMENT_CENTER,
				size.x - 8, 11, -1, label_color)
	if _drop_highlight:
		draw_rect(r, drop_ok_color)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or item() == null:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		item_context.emit(item(), mb.global_position)
	elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
		item_clicked.emit(item())   # soltou sem arrastar = clique


func _notification(what: int) -> void:
	if inventory == null:
		return
	match what:
		NOTIFICATION_MOUSE_ENTER:
			item_hovered.emit(item())
		NOTIFICATION_MOUSE_EXIT:
			item_hovered.emit(null)
			_set_highlight(false)
		NOTIFICATION_DRAG_END:
			_set_highlight(false)


func _get_drag_data(_at_position: Vector2) -> Variant:
	var it := item()
	if it == null:
		return null
	var drag := ItemDragData.new(it, slot, drag_cell_size)
	drag.rotated = false
	set_drag_preview(drag.preview)
	return drag


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	var drag := data as ItemDragData
	var ok := drag != null and inventory != null and inventory.can_equip(drag.item, slot)
	_set_highlight(ok)
	return ok


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	inventory.equip((data as ItemDragData).item, slot)
	_set_highlight(false)


func _set_highlight(value: bool) -> void:
	if _drop_highlight != value:
		_drop_highlight = value
		queue_redraw()
