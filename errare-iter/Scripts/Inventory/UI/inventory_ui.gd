@tool
class_name InventoryUI
extends CanvasLayer
## Tela do inventário (equipamento, grid, informações) + HUD do cinto.
##
## Duas formas de usar:
##  • Botão "Gerar nodes da UI" no Inspector: cria toda a árvore na cena para você editar
##    (posição, tamanho, tema, cores...). No jogo, a UI usa os nodes que encontrar.
##  • Sem gerar nada: a UI é montada por código ao iniciar o jogo (layout padrão).
##
## Como os nodes são achados (pode mover/renomear o resto à vontade):
##  • "Tela"          → Control raiz do inventário (mostra/esconde ao abrir).
##  • "CintoHUD"      → HUD do cinto visível durante o jogo (opcional).
##  • "Historico"     → ActionLog: histórico de ações no canto (pegou, largou, equipou, acertou...).
##  • "Mensagem"      → Label de avisos (opcional, em qualquer nível; só usado se não houver "Historico").
##                      Dentro de uma moldura (PanelContainer...), a moldura aparece/some junto.
##  • InventoryGridView, ItemInfoPanel, PopupMenu → o primeiro de cada tipo dentro de "Tela".
##  • EquipmentSlotView / BeltSlotView → todos, em qualquer lugar (o slot/índice vem do Inspector).
##
## Controles: Tab/I abre e fecha · Esc fecha · passar o mouse = informações e comparação ·
## clique = história · arrastar = mover/equipar · R arrastando = girar · botão direito = ações.

enum Action { USE, EQUIP, UNEQUIP, BELT, ROTATE, SPLIT, DROP }

const ROOT_NAME := "Tela"
const HUD_NAME := "CintoHUD"
const MESSAGE_NAME := "Mensagem"
const LOG_NAME := "Historico"

## Vazio = procura um PlayerInventory no Player (GlobalPlayerVariables) ou nos irmãos.
@export var inventory: PlayerInventory
## Tamanho de uma célula do grid, em pixels (usado ao gerar/montar o layout padrão).
@export var cell_size: float = 56.0
@export var open_action: StringName = &"inventory_toggle"
@export var rotate_action: StringName = &"inventory_rotate"
## Mostra o cinto no canto da tela durante o jogo.
@export var show_belt_hud: bool = true

@export_group("Editor")
## Cria a árvore de nodes da UI nesta cena. Não sobrescreve: se "Tela" já existir, só cria o que faltar
## (ex.: o "Historico").
@export_tool_button("Gerar nodes da UI", "Add") var _generate_button: Callable = _editor_generate

var is_open := false

var _root: Control
var _grid_view: InventoryGridView
var _info: ItemInfoPanel
var _menu: PopupMenu
var _log: ActionLog
var _message: Label
var _message_box: Control          # o que aparece/some: a moldura da mensagem (ou o próprio Label)
var _message_tween: Tween
var _hud: Control
var _hover_item: InventoryItem
var _lore_mode := false
var _menu_item: InventoryItem


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	if inventory == null:
		inventory = _find_inventory()
	if inventory == null:
		push_warning("InventoryUI: nenhum PlayerInventory encontrado.")
		return
	if not inventory.is_node_ready():
		await inventory.ready
	if get_node_or_null(ROOT_NAME) == null:
		_build()   # nada gerado no editor: monta o layout padrão
	if not _bind_nodes():
		return
	inventory.inventory_changed.connect(_refresh_info)
	inventory.equipment_changed.connect(func(_s: int) -> void: _refresh_info())
	inventory.message.connect(show_message)
	_set_open(false)


func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or _root == null or GlobalDialogue.is_in_dialogue:
		return   # sem inventário durante conversas
	if event.is_action_pressed(open_action):
		_set_open(not is_open)
		get_viewport().set_input_as_handled()
	elif is_open and event.is_action_pressed(&"ui_cancel"):
		_set_open(false)
		get_viewport().set_input_as_handled()
	elif is_open and event.is_action_pressed(rotate_action):
		var drag := get_viewport().gui_get_drag_data() as ItemDragData
		if drag != null:
			drag.toggle_rotation()
			_grid_view.refresh_drop_preview(drag)
			get_viewport().set_input_as_handled()


