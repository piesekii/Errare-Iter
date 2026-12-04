class_name PlayerInventory
extends Node
## Inventário do jogador: grid (tetris) + equipamento + cinto de atalho.
## É a ÚNICA porta de entrada para mexer em itens: a UI, portas, baús e efeitos chamam os
## métodos daqui, e daqui saem os sinais para a UI se atualizar.
##
## Como usar: filho do Player. Acha sozinho MeleeController, HealthComponent, StaminaComponent
## e StatsComponent irmãos (cria o StatsComponent se não existir).
## Fica acessível de qualquer lugar em `GlobalInventory.inventory`.

signal inventory_changed
signal equipment_changed(slot: int)
signal belt_changed
signal item_used(data: ItemData)
## Mensagem curta para o jogador ("Sem espaço", "A vida já está cheia"...).
signal message(text: String)

## Ações de input criadas se não existirem no Input Map (troque as teclas lá depois).
const DEFAULT_ACTIONS := {
	&"inventory_toggle": [KEY_TAB, KEY_I],
	&"inventory_rotate": [KEY_R],
	&"inventory_store": [KEY_E],
	&"belt_use": [KEY_Q],
	&"belt_next": [KEY_X],
}

@export_group("Grid")
## Tamanho inicial do grid (colunas x linhas). Aumente em jogo com expand_grid().
@export var grid_size: Vector2i = Vector2i(8, 6)
## Itens com que o jogador começa.
@export var starting_items: Array[ItemData] = []

@export_group("Equipamento")
@export_range(1, 8) var belt_size: int = 4
## Liga a mão esquerda (quando ela existir no jogo).
@export var left_hand_enabled: bool = false

@export_group("Comportamento")
## Pausa o jogo com o inventário aberto (lido pela InventoryUI).
@export var pause_when_open: bool = true
## De onde os itens largados saem. Vazio = mão do jogador (GlobalPlayerVariables.player_hand).
@export var drop_point: Node3D

@export_group("Referências (vazio = procura nos irmãos)")
@export var melee: MeleeController
@export var health: HealthComponent
@export var stamina: StaminaComponent
@export var stats: StatsComponent
## Mão esquerda (vazio = procura nos irmãos; sem ela o slot esquerdo só guarda o item).
@export var offhand: OffHandController

var grid: InventoryGrid
var equipment: Equipment
var belt: QuickBelt
var player: Player

var _unarmed: WeaponData           # arma da mão vazia (punhos): a do MeleeController no início
var _active: Dictionary = {}       # InventoryItem equipado -> true (bônus e efeitos ligados)


func _ready() -> void:
	player = get_parent() as Player
	_find_components()
	_ensure_input_actions()

	grid = InventoryGrid.new(grid_size.x, grid_size.y)
	equipment = Equipment.new()
	equipment.left_hand_enabled = left_hand_enabled
	belt = QuickBelt.new(belt_size)
	grid.changed.connect(inventory_changed.emit)
	equipment.changed.connect(func(slot: int) -> void: equipment_changed.emit(slot))
	belt.changed.connect(belt_changed.emit)

	if melee != null:
		_unarmed = melee.weapon
		melee.hit_landed.connect(_on_hit_landed)
	if offhand != null and offhand.melee != null:
		offhand.melee.hit_landed.connect(_on_hit_landed)   # roubo de vida etc. também na esquerda
	if health != null:
		health.damaged.connect(_on_damaged)
	_setup_stats()

	for data in starting_items:
		if data != null:
			add_item(data)
	GlobalInventory.inventory = self


func _process(delta: float) -> void:
	for item: InventoryItem in _active:
		for effect in _effects_of(item):
			effect.on_process(self, item, delta)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"belt_use"):
		use_belt()
	elif event.is_action_pressed(&"belt_next"):
		belt.cycle()
	elif event.is_action_pressed(&"inventory_store"):
		store_carried_item()
	elif event.is_action_pressed(&"weapon_holster"):
		toggle_holster()


# ================================================================ grid

## Guarda `amount` unidades. Retorna quantas NÃO couberam (0 = tudo guardado).
func add_item(data: ItemData, amount: int = 1) -> int:
	var left := grid.add(data, amount)
	if left > 0:
		notify("Sem espaço para %s." % data.display_name)
	return left


func count_item(data: ItemData) -> int:
	return grid.count_of(data)


