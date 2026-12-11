@tool
class_name InventoryGridView
extends Control
## Desenha o grid (tetris) e cuida do mouse: passar por cima, clicar, menu e arrastar/soltar.
## Não decide regras: pede tudo ao PlayerInventory. No editor mostra só as células vazias.

signal item_hovered(item: InventoryItem)
signal item_clicked(item: InventoryItem)
signal item_context(item: InventoryItem, screen_position: Vector2)
## Emitido quando o tamanho da célula muda (modo "Ajustar ao tamanho").
signal cell_size_changed(px: float)

## Tamanho de uma célula, em pixels.
@export var cell_size: float = 56.0:
	set(value):
		cell_size = maxf(value, 8.0)
		_update_min_size()
## Só para visualizar no editor; no jogo o tamanho vem do PlayerInventory.
@export var editor_preview_cells := Vector2i(8, 6):
	set(value):
		editor_preview_cells = value
		_update_min_size()

## Ligado: calcula cell_size para o grid caber no tamanho deste node (centralizado na horizontal,
## alinhado em cima). Use com o node ancorado na área do grid.
@export var fit_to_size := false:
	set(value):
		fit_to_size = value
		_update_min_size()

@export_group("Texturas")
## Texturas das células. Com mais de uma, cada célula sorteia uma (sempre a mesma por posição).
## Vazio = desenha com as cores abaixo.
@export var cell_textures: Array[Texture2D] = []:
	set(value):
		cell_textures = value
		queue_redraw()
## Muda o sorteio das variações.
@export var cell_texture_seed: int = 0:
	set(value):
		cell_texture_seed = value
		queue_redraw()
## Sombra atrás do grid inteiro (0,0 = sem sombra).
@export var shadow_offset := Vector2.ZERO:
	set(value):
		shadow_offset = value
		queue_redraw()
@export var shadow_color := Color(0, 0, 0, 0.55)

@export_group("Cores")
@export var cell_color := Color(0.09, 0.085, 0.08, 0.9)
@export var line_color := Color(0.3, 0.27, 0.22, 0.8)
@export var hover_color := Color(1.0, 0.9, 0.6, 0.12)
@export var drop_ok_color := Color(0.3, 0.8, 0.35, 0.35)
@export var drop_bad_color := Color(0.85, 0.25, 0.2, 0.35)

var inventory: PlayerInventory

var _hover_item: InventoryItem
var _drop_cell := Vector2i(-1, -1)
var _drop_size := Vector2i.ZERO
var _drop_ok := false
var _pressed_item: InventoryItem
var _origin := Vector2.ZERO   # canto do grid dentro do node (modo ajustar)


func bind(p_inventory: PlayerInventory) -> void:
	inventory = p_inventory
	mouse_filter = Control.MOUSE_FILTER_STOP
	inventory.inventory_changed.connect(_refresh)
	ItemIconRenderer.redraw_on_ready(self)
	_refresh()


func _refresh() -> void:
	_update_min_size()
	if _hover_item != null and not inventory.grid.items.has(_hover_item):
		_set_hover(null)


func _cells() -> Vector2i:
	return editor_preview_cells if inventory == null else Vector2i(inventory.grid.width, inventory.grid.height)


func _update_min_size() -> void:
	if fit_to_size:
		custom_minimum_size = Vector2.ZERO
		_fit()
	else:
		_origin = Vector2.ZERO
		custom_minimum_size = Vector2(_cells()) * cell_size
	queue_redraw()


func _fit() -> void:
	var cells := _cells()
	if cells.x <= 0 or cells.y <= 0 or size.x <= 0.0 or size.y <= 0.0:
		return
	var px := maxf(floorf(minf(size.x / cells.x, size.y / cells.y)), 8.0)
	if not is_equal_approx(px, cell_size):
		cell_size = px   # o setter chama _update_min_size de novo, já com o valor certo
		cell_size_changed.emit(cell_size)
	_origin = Vector2(floorf((size.x - cells.x * cell_size) * 0.5), 0.0)


func cell_at(local_pos: Vector2) -> Vector2i:
	var p := local_pos - _origin
	return Vector2i(floori(p.x / cell_size), floori(p.y / cell_size))


