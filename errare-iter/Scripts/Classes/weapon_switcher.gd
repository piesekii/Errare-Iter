class_name WeaponSwitcher
extends Node
## Inventário mínimo de armas + input. O MeleeController só expõe equip(); quem decide
## "qual arma" é este node (ou, no futuro, o seu inventário de verdade).
##
## Input Map (crie em Project Settings > Input Map; tudo é opcional):
##   weapon_next, weapon_prev   (ex.: roda do mouse, Q/E)
##   weapon_slot_0 (punhos), weapon_slot_1, weapon_slot_2, weapon_slot_3 ... (teclas 1-4)
##   weapon_holster   guarda a arma e fica sem nenhuma; apertar de novo saca a última arma

@export var melee: MeleeController
## Armas além do punho: Espada Longa, Adaga, Martelo...
@export var weapons: Array[WeaponData] = []
## Usa a arma atual do MeleeController (punho) como slot 0.
@export var include_unarmed_slot: bool = true

var _slots: Array[WeaponData] = []
var _target: int = 0  # índice da arma PEDIDA (atualiza na hora, mesmo no meio da animação de troca)
var _holstered := false  # guardar foi PEDIDO (atualiza na hora); _target continua sendo a última arma


func _ready() -> void:
	if melee == null:
		push_warning("WeaponSwitcher: defina 'melee'.")
		set_process_unhandled_input(false)
		return
	if include_unarmed_slot and melee.weapon != null:
		_slots.append(melee.weapon)
	for w in weapons:
		if w != null and not _slots.has(w):
			_slots.append(w)
	melee.weapon_changed.connect(_on_weapon_changed)


func _unhandled_input(event: InputEvent) -> void:
	if _slots.is_empty():
		return
	if _pressed(event, &"weapon_next"):
		select(_target + 1)
	elif _pressed(event, &"weapon_prev"):
		select(_target - 1)
	elif _pressed(event, &"weapon_holster"):
		toggle_holster()
	else:
		for i in _slots.size():
			if _pressed(event, StringName("weapon_slot_%d" % i)):
				select(i)
				break


func select(index: int) -> void:
	if _slots.is_empty():
		return
	_target = posmod(index, _slots.size())
	_holstered = false
	melee.equip(_slots[_target])


## Guarda a arma (fica sem nenhuma) ou, se já guardou, saca de volta a última.
func toggle_holster() -> void:
	if _holstered:
		select(_target)
	else:
		_holstered = true
		melee.holster()


func _on_weapon_changed(w: WeaponData) -> void:
	var i := _slots.find(w)
	if i >= 0:
		_target = i


func _pressed(event: InputEvent, action: StringName) -> bool:
	return InputMap.has_action(action) and event.is_action_pressed(action)