func has_item(data: ItemData, amount: int = 1) -> bool:
	return data != null and grid.count_of(data) >= amount


## Tira `amount` unidades do grid. Só tira se tiver tudo.
func remove_item(data: ItemData, amount: int = 1) -> bool:
	if not has_item(data, amount):
		return false
	grid.take(data, amount)
	return true


## Aumenta a mochila (upgrade). Só cresce.
func expand_grid(new_size: Vector2i) -> bool:
	return grid.resize(maxi(new_size.x, grid.width), maxi(new_size.y, grid.height))


## Move um item para uma célula do grid. Vindo de um slot (from_slot >= 0) = desequipa ali.
## Soltar em cima de uma pilha igual junta as pilhas.
func move_to_grid(item: InventoryItem, from_slot: int, cell: Vector2i, is_rotated: bool) -> bool:
	var target := grid.get_item_at(cell)
	if from_slot < 0 and target != null and target != item \
			and target.data.is_same(item.data) and target.space_left() > 0:
		return grid.merge(item, target) > 0
	if from_slot >= 0:
		return unequip(from_slot, cell, is_rotated)
	return grid.place(item, cell, is_rotated)


## Gira o item no lugar (se couber girado).
func rotate_in_grid(item: InventoryItem) -> bool:
	if not item.data.can_rotate:
		return false
	if grid.place(item, item.cell, not item.rotated):
		return true
	notify("Sem espaço para girar.")
	return false


func split_stack(item: InventoryItem) -> bool:
	if item.count < 2:
		return false
	if grid.split(item, int(item.count / 2.0)) != null:
		return true
	notify("Sem espaço para dividir.")
	return false


# ================================================================ equipamento

func can_equip(item: InventoryItem, slot: int) -> bool:
	return equipment.accepts(slot, item.data) and not equipment.is_blocked(slot)


## Equipa (vindo do grid ou de outro slot). `slot` = -1 escolhe sozinho.
## O que estava no slot volta para o grid (ou troca de slot com o item, ex.: anel 1 <-> anel 2).
## Tudo ou nada: se faltar espaço no grid para o que sai, nada muda.
func equip(item: InventoryItem, slot: int = -1) -> bool:
	if slot < 0:
		slot = equipment.default_slot_for(item.data)
	if slot < 0 or not can_equip(item, slot):
		notify("Não dá para equipar isso aí.")
		return false
	var from_slot := equipment.slot_of(item)
	if from_slot == slot:
		return true

	var old := equipment.get_item(slot)
	var swap_old := old != null and from_slot >= 0 and equipment.accepts(from_slot, old.data)
	var displaced: Array[InventoryItem] = []
	if old != null and not swap_old:
		displaced.append(old)
	if slot == Equipment.SlotId.RIGHT_HAND and (item.data as EquipmentData).two_handed:
		var off := equipment.get_item(Equipment.SlotId.LEFT_HAND)
		if off != null and off != item:
			displaced.append(off)

	# Tira o item do grid antes: o espaço dele pode receber o que sai do slot.
	var in_grid := grid.items.has(item)
	var prev_cell := item.cell
	var prev_rotated := item.rotated
	if in_grid:
		grid.remove(item)
	var stored: Array[InventoryItem] = []
	for d in displaced:
		var spot := grid.find_free(d.data.size, d.data.can_rotate)
		if spot.is_empty():
			for s in stored:
				grid.remove(s)
			if in_grid:
				grid.place(item, prev_cell, prev_rotated)
			notify("Sem espaço no inventário para trocar.")
			return false
		grid.place(d, spot.cell, spot.rotated)
		stored.append(d)

	for d in displaced:
		_set_slot(equipment.slot_of(d), null)
	if from_slot >= 0:
		_set_slot(from_slot, old if swap_old else null)
	_set_slot(slot, item)
	return true


## Desequipa para o grid: na célula pedida, ou no primeiro lugar livre (cell = (-1, -1)).
func unequip(slot: int, cell: Vector2i = Vector2i(-1, -1), is_rotated: bool = false) -> bool:
	var item := equipment.get_item(slot)
	if item == null:
		return false
	if cell.x >= 0:
		if not grid.place(item, cell, is_rotated):
			return false
	else:
		var spot := grid.find_free(item.data.size, item.data.can_rotate)
		if spot.is_empty():
			notify("Sem espaço no inventário.")
			return false
		grid.place(item, spot.cell, spot.rotated)
	_set_slot(slot, null)
	return true


