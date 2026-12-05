class_name Equipment
extends RefCounted
## Slots de equipamento: mãos, armadura e 5 anéis. Só guarda QUEM está em cada slot e as regras
## de "o que entra onde". Aplicar bônus/efeitos e trocar com o grid é trabalho do PlayerInventory.

signal changed(slot: int)

enum SlotId {
	RIGHT_HAND,
	LEFT_HAND,
	HEAD,
	CHEST,
	LEGS,
	FEET,
	RING_1,
	RING_2,
	RING_3,
	RING_4,
	RING_5,
}

const RING_SLOTS: Array[SlotId] = [SlotId.RING_1, SlotId.RING_2, SlotId.RING_3, SlotId.RING_4, SlotId.RING_5]
const ARMOR_SLOTS := {
	SlotId.HEAD: EquipmentData.Slot.HEAD,
	SlotId.CHEST: EquipmentData.Slot.CHEST,
	SlotId.LEGS: EquipmentData.Slot.LEGS,
	SlotId.FEET: EquipmentData.Slot.FEET,
}
const SLOT_NAMES := {
	SlotId.RIGHT_HAND: "Mão direita",
	SlotId.LEFT_HAND: "Mão esquerda",
	SlotId.HEAD: "Cabeça",
	SlotId.CHEST: "Peitoral",
	SlotId.LEGS: "Pernas",
	SlotId.FEET: "Botas",
	SlotId.RING_1: "Anel 1",
	SlotId.RING_2: "Anel 2",
	SlotId.RING_3: "Anel 3",
	SlotId.RING_4: "Anel 4",
	SlotId.RING_5: "Anel 5",
}

## A mão esquerda ainda não existe no jogo: enquanto false, o slot aparece bloqueado.
var left_hand_enabled: bool = false
var _items: Dictionary = {}   # SlotId (int) -> InventoryItem


func get_item(slot: int) -> InventoryItem:
	return _items.get(slot)


func set_item(slot: int, item: InventoryItem) -> void:
	if item == null:
		_items.erase(slot)
	else:
		_items[slot] = item
	changed.emit(slot)


## Slot em que o item está (-1 = não está equipado).
func slot_of(item: InventoryItem) -> int:
	for slot in _items:
		if _items[slot] == item:
			return slot
	return -1


func equipped_items() -> Array[InventoryItem]:
	var out: Array[InventoryItem] = []
	for slot in _items:
		var item: InventoryItem = _items[slot]
		if not out.has(item):
			out.append(item)
	return out


## O tipo de item combina com o slot? (não olha se o slot está bloqueado)
func accepts(slot: int, data: ItemData) -> bool:
	var eq := data as EquipmentData
	if eq == null:
		return false
	if slot == SlotId.RIGHT_HAND:
		return eq.fits_main_hand()
	if slot == SlotId.LEFT_HAND:
		return eq.fits_off_hand()
	if ARMOR_SLOTS.has(slot):
		return eq.slot == ARMOR_SLOTS[slot]
	return eq.slot == EquipmentData.Slot.RING and RING_SLOTS.has(slot)


## Slot indisponível agora (mão esquerda ainda não feita, ou arma de duas mãos na direita).
func is_blocked(slot: int) -> bool:
	if slot != SlotId.LEFT_HAND:
		return false
	return not left_hand_enabled or right_hand_is_two_handed()


func right_hand_is_two_handed() -> bool:
	var right := get_item(SlotId.RIGHT_HAND)
	return right != null and right.data is EquipmentData and (right.data as EquipmentData).is_two_handed()


## Melhor slot para equipar `data`: o primeiro compatível e vazio; senão o primeiro compatível.
## -1 = nenhum.
func default_slot_for(data: ItemData) -> int:
	var fallback := -1
	for slot: int in SlotId.values():
		if not accepts(slot, data) or is_blocked(slot):
			continue
		if get_item(slot) == null:
			return slot
		if fallback < 0:
			fallback = slot
	return fallback
