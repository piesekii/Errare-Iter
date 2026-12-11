class_name InventoryGrid
extends RefCounted
## O "tetris": um grid de células onde cada InventoryItem ocupa um retângulo.
## Só lógica (sem UI): dá para testar e reutilizar (baú, loja, mochila extra...).

signal changed

var width: int
var height: int
var items: Array[InventoryItem] = []


func _init(p_width: int = 8, p_height: int = 6) -> void:
	width = p_width
	height = p_height


# ---------------------------------------------------------------- consulta

func get_item_at(cell: Vector2i) -> InventoryItem:
	for item in items:
		if Rect2i(item.cell, item.size()).has_point(cell):
			return item
	return null


func is_inside(cell: Vector2i, item_size: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x + item_size.x <= width and cell.y + item_size.y <= height


## Cabe um retângulo `item_size` em `cell`? `ignore` = item que está sendo movido (não conta como obstáculo).
func can_place(item_size: Vector2i, cell: Vector2i, ignore: InventoryItem = null) -> bool:
	if not is_inside(cell, item_size):
		return false
	var rect := Rect2i(cell, item_size)
	for item in items:
		if item != ignore and rect.intersects(Rect2i(item.cell, item.size())):
			return false
	return true


## Primeiro lugar livre (de cima para baixo, da esquerda para a direita), tentando girar se puder.
## Retorna {cell, rotated} ou {} se não couber.
func find_free(item_size: Vector2i, allow_rotate: bool) -> Dictionary:
	var options: Array[bool] = [false]
	if allow_rotate and item_size.x != item_size.y:
		options.append(true)
	for rot in options:
		var s := Vector2i(item_size.y, item_size.x) if rot else item_size
		for y in range(height - s.y + 1):
			for x in range(width - s.x + 1):
				if can_place(s, Vector2i(x, y)):
					return {cell = Vector2i(x, y), rotated = rot}
	return {}


func count_of(data: ItemData) -> int:
	var total := 0
	for item in items:
		if item.data.is_same(data):
			total += item.count
	return total


func first_of(data: ItemData) -> InventoryItem:
	for item in items:
		if item.data.is_same(data):
			return item
	return null


# ---------------------------------------------------------------- mudança

## Coloca (ou move) um item. Falha sem mudar nada se não couber.
func place(item: InventoryItem, cell: Vector2i, is_rotated: bool) -> bool:
	if not can_place(item.size_for(is_rotated), cell, item):
		return false
	item.cell = cell
	item.rotated = is_rotated
	if not items.has(item):
		items.append(item)
	changed.emit()
	return true


func remove(item: InventoryItem) -> void:
	if items.has(item):
		items.erase(item)
		changed.emit()


## Adiciona `amount` unidades: completa pilhas existentes e depois cria novas onde couber.
## Retorna quantas NÃO couberam (0 = tudo guardado).
func add(data: ItemData, amount: int = 1) -> int:
	var left := amount
	for item in items:
		if left <= 0:
			break
		if item.data.is_same(data) and item.space_left() > 0:
			var n := mini(item.space_left(), left)
			item.count += n
			left -= n
	while left > 0:
		var spot := find_free(data.size, data.can_rotate)
		if spot.is_empty():
			break
		var item := InventoryItem.new(data, mini(left, data.max_stack))
		item.cell = spot.cell
		item.rotated = spot.rotated
		items.append(item)
		left -= item.count
	if left != amount:
		changed.emit()
	return left


## Tira até `amount` unidades (das pilhas, na ordem). Retorna quantas tirou.
func take(data: ItemData, amount: int = 1) -> int:
	var taken := 0
	for item in items.duplicate():
		if taken >= amount:
			break
		if not item.data.is_same(data):
			continue
		var n := mini(item.count, amount - taken)
		item.count -= n
		taken += n
		if item.count <= 0:
			items.erase(item)
	if taken > 0:
		changed.emit()
	return taken


## Junta `source` em `target` (mesmo tipo). Retorna quantas unidades passaram.
func merge(source: InventoryItem, target: InventoryItem) -> int:
	if source == target or not source.data.is_same(target.data):
		return 0
	var n := mini(target.space_left(), source.count)
	if n <= 0:
		return 0
	target.count += n
	source.count -= n
	if source.count <= 0:
		items.erase(source)
	changed.emit()
	return n


## Separa `amount` unidades de uma pilha num espaço livre. Retorna a pilha nova (ou null).
func split(item: InventoryItem, amount: int) -> InventoryItem:
	if amount <= 0 or amount >= item.count:
		return null
	var spot := find_free(item.data.size, item.data.can_rotate)
	if spot.is_empty():
		return null
	var part := InventoryItem.new(item.data, amount)
	part.cell = spot.cell
	part.rotated = spot.rotated
	item.count -= amount
	items.append(part)
	changed.emit()
	return part


## Muda o tamanho do grid (upgrade de mochila). Falha se algum item ficaria de fora.
func resize(new_width: int, new_height: int) -> bool:
	for item in items:
		if item.cell.x + item.size().x > new_width or item.cell.y + item.size().y > new_height:
			return false
	width = new_width
	height = new_height
	changed.emit()
	return true
