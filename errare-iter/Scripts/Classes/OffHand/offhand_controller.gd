class_name OffHandController
extends Node
## Mão esquerda ("de suporte"). Fica no Player, ao lado do MeleeController da mão direita.
##
## • O item vem do slot "Mão esquerda" do inventário (HandItemData: o WeaponData dá o modelo,
##   o encaixe na mão, as animações LH_... e os golpes).
## • O botão (`use_action`, padrão: botão direito do mouse) vai para a OffHandAction do item.
##   Sem ação = golpes da arma (adaga). Tocha/vela = OffHandLightAction.
## • `usable_while_other_busy` (WeaponData): sem ele, uma mão não age enquanto a outra está
##   ocupada. Vale para as duas mãos (este node configura as duas).
## • Guardar: o botão de guardar do inventário guarda a direita e, apertando de novo, a esquerda.

## Inventário (vazio = procura nos irmãos).
@export var inventory: PlayerInventory
## MeleeController da MÃO ESQUERDA (attack_action vazio: este node manda nele).
@export var melee: MeleeController
## MeleeController da mão direita (vazio = o do inventário).
@export var right_melee: MeleeController
## Ação do Input Map do botão da mão esquerda (criada sozinha, no botão direito do mouse).
@export var use_action: StringName = &"offhand_use"

var item: InventoryItem
var action: OffHandAction
## Estado da ação atual (as ações são recursos compartilhados e não guardam estado).
var action_state: Dictionary = {}
var _lowered := false
var _default_action := OffHandAction.new()
var _audio: AudioStreamPlayer


func _ready() -> void:
	if inventory == null:
		for c in get_parent().get_children():
			if c is PlayerInventory:
				inventory = c
	if right_melee == null and inventory != null:
		right_melee = inventory.melee
	if melee == null or inventory == null:
		push_warning("OffHandController: defina 'melee' (mão esquerda) e 'inventory'.")
		set_process(false)
		set_process_unhandled_input(false)
		return
	_ensure_input()
	melee.can_act = func() -> bool: return can_use()
	if right_melee != null:
		right_melee.can_act = func() -> bool:
			return not is_busy() or _flag(Equipment.SlotId.RIGHT_HAND) \
					or (action != null and not _lowered and action.yield_to_other_hand(self))
	inventory.equipment_changed.connect(_on_equipment_changed)
	_refresh.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if action == null or _lowered:
		return
	if event.is_action_pressed(use_action):
		action.on_press(self)
	elif event.is_action_released(use_action):
		action.on_release(self)


func _process(delta: float) -> void:
	if action != null and not _lowered:
		var p := get_player()
		if p != null and p.has_method(&"is_stunned") and p.is_stunned():
			return   # atordoado: a mão esquerda não age
		action.process(self, delta)


# ---------------------------------------------------------------- API

## Mão esquerda agindo (golpe, carga, troca, tocha levantada...).
func is_busy() -> bool:
	return melee.is_busy() or (action != null and action.is_busy(self))


## A mão esquerda pode começar algo agora? (regra usable_while_other_busy)
func can_use() -> bool:
	return right_melee == null or not right_melee.is_busy() or _flag(Equipment.SlotId.LEFT_HAND)


func has_item() -> bool:
	return item != null


func is_lowered() -> bool:
	return _lowered


## Abaixa a mão esquerda (guarda o item sem tirá-lo do slot).
func lower() -> void:
	if item == null or _lowered:
		return
	if action != null:
		action.on_unequip(self)
	_lowered = true
	melee.holster()


## Saca de volta o item abaixado.
func raise_hand() -> void:
	if not _lowered:
		return
	_lowered = false
	_equip_current()


## Gasta 1 do item da mão esquerda (arremessáveis). Acabou a pilha: o slot fica vazio.
func consume_one() -> void:
	inventory.consume_equipped(Equipment.SlotId.LEFT_HAND, 1)


## Toca uma animação na mão esquerda (nome curto; usa a library da arma, se tiver).
## `from_end` = vai direto para o último quadro (pose parada, ex.: escudo erguido).
func play(anim: StringName, blend: float = 0.1, from_end: bool = false) -> bool:
	if anim == &"" or melee.weapon == null:
		return false
	var full := melee.weapon.anim_name(anim)
	var ap := melee.animation_player
	if not ap.has_animation(full):
		return false
	ap.play(full, blend)
	if from_end:
		ap.seek(ap.get_animation(full).length, true)
	return true


## Animação atual da mão esquerda é esta (nome curto)?
func is_playing(anim: StringName) -> bool:
	return anim != &"" and melee.weapon != null and melee.animation_player.is_playing() \
			and melee.animation_player.current_animation == melee.weapon.anim_name(anim)


func get_player() -> Player:
	return get_parent() as Player


## HitReceiver do jogador (onde o escudo se registra como defesa).
func get_receiver() -> HitReceiver:
	for c in get_parent().get_children():
		if c is HitReceiver:
			return c
	return null


func get_stamina() -> StaminaComponent:
	return melee.stamina


## Toca um som sorteado da lista (2D, na cabeça do jogador).
func play_sound(list: Array[AudioStream], volume_db: float = 0.0) -> void:
	if list.is_empty():
		return
	if _audio == null:
		_audio = AudioStreamPlayer.new()
		_audio.max_polyphony = 4
		add_child(_audio)
	_audio.stream = list.pick_random()
	_audio.volume_db = volume_db
	_audio.pitch_scale = randf_range(0.92, 1.08)
	_audio.play()


## Treme a câmera (0..1).
func shake(amount: float) -> void:
	var p := get_player()
	if p != null and amount > 0.0:
		p.add_camera_shake(amount)


## Registra no histórico de ações (categoria = cor da moldura).
func log_action(text: String, category: StringName) -> void:
	if not text.is_empty():
		inventory.notify(text, "", 0.0, category)


# ---------------------------------------------------------------- interno

func _on_equipment_changed(slot: int) -> void:
	if slot == Equipment.SlotId.LEFT_HAND:
		_refresh()


func _refresh() -> void:
	var new_item := inventory.equipment.get_item(Equipment.SlotId.LEFT_HAND)
	if new_item == item and action != null:
		return
	if action != null:
		action.on_unequip(self)
	item = new_item
	_lowered = false
	_equip_current()


func _equip_current() -> void:
	action = null
	action_state = {}
	var weapon := _weapon_of(item)
	if weapon == null:
		if melee.weapon == null:
			melee.play_idle(0.0)   # mão vazia: idle da mão esquerda (unarmed_idle_animation)
		else:
			melee.holster()
		return
	var custom: OffHandAction = weapon.offhand_action
	action = custom if custom != null else _default_action
	melee.equip(weapon)
	action.on_equip(self)


func _weapon_of(it: InventoryItem) -> WeaponData:
	if it != null and it.data is HandItemData:
		return (it.data as HandItemData).weapon
	return null


## O item do slot pode agir com a outra mão ocupada?
func _flag(slot: int) -> bool:
	var it := inventory.equipment.get_item(slot)
	return it != null and it.data is EquipmentData and (it.data as EquipmentData).can_use_while_other_busy()


func _ensure_input() -> void:
	if InputMap.has_action(use_action):
		return
	InputMap.add_action(use_action)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event(use_action, ev)
