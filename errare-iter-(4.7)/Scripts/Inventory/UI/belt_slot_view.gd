@tool
class_name BeltSlotView
extends Control
## Um slot do cinto de atalho. Arraste um item usável para cá; botão direito limpa.
## Mostra quantos desse item ainda há no inventário.

signal item_hovered(item: InventoryItem)

## Qual posição do cinto este slot mostra (0 = primeiro).
@export var index: int = 0:
	set(value):
		index = maxi(value, 0)
		queue_redraw()
## Ligado: só mostra (HUD do jogo), ignora o mouse.
@export var display_only := false

@export_group("Texturas")
## Moldura do slot. Vazio = desenha com as cores abaixo.
@export var slot_texture: Texture2D:
	set(value):
		slot_texture = value
		queue_redraw()
## Sombra atrás do slot (0,0 = sem sombra).
@export var shadow_offset := Vector2.ZERO:
	set(value):
		shadow_offset = value
		queue_redraw()
@export var shadow_color := Color(0, 0, 0, 0.55)

@export_group("Cores")
@export var bg_color := Color(0.11, 0.1, 0.09, 0.95)
@export var line_color := Color(0.45, 0.39, 0.28)
@export var selected_color := Color(0.95, 0.8, 0.4)
@export var number_color := Color(0.6, 0.55, 0.45)

var inventory: PlayerInventory


func bind(p_inventory: PlayerInventory) -> void:
	inventory = p_inventory
	mouse_filter = Control.MOUSE_FILTER_IGNORE if display_only else Control.MOUSE_FILTER_STOP
	inventory.belt_changed.connect(queue_redraw)
	inventory.inventory_changed.connect(queue_redraw)
	ItemIconRenderer.redraw_on_ready(self)
	queue_redraw()


func data() -> ItemData:
	if inventory == null or index >= inventory.belt.size():
		return null
	return inventory.belt.slots[index]


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if shadow_offset != Vector2.ZERO:
		draw_rect(Rect2(shadow_offset, size), shadow_color)
	var selected := inventory != null and inventory.belt.selected == index
	if slot_texture != null:
		draw_texture_rect(slot_texture, r, false)
		if selected:
			draw_rect(r, selected_color, false, 2.0)
	else:
		draw_rect(r, bg_color)
		draw_rect(r, selected_color if selected else line_color, false, 2.0 if selected else 1.0)
	var font := ThemeDB.fallback_font
	var d := data()
	if d != null:
		var count := inventory.count_item(d)
		ItemIcon.draw_item(self, r, d, 0, false, true)
		var t := str(count)
		if d.max_charges > 0:   # item com cargas (estus): mostra as cargas do primeiro no inventário
			var first := inventory.grid.first_of(d)
			count = first.charges if first else 0
			t = "%d/%d" % [count, d.max_charges]
		draw_string(font, r.end - Vector2(font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 4, 4),
				t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE if count > 0 else Color(0.8, 0.3, 0.3))
	draw_string(font, Vector2(4, 13), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, number_color)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if inventory != null and mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
		inventory.belt.set_slot(index, null)


func _notification(what: int) -> void:
	if display_only or inventory == null:
		return
	if what == NOTIFICATION_MOUSE_ENTER:
		var d := data()
		item_hovered.emit(inventory.grid.first_of(d) if d != null else null)
	elif what == NOTIFICATION_MOUSE_EXIT:
		item_hovered.emit(null)


func _can_drop_data(_at_position: Vector2, drop: Variant) -> bool:
	var drag := drop as ItemDragData
	return inventory != null and drag != null and drag.item.data.is_usable()


func _drop_data(_at_position: Vector2, drop: Variant) -> void:
	inventory.assign_to_belt((drop as ItemDragData).item.data, index)