func toggle() -> void:
	_set_open(not is_open)


func _set_open(value: bool) -> void:
	is_open = value
	_root.visible = value
	if _hud != null:
		_hud.visible = show_belt_hud and not value
	if inventory.pause_when_open:
		get_tree().paused = value
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	_menu.hide()
	_hover_item = null
	_lore_mode = false
	_info.show_item(null, false)


# ================================================================ ligar os nodes

## Acha os nodes (gerados no editor ou por código) e conecta tudo ao inventário.
func _bind_nodes() -> bool:
	_root = get_node_or_null(ROOT_NAME) as Control
	_hud = get_node_or_null(HUD_NAME) as Control
	_log = find_child(LOG_NAME, true, false) as ActionLog
	_message = find_child(MESSAGE_NAME, true, false) as Label
	_message_box = _top_control_of(_message)
	if _log == null and _message == null:
		_log = ActionLog.create_default()   # cena sem nenhum dos dois: histórico padrão
		add_child(_log)
	if _root == null:
		push_error("InventoryUI: falta o Control \"%s\"." % ROOT_NAME)
		return false
	_grid_view = _first_of(_root, func(n: Node) -> bool: return n is InventoryGridView)
	_info = _first_of(_root, func(n: Node) -> bool: return n is ItemInfoPanel)
	_menu = _first_of(_root, func(n: Node) -> bool: return n is PopupMenu)
	if _grid_view == null or _info == null:
		push_error("InventoryUI: \"%s\" precisa de um InventoryGridView e um ItemInfoPanel." % ROOT_NAME)
		return false
	if _menu == null:
		_menu = PopupMenu.new()
		_root.add_child(_menu)
	if _message_box != null:
		_message_box.modulate.a = 0.0

	_grid_view.bind(inventory)
	_connect_item_signals(_grid_view)
	_info.bind(inventory)
	_menu.id_pressed.connect(_on_menu_action)

	for view in _all_of(self, func(n: Node) -> bool: return n is EquipmentSlotView):
		view.bind(inventory, _grid_view.cell_size)
		_grid_view.cell_size_changed.connect(func(px: float) -> void: view.drag_cell_size = px)
		_connect_item_signals(view)
	for view in _all_of(self, func(n: Node) -> bool: return n is BeltSlotView):
		view.bind(inventory)
		if not view.display_only:
			view.item_hovered.connect(_on_item_hovered)
	return true


func _first_of(from: Node, test: Callable) -> Node:
	for c in from.get_children():
		if test.call(c):
			return c
		var found := _first_of(c, test)
		if found != null:
			return found
	return null


func _all_of(from: Node, test: Callable, out: Array[Node] = []) -> Array[Node]:
	for c in from.get_children():
		if test.call(c):
			out.append(c)
		_all_of(c, test, out)
	return out


## `source`: grid ou slot (ambos têm item_hovered / item_clicked / item_context).
func _connect_item_signals(source: Object) -> void:
	source.connect(&"item_hovered", _on_item_hovered)
	source.connect(&"item_clicked", _on_item_clicked)
	source.connect(&"item_context", _on_item_context)


# ================================================================ eventos dos itens

func _on_item_hovered(item: InventoryItem) -> void:
	if item == _hover_item:
		return
	_hover_item = item
	_lore_mode = false
	_info.show_item(item, false)


func _on_item_clicked(item: InventoryItem) -> void:
	if item != _hover_item:
		_hover_item = item
		_lore_mode = false
	_lore_mode = not _lore_mode
	_info.show_item(item, _lore_mode)


func _refresh_info() -> void:
	if _hover_item != null and not inventory.grid.items.has(_hover_item) and not inventory.is_equipped(_hover_item):
		_hover_item = null
	_info.show_item(_hover_item, _lore_mode)


