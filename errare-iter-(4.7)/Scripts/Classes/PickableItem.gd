class_name PickableBody
extends RigidBody3D

signal picked_up
signal dropped

## Item que vai para o inventário ao guardar (E). Vazio = objeto que só se carrega e arremessa.
@export var id_item : ItemData
## Nome no histórico de ações. Vazio = nome do item (id_item) ou, sem item, o nome do nó.
@export var display_name: String = ""

@export_group("Carregar")
@export var pull_strength := 14.0       # rigidez da puxada
@export var max_speed := 9.0            # velocidade máxima enquanto carregado
@export var rotation_strength := 10.0   # quão rápido acompanha a rotação do player
@export var break_distance := 1.6       # solta se ficar preso longe do alvo
@export var throw_speed := 10.0


var being_held := false
var target: Node3D                      # marcador na frente da câmera
var holder: CharacterBody3D             # quem está carregando

var _relative_yaw := 0.0                # yaw do item relativo ao alvo
var _saved_gravity := 1.0
var _saved_lin_damp := 0.0
var _saved_ang_damp := 0.0
var _saved_ccd := false
var _saved_can_sleep := true


func _ready() -> void:
	GlobalSave.register_pickable(self)
	# Garante a conexão com o InteractableComponent (sem duplicar)
	var comp := get_node_or_null("InteractableComponent")
	if comp and not comp.interacted.is_connected(_on_interactable_component_interacted):
		comp.interacted.connect(_on_interactable_component_interacted)

	if id_item == null:
		return

	# Reserva: se o ItemData não tem cena (world_scene_path vazio), guarda uma cópia deste objeto
	# em memória para poder largar o item / gerar o ícone. Itens do import (I_PK) já vêm com a cena.
	if id_item.get_world_scene() != null:
		return
	# Empacota uma cópia: os filhos importados têm owner = raiz do .glb,
	# e pack() só aceita filhos cujo owner seja o próprio nó empacotado.
	var copy := duplicate() as Node
	copy.transform = Transform3D.IDENTITY
	_set_owner_recursive(copy, copy)
	var packed_scene := PackedScene.new()
	if packed_scene.pack(copy) == OK:
		id_item.runtime_world_scene = packed_scene
	copy.free()


func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	for child in node.get_children():
		child.owner = new_owner
		_set_owner_recursive(child, new_owner)


func pick_up() -> void:
	if being_held or is_queued_for_deletion():
		return
	freeze = false
	target = GlobalPlayerVariables.player_hand
	holder = GlobalPlayerVariables.player
	being_held = true

	_saved_gravity = gravity_scale
	_saved_lin_damp = linear_damp
	_saved_ang_damp = angular_damp
	_saved_ccd = continuous_cd
	_saved_can_sleep = can_sleep

	gravity_scale = 0.0
	linear_damp = 4.0
	angular_damp = 6.0
	continuous_cd = true
	can_sleep = false
	sleeping = false

	# o item não levanta nem empurra o player enquanto é carregado
	if holder:
		holder.add_collision_exception_with(self)

	_relative_yaw = global_rotation.y - target.global_rotation.y

	GlobalPlayerVariables.item_being_carried = self
	picked_up.emit()
	if GlobalInventory.inventory != null:
		GlobalInventory.inventory.log_carry(self, &"holding")


func drop() -> void:
	if not being_held:
		return
	being_held = false
	GlobalPlayerVariables.item_being_carried = null

	# volta a colidir com o player assim que o item sair de dentro dele
	if holder and is_instance_valid(holder):
		_restore_collision_when_clear(holder)

	gravity_scale = _saved_gravity
	linear_damp = _saved_lin_damp
	angular_damp = _saved_ang_damp
	continuous_cd = _saved_ccd
	can_sleep = _saved_can_sleep
	linear_velocity = linear_velocity.limit_length(max_speed * 0.5)

	holder = null
	target = null
	dropped.emit()


func get_display_name() -> String:
	if not display_name.is_empty():
		return display_name
	if id_item != null:
		return id_item.display_name
	return String(name).trim_prefix("I_PK_").rstrip("0123456789").trim_suffix("_").capitalize()


func throw(direction: Vector3) -> void:
	if not being_held:
		return
	drop()
	var factor := clampf(1.0 / maxf(1.0, mass * 0.25), 0.2, 1.0)
	linear_velocity = direction.normalized() * throw_speed * factor


func _restore_collision_when_clear(character: CharacterBody3D) -> void:
	# espera o item sair da área do player antes de reativar a colisão
	while is_instance_valid(self) and is_instance_valid(character) \
			and not being_held and _overlaps_character(character):
		await get_tree().physics_frame

	# se foi pego de novo no meio da espera, mantém a exceção
	if is_instance_valid(self) and is_instance_valid(character) and not being_held:
		character.remove_collision_exception_with(self)


func _overlaps_character(character: CharacterBody3D) -> bool:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or col.shape == null or not is_inside_tree():
		return false

	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = col.shape
	query.transform = col.global_transform
	query.collision_mask = character.collision_layer
	query.exclude = [get_rid()]

	var hits := get_world_3d().direct_space_state.intersect_shape(query, 8)
	for h in hits:
		if h.collider == character:
			return true
	return false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not being_held:
		return
	if target == null or not is_instance_valid(target):
		drop()
		return

	# --- posição: velocidade em direção ao alvo ---
	var to_target := target.global_position - state.transform.origin
	if to_target.length() > break_distance:
		drop()
		return

	var weight_factor := clampf(1.0 - (mass / 60.0) * 0.6, 0.3, 1.0)
	state.linear_velocity = (to_target * pull_strength).limit_length(max_speed * weight_factor)

	# --- rotação: acompanha o yaw do player ---
	var desired_yaw := target.global_rotation.y + _relative_yaw
	var current_yaw := state.transform.basis.get_euler().y
	var yaw_error := wrapf(desired_yaw - current_yaw, -PI, PI)
	state.angular_velocity = Vector3.UP * yaw_error * rotation_strength


func _on_interactable_component_interacted() -> void:
	if is_queued_for_deletion():
		return   # acabou de ser guardado (E): não pega de novo
	# Igual ao item de uma das mãos (ex.: adaga de arremesso cravada): vai direto para a pilha da mão.
	if id_item != null and GlobalInventory.inventory != null \
			and GlobalInventory.inventory.add_to_equipped_stack(id_item):
		GlobalSave.mark_taken(self)
		queue_free()
		return
	pick_up()