func is_equipped(item: InventoryItem) -> bool:
	return equipment.slot_of(item) >= 0


## Item equipado que seria trocado se `item` fosse equipado (para a comparação na UI).
func compare_target(item: InventoryItem) -> InventoryItem:
	if item == null or is_equipped(item) or not (item.data is EquipmentData):
		return null
	var slot := equipment.default_slot_for(item.data)
	return equipment.get_item(slot) if slot >= 0 else null


# ================================================================ uso, cinto, mundo

## Usa o item (efeitos de `use_effects`). Gasta 1 unidade se fez efeito.
func use_item(item: InventoryItem) -> bool:
	var data := item.data
	if not data.is_usable():
		return false
	var used := false
	for effect in data.use_effects:
		if effect != null and effect.on_use(self, item):
			used = true
	if not used:
		return false
	item_used.emit(data)
	if data.consume_on_use:
		item.count -= 1
		if item.count <= 0:
			grid.remove(item)
		else:
			grid.changed.emit()
	return true


## Coloca o tipo do item no cinto (no slot pedido, ou no primeiro vazio).
func assign_to_belt(data: ItemData, index: int = -1) -> void:
	if not data.is_usable():
		notify("Só itens usáveis vão no cinto.")
		return
	belt.set_slot(belt.free_slot() if index < 0 else index, data)


## Usa o item selecionado no cinto (gasta do grid).
func use_belt() -> void:
	var data := belt.get_selected()
	if data == null:
		return
	var item := grid.first_of(data)
	if item == null:
		notify("Acabou: %s." % data.display_name)
		return
	use_item(item)


## Larga o item no mundo (cria o objeto 3D na frente do jogador).
func drop_item(item: InventoryItem) -> bool:
	var scene: PackedScene = item.data.get_world_scene()
	if scene == null:
		notify("Este item não pode ser largado.")
		return false
	var slot := equipment.slot_of(item)
	if slot >= 0:
		_set_slot(slot, null)
	else:
		grid.remove(item)
	var origin := _drop_origin()
	var root := get_tree().current_scene
	for i in item.count:
		var node := scene.instantiate() as Node3D
		root.add_child(node)
		node.global_position = origin + Vector3(randf_range(-0.1, 0.1), 0.05 * i, randf_range(-0.1, 0.1))
	return true


## Guarda o objeto que o jogador está segurando (PickableBody com ItemData).
func store_carried_item() -> bool:
	var body := GlobalPlayerVariables.item_being_carried
	if body == null or not body.has_item_id or body.id_item == null:
		return false
	if add_item(body.id_item) > 0:
		return false
	body.drop()
	body.queue_free()
	notify("Guardado: %s." % body.id_item.display_name)
	return true


## Guarda / saca a arma da mão direita.
## 1º aperto guarda a direita; 2º (direita guardada) abaixa a esquerda; 3º saca as duas.
func toggle_holster() -> void:
	if melee == null:
		return
	var left_up := offhand != null and offhand.has_item() and not offhand.is_lowered()
	if not melee.is_holstered():
		melee.holster()
	elif left_up:
		offhand.lower()
	else:
		_sync_weapon()
		if offhand != null:
			offhand.raise_hand()


## Bônus temporário (poções). Some sozinho depois de `seconds` (o tempo pausa junto com o jogo).
func add_timed_modifiers(modifiers: Array, seconds: float) -> void:
	var token := RefCounted.new()
	stats.add_modifiers(token, modifiers)
	get_tree().create_timer(seconds, false).timeout.connect(func() -> void: stats.remove_modifiers(token))


func notify(text: String) -> void:
	message.emit(text)


# ================================================================ interno

## Única função que muda slots: liga/desliga bônus e efeitos e sincroniza a arma.
func _set_slot(slot: int, item: InventoryItem) -> void:
	if slot < 0:
		return
	var previous := equipment.get_item(slot)
	if previous == item:
		return
	equipment.set_item(slot, item)
	if previous != null and equipment.slot_of(previous) < 0:
		_deactivate(previous)
	if item != null:
		_activate(item)
	if slot == Equipment.SlotId.RIGHT_HAND:
		_sync_weapon()


