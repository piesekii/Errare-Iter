class_name EquipmentData
extends ItemData
## Item que se equipa: armadura, anel, escudo, tocha...
## Enquanto equipado aplica `modifiers` nos atributos e ativa os `effects` (efeitos especiais).

enum Slot { HAND, HEAD, CHEST, LEGS, FEET, RING }
enum HandUse {
	MAIN_HAND,  ## Só mão direita.
	OFF_HAND,   ## Só mão esquerda (escudo, tocha).
	EITHER,     ## Qualquer mão.
}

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

@export_group("Mãos")
## Em que mão pode ir (só vale para slot = HAND).
@export var hand_use: HandUse = HandUse.MAIN_HAND
## Ocupa as duas mãos: fica na direita e bloqueia a esquerda.
@export var two_handed: bool = false


func get_type_label() -> String:
	if type_label != "":
		return type_label
	return SLOT_LABELS.get(slot, "Equipamento")


func fits_main_hand() -> bool:
	return slot == Slot.HAND and hand_use != HandUse.OFF_HAND


func fits_off_hand() -> bool:
	return slot == Slot.HAND and not two_handed and hand_use != HandUse.MAIN_HAND