func _on_item_context(item: InventoryItem, screen_position: Vector2) -> void:
	_menu_item = item
	_menu.clear()
	var d := item.data
	var in_grid := inventory.grid.items.has(item)
	if d.is_usable() and in_grid:
		_menu.add_item("Usar", Action.USE)
		_menu.add_item("Colocar no cinto", Action.BELT)
	if d is EquipmentData:
		if inventory.is_equipped(item):
			_menu.add_item("Desequipar", Action.UNEQUIP)
		else:
			_menu.add_item("Equipar", Action.EQUIP)
	if in_grid and d.can_rotate and d.size.x != d.size.y:
		_menu.add_item("Girar", Action.ROTATE)
	if in_grid and item.count > 1:
		_menu.add_item("Dividir pilha", Action.SPLIT)
	if d.get_world_scene() != null:
		_menu.add_item("Largar", Action.DROP)
	if _menu.item_count == 0:
		return
	_menu.position = Vector2i(screen_position)
	_menu.reset_size()
	_menu.popup()


func _on_menu_action(id: int) -> void:
	var item := _menu_item
	if item == null:
		return
	match id:
		Action.USE:
			inventory.use_item(item)
		Action.EQUIP:
			inventory.equip(item)
		Action.UNEQUIP:
			inventory.unequip(inventory.equipment.slot_of(item))
		Action.BELT:
			inventory.assign_to_belt(item.data)
		Action.ROTATE:
			inventory.rotate_in_grid(item)
		Action.SPLIT:
			inventory.split_stack(item)
		Action.DROP:
			inventory.drop_item(item)
	_menu_item = null


## Mensagens do inventário vão para o histórico (ou, sem ele, para o Label "Mensagem").
func show_message(text: String, key: String = "", amount: float = 0.0, category: StringName = &"") -> void:
	if _log != null:
		_log.add_entry(text, key, amount, category)
		return
	if _message == null:
		return
	_message.text = text.replace("{amount}", str(roundi(amount))).replace("{count}", "")
	_message_box.modulate.a = 1.0
	if _message_tween != null and _message_tween.is_valid():
		_message_tween.kill()
	_message_tween = create_tween()
	_message_tween.tween_interval(2.0)
	_message_tween.tween_property(_message_box, "modulate:a", 0.0, 0.6)


## Ancestral de `node` que é filho direto desta UI (a moldura inteira), ou o próprio node.
func _top_control_of(node: Control) -> Control:
	if node == null:
		return null
	var n: Node = node
	while n.get_parent() != null and n.get_parent() != self:
		n = n.get_parent()
	return n as Control if n is Control and n.get_parent() == self else node


# ================================================================ gerar no editor

func _editor_generate() -> void:
	var scene_root := get_tree().edited_scene_root if is_inside_tree() else null
	if scene_root == null:
		push_warning("InventoryUI: abra a cena no editor para gerar os nodes.")
		return
	var before := get_children()
	if get_node_or_null(ROOT_NAME) != null:
		if find_child(LOG_NAME, true, false) != null:
			push_warning("InventoryUI: \"%s\" já existe. Apague-o (e CintoHUD/Historico) para gerar de novo." % ROOT_NAME)
			return
		add_child(ActionLog.create_default())   # cena antiga: só falta o histórico
	else:
		_build()
	for c in get_children():
		if not before.has(c):
			_set_owner_recursive(c, scene_root)
	notify_property_list_changed()
	print("InventoryUI: nodes gerados. Salve a cena (Ctrl+S).")


func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	node.owner = new_owner
	for c in node.get_children():
		_set_owner_recursive(c, new_owner)


# ================================================================ layout padrão

## Cria a árvore de nodes. Só monta (não conecta nada) — serve para o editor e para o jogo.
func _build() -> void:
	var root := Control.new()
	root.name = ROOT_NAME
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP   # cliques não vazam para o jogo (ataque)
	add_child(root)

	var dim := ColorRect.new()
	dim.name = "Escurecer"
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	var center := CenterContainer.new()
	center.name = "Centro"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "Painel"
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.name = "Margem"
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var columns := HBoxContainer.new()
	columns.name = "Colunas"
	columns.add_theme_constant_override("separation", 20)
	margin.add_child(columns)

	columns.add_child(_build_equipment_column())

	var middle := VBoxContainer.new()
	middle.name = "ColunaGrid"
	middle.add_child(_title("Inventário"))
	var grid := InventoryGridView.new()
	grid.name = "Grid"
	grid.cell_size = cell_size
	grid.editor_preview_cells = _grid_cells()
	middle.add_child(grid)
	columns.add_child(middle)

	var info := ItemInfoPanel.new()
	info.name = "Informacoes"
	info.custom_minimum_size = Vector2(340, 0)
	var info_box := VBoxContainer.new()
	info_box.name = "Conteudo"
	info_box.add_child(ItemInfoPanel.create_model_preview())   # modelo girando (lore)
	info_box.add_child(ItemInfoPanel.create_text_label())
	info.add_child(info_box)
	columns.add_child(info)

	var menu := PopupMenu.new()
	menu.name = "MenuAcoes"
	root.add_child(menu)

	add_child(ActionLog.create_default())   # fora da "Tela": aparece também com o inventário fechado

	var hud := HBoxContainer.new()
	hud.name = HUD_NAME
	hud.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hud.offset_left = 20
	hud.offset_top = -64
	hud.offset_bottom = -20
	hud.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in _belt_count():
		hud.add_child(_belt_view(i, Vector2.ONE * 44.0, true))
	add_child(hud)


