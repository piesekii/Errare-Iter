class_name WeaponItemData
extends EquipmentData
## Arma como item. A parte de COMBATE (golpes, animações, modelo) continua no WeaponData que o
## MeleeController já usa; este recurso só liga a arma ao inventário.

@export var weapon: WeaponData


func _init() -> void:
	slot = Slot.HAND


func get_type_label() -> String:
	if type_label != "":
		return type_label
	return "Arma de duas mãos" if two_handed else "Arma"


## Dano de cada golpe da sequência (já com o multiplicador da arma).
func hit_damages() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if weapon == null:
		return out
	for attack in weapon.light_chain:
		if attack != null:
			out.append(attack.damage * weapon.damage_multiplier)
	return out
