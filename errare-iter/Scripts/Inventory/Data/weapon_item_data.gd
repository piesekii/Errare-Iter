@tool
class_name HandItemData
extends EquipmentData
## Item que vai na MÃO: arma, tocha, vela, escudo, adaga, granada...
## Este recurso é a parte de INVENTÁRIO (nome, ícone, tamanho, ID, lore, bônus).
## Como ele é segurado e usado (modelo, animações, golpes, em que mão vai, ação da mão
## esquerda) fica no WeaponData de `weapon`, que o MeleeController usa.

## Como o item é segurado e usado (obrigatório para aparecer na mão).
@export var weapon: WeaponData


func _init() -> void:
	slot = Slot.HAND


## O slot é sempre "Mão": esconde o campo no Inspector.
func _validate_property(property: Dictionary) -> void:
	if property.name == &"slot":
		property.usage = PROPERTY_USAGE_STORAGE


func get_type_label() -> String:
	if type_label != "":
		return type_label
	if weapon == null or weapon.light_chain.is_empty():
		return "Item de mão"
	return "Arma de duas mãos" if weapon.two_handed else "Arma"


func fits_main_hand() -> bool:
	return weapon != null and weapon.fits_main_hand()


func fits_off_hand() -> bool:
	return weapon != null and weapon.fits_off_hand()


func is_two_handed() -> bool:
	return weapon != null and weapon.two_handed


func can_use_while_other_busy() -> bool:
	return weapon != null and weapon.usable_while_other_busy


## Dano de cada golpe da sequência (já com o multiplicador da arma).
func hit_damages() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if weapon == null:
		return out
	for attack in weapon.light_chain:
		if attack != null:
			out.append(attack.damage * weapon.damage_multiplier)
	return out


# --- Migração: estes campos ficavam no item; agora ficam no WeaponData (copiados se vierem de .tres antigo).
func _set(property: StringName, value: Variant) -> bool:
	if weapon == null:
		return property in [&"hand_use", &"two_handed", &"usable_while_other_busy", &"offhand_action"]
	match property:
		&"hand_use":
			weapon.hand_use = value
			return true
		&"two_handed":
			weapon.two_handed = value
			return true
		&"usable_while_other_busy":
			weapon.usable_while_other_busy = value
			return true
		&"offhand_action":
			weapon.offhand_action = value
			return true
	return false