func _build_equipment_column() -> Control:
	var col := VBoxContainer.new()
	col.name = "ColunaEquipamento"
	col.add_theme_constant_override("separation", 8)
	col.add_child(_title("Equipamento"))

	var big := Vector2(1.6, 1.6) * cell_size
	var armor := GridContainer.new()
	armor.name = "Armadura"
	armor.columns = 2
	for slot in [Equipment.SlotId.HEAD, Equipment.SlotId.CHEST, Equipment.SlotId.LEGS, Equipment.SlotId.FEET]:
		armor.add_child(_slot_view(slot, big))
	col.add_child(armor)

	col.add_child(_title("Mãos"))
	var hands := HBoxContainer.new()
	hands.name = "Maos"
	var hand_size := Vector2(1.6, 2.4) * cell_size
	hands.add_child(_slot_view(Equipment.SlotId.RIGHT_HAND, hand_size))
	hands.add_child(_slot_view(Equipment.SlotId.LEFT_HAND, hand_size))
	col.add_child(hands)

	col.add_child(_title("Anéis"))
	var rings := HBoxContainer.new()
	rings.name = "Aneis"
	for slot in Equipment.RING_SLOTS:
		rings.add_child(_slot_view(slot, Vector2.ONE * cell_size * 0.9))
	col.add_child(rings)

	col.add_child(_title("Cinto"))
	var belt := HBoxContainer.new()
	belt.name = "Cinto"
	for i in _belt_count():
		belt.add_child(_belt_view(i, Vector2.ONE * cell_size * 0.9, false))
	col.add_child(belt)
	return col


func _slot_view(slot: int, view_size: Vector2) -> EquipmentSlotView:
	var view := EquipmentSlotView.new()
	view.slot = slot as Equipment.SlotId
	view.name = String(Equipment.SLOT_NAMES.get(slot, "Slot")).validate_node_name().replace(" ", "")
	view.custom_minimum_size = view_size
	return view


func _belt_view(i: int, view_size: Vector2, display_only: bool) -> BeltSlotView:
	var view := BeltSlotView.new()
	view.name = "Cinto%d" % (i + 1)
	view.index = i
	view.display_only = display_only
	view.custom_minimum_size = view_size
	return view


func _title(text: String) -> Label:
	var l := Label.new()
	l.name = "Titulo" + text.validate_node_name().replace(" ", "")
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(0.91, 0.78, 0.48))
	return l


## No jogo vem do inventário; no editor lê os exports do PlayerInventory ligado (ou usa o padrão).
## (No editor o PlayerInventory não roda, então só os exports existem: por isso o get().)
func _belt_count() -> int:
	if not Engine.is_editor_hint() and inventory != null:
		return inventory.belt.size()
	var v: Variant = inventory.get(&"belt_size") if inventory != null else null
	return v if v is int else 4


func _grid_cells() -> Vector2i:
	if not Engine.is_editor_hint() and inventory != null:
		return Vector2i(inventory.grid.width, inventory.grid.height)
	var v: Variant = inventory.get(&"grid_size") if inventory != null else null
	return v if v is Vector2i else Vector2i(8, 6)


func _find_inventory() -> PlayerInventory:
	var places: Array[Node] = [get_parent()]
	if GlobalPlayerVariables.player != null:
		places.push_front(GlobalPlayerVariables.player)
	for place in places:
		if place == null:
			continue
		for c in place.get_children():
			if c is PlayerInventory:
				return c
	return null