func _cell_rect(cell: Vector2i, cells: Vector2i = Vector2i.ONE) -> Rect2:
	return Rect2(_origin + Vector2(cell) * cell_size, Vector2(cells) * cell_size)


func _cell_texture(x: int, y: int) -> Texture2D:
	if cell_textures.is_empty():
		return null
	return cell_textures[absi(hash(Vector3i(x, y, cell_texture_seed))) % cell_textures.size()]


# ---------------------------------------------------------------- desenho

func _draw() -> void:
	var cells := _cells()
	if shadow_offset != Vector2.ZERO:
		var full := _cell_rect(Vector2i.ZERO, cells)
		draw_rect(Rect2(full.position + shadow_offset, full.size), shadow_color)
	for y in cells.y:
		for x in cells.x:
			var r := _cell_rect(Vector2i(x, y))
			var tex := _cell_texture(x, y)
			if tex != null:
				draw_texture_rect(tex, r, false)
			else:
				draw_rect(r, cell_color)
				draw_rect(r, line_color, false, 1.0)
	if inventory == null:
		return
	for item in inventory.grid.items:
		var r := _cell_rect(item.cell, item.size())
		ItemIcon.draw_item(self, r, item.data, item.count, item.rotated, false, item.charges)
		if item == _hover_item:
			draw_rect(r, hover_color)
	if _drop_cell.x >= 0:
		draw_rect(_cell_rect(_drop_cell, _drop_size),
				drop_ok_color if _drop_ok else drop_bad_color)


# ---------------------------------------------------------------- mouse

func _gui_input(event: InputEvent) -> void:
	if inventory == null:
		return
	if event is InputEventMouseMotion:
		_set_hover(inventory.grid.get_item_at(cell_at(event.position)))
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	var item := inventory.grid.get_item_at(cell_at(mb.position))
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_pressed_item = item
		elif item != null and item == _pressed_item:
			item_clicked.emit(item)   # soltou sem arrastar = clique
	elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and item != null:
		item_context.emit(item, mb.global_position)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and fit_to_size:
		_update_min_size()
	if inventory == null:
		return
	if what == NOTIFICATION_MOUSE_EXIT:
		_set_hover(null)
	elif what == NOTIFICATION_DRAG_END:
		_drop_cell = Vector2i(-1, -1)
		_pressed_item = null
		queue_redraw()


func _set_hover(item: InventoryItem) -> void:
	if item == _hover_item:
		return
	_hover_item = item
	item_hovered.emit(item)
	queue_redraw()


# ---------------------------------------------------------------- arrastar e soltar

func _get_drag_data(at_position: Vector2) -> Variant:
	if inventory == null:
		return null
	var item := inventory.grid.get_item_at(cell_at(at_position))
	if item == null:
		return null
	var drag := ItemDragData.new(item, -1, cell_size)
	set_drag_preview(drag.preview)
	return drag


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	var drag := data as ItemDragData
	if drag == null or inventory == null:
		return false
	_drop_cell = cell_at(at_position)
	_drop_size = drag.size()
	_drop_ok = _can_drop(drag, _drop_cell)
	queue_redraw()
	return _drop_ok


func _drop_data(at_position: Vector2, data: Variant) -> void:
	var drag := data as ItemDragData
	inventory.move_to_grid(drag.item, drag.from_slot, cell_at(at_position), drag.rotated)
	_drop_cell = Vector2i(-1, -1)
	queue_redraw()


func _can_drop(drag: ItemDragData, cell: Vector2i) -> bool:
	var grid := inventory.grid
	var target := grid.get_item_at(cell)
	if drag.from_slot < 0 and target != null and target != drag.item \
			and target.data.is_same(drag.item.data) and target.space_left() > 0:
		return true   # junta pilhas
	var ignore: InventoryItem = drag.item if drag.from_slot < 0 else null
	return grid.can_place(drag.size(), cell, ignore)


## Chamado pela UI quando o item é girado durante o arrasto: atualiza o destaque sem mexer o mouse.
func refresh_drop_preview(drag: ItemDragData) -> void:
	if _drop_cell.x < 0:
		return
	_drop_size = drag.size()
	_drop_ok = _can_drop(drag, _drop_cell)
	queue_redraw()
