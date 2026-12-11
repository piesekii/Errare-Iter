class_name QuickBelt
extends RefCounted
## Cinto de atalho (estilo Dark Souls): guarda QUAIS itens usar, não os itens em si.
## Os itens continuam no grid; usar pelo cinto gasta a pilha que estiver no inventário.

signal changed

var slots: Array[ItemData] = []
var selected: int = 0


func _init(size: int = 4) -> void:
	slots.resize(size)


func size() -> int:
	return slots.size()


func get_selected() -> ItemData:
	return slots[selected] if selected < slots.size() else null


func set_slot(index: int, data: ItemData) -> void:
	if index < 0 or index >= slots.size():
		return
	# O mesmo item não fica em dois slots do cinto.
	for i in slots.size():
		if i != index and data != null and data.is_same(slots[i]):
			slots[i] = null
	slots[index] = data
	changed.emit()


## Primeiro slot vazio (ou o selecionado, se todos estiverem ocupados).
func free_slot() -> int:
	for i in slots.size():
		if slots[i] == null:
			return i
	return selected


## Passa para o próximo slot que tenha item (dá a volta).
func cycle(direction: int = 1) -> void:
	for step in range(1, slots.size() + 1):
		var i := posmod(selected + step * direction, slots.size())
		if slots[i] != null:
			selected = i
			changed.emit()
			return
