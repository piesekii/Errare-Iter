class_name EquipmentData
extends ItemData
## Item que se equipa: armadura, anel... (itens de mão usam HandItemData, que estende este).
## Enquanto equipado aplica `modifiers` nos atributos e ativa os `effects` (efeitos especiais).

enum Slot { HAND, HEAD, CHEST, LEGS, FEET, RING }

const SLOT_LABELS := {
	Slot.HAND: "Mão",
	Slot.HEAD: "Cabeça",
	Slot.CHEST: "Peitoral",
	Slot.LEGS: "Pernas",
	Slot.FEET: "Botas",
	Slot.RING: "Anel",
}

@export var slot: Slot = Slot.HEAD
## Bônus enquanto equipado (defesa, vida máxima, furtividade...).
@export var modifiers: Array[StatModifier] = []
## Efeitos especiais enquanto equipado (regeneração, roubo de vida...).
@export var effects: Array[ItemEffect] = []


func get_type_label() -> String:
	if type_label != "":
		return type_label
	return SLOT_LABELS.get(slot, "Equipamento")


## Itens de mão (HandItemData) respondem pelo WeaponData; o resto nunca vai nas mãos.
func fits_main_hand() -> bool:
	return false


func fits_off_hand() -> bool:
	return false


func is_two_handed() -> bool:
	return false


func can_use_while_other_busy() -> bool:
	return false