func _activate(item: InventoryItem) -> void:
	if _active.has(item):
		return
	_active[item] = true
	var eq := item.data as EquipmentData
	if eq != null:
		stats.add_modifiers(item, eq.modifiers)
	for effect in _effects_of(item):
		effect.on_equip(self, item)


func _deactivate(item: InventoryItem) -> void:
	if not _active.erase(item):
		return
	stats.remove_modifiers(item)
	for effect in _effects_of(item):
		effect.on_unequip(self, item)


func _effects_of(item: InventoryItem) -> Array[ItemEffect]:
	var out: Array[ItemEffect] = []
	var eq := item.data as EquipmentData
	if eq != null:
		for effect in eq.effects:
			if effect != null:
				out.append(effect)
	return out


## A mão direita manda no MeleeController: arma equipada, ou punhos com a mão vazia.
func _sync_weapon() -> void:
	if melee == null:
		return
	var right := equipment.get_item(Equipment.SlotId.RIGHT_HAND)
	var weapon_data: WeaponData = _unarmed
	if right != null and right.data is WeaponItemData and (right.data as WeaponItemData).weapon != null:
		weapon_data = (right.data as WeaponItemData).weapon
	if weapon_data != null:
		melee.equip(weapon_data)
	else:
		melee.holster()


func _on_hit_landed(hit: HitData) -> void:
	for item: InventoryItem in _active:
		for effect in _effects_of(item):
			effect.on_hit_landed(self, item, hit)


func _on_damaged(amount: float, hit: HitData) -> void:
	for item: InventoryItem in _active:
		for effect in _effects_of(item):
			effect.on_damage_taken(self, item, amount, hit)


# ---------------------------------------------------------------- atributos

func _setup_stats() -> void:
	stats.set_base(Stat.MAX_HEALTH, health.max_health if health else 100.0)
	stats.set_base(Stat.DEFENSE, 0.0)
	stats.set_base(Stat.DAMAGE, 1.0)
	stats.set_base(Stat.MOVE_SPEED, 1.0)
	stats.set_base(Stat.STEALTH, player.stealth if player else 1.0)
	stats.set_base(Stat.STAMINA_PER_BAR, stamina.bar_size if stamina else 100.0)
	stats.set_base(Stat.STAMINA_REGEN, stamina.regen_per_second if stamina else 20.0)
	stats.changed.connect(_apply_stats)
	_apply_stats()


## Leva os valores finais dos atributos para o jogo. Atributo novo = uma linha aqui.
func _apply_stats() -> void:
	if health != null:
		var new_max := stats.get_value(Stat.MAX_HEALTH)
		if not is_equal_approx(health.max_health, new_max):
			health.max_health = new_max
			health.health = minf(health.health, new_max)
			health.health_changed.emit(health.health, health.max_health)
	if stamina != null:
		stamina.bar_size = stats.get_value(Stat.STAMINA_PER_BAR)
		stamina.regen_per_second = stats.get_value(Stat.STAMINA_REGEN)
		stamina.value = minf(stamina.value, stamina.max_value())
		stamina.changed.emit(stamina.value, stamina.max_value())
	if player != null:
		player.stealth = stats.get_value(Stat.STEALTH)
		player.speed_multiplier = stats.get_value(Stat.MOVE_SPEED)
	if melee != null:
		melee.outgoing_damage_multiplier = stats.get_value(Stat.DAMAGE)
	if offhand != null and offhand.melee != null:
		offhand.melee.outgoing_damage_multiplier = stats.get_value(Stat.DAMAGE)


# ---------------------------------------------------------------- preparo

func _find_components() -> void:
	var parent := get_parent()
	for c in parent.get_children():
		if melee == null and c is MeleeController:
			melee = c
		if offhand == null and c is OffHandController:
			offhand = c
		elif health == null and c is HealthComponent:
			health = c
		elif stamina == null and c is StaminaComponent:
			stamina = c
		elif stats == null and c is StatsComponent:
			stats = c
	if stats == null:
		stats = StatsComponent.new()
		stats.name = "StatsComponent"
		add_child(stats)


func _drop_origin() -> Vector3:
	if drop_point != null:
		return drop_point.global_position
	if GlobalPlayerVariables.player_hand != null:
		return GlobalPlayerVariables.player_hand.global_position
	return player.global_position + Vector3.UP if player else Vector3.ZERO


func _ensure_input_actions() -> void:
	for action: StringName in DEFAULT_ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key: Key in DEFAULT_ACTIONS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
