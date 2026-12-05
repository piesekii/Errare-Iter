class_name Player
extends CharacterBody3D

const HEADBOB_MOVE_AMOUNT = 0.06
const HEADBOB_FREQUENCY = 2.4
const CROUCH_TRANSLATE = 0.7
const CROUCH_JUMP_ADD = CROUCH_TRANSLATE * 1.2
var headbob_time := 0.0

@export_category("Movement")
@export var walk_speed: float = 6.0
@export var sprint_speed: float = 9.5
@export var jump_velocity: float = 4.5
@export var crouch_height: float = 0.5
@export var standing_height: float = 2.0

@export_category("Stamina")
## Estamina gasta por segundo correndo. O resto (barras, recarga) fica no StaminaComponent.
@export var sprint_stamina_cost: float = 20.0

@export_category("Camera Shake")
@export var shake_decay: float = 4.0
@export var shake_max_angle: float = 3.0
var _trauma: float = 0.0

@export_category("Stealth")
@export var stealth := 1.0

## Multiplicador da velocidade de andar/correr (equipamentos e efeitos, via PlayerInventory).
var speed_multiplier: float = 1.0
## Reduções temporárias de velocidade por fonte (ex.: escudo erguido). Multiplicam junto.
var _speed_modifiers: Dictionary = {}

@onready var stamina: StaminaComponent = $StaminaComponent
var is_sprinting: bool = false


@export_category("Camera")
@export var mouse_sensitivity: float = 0.003

@onready var head: Node3D = %Head
@onready var camera: Camera3D = %Camera3D
@onready var hit_cast: RayCast3D = %HitCast
@onready var damage_shader: ColorRect = $UI/Shaders/DamageShader
@onready var dialogue_manager: Node = $DialogueManager

var is_crouching: bool = false
## Empurrão de golpes recebidos (somado ao movimento; decai sozinho).
@export var knockback_friction: float = 12.0
var _knockback := Vector3.ZERO
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


## Força do flash da vinheta de dano (1 = cheio).
@export var damage_flash: float = 5.0
## Flash quando o golpe foi bloqueado pelo escudo (mais leve).
@export var blocked_flash: float = 0.35


func _on_damaged(_amount: float, hit: HitData) -> void:
	damage_shader.flash(blocked_flash if hit != null and hit.blocked else damage_flash)


## Chamado pelo HitReceiver (mesmo contrato do Dummy/Enemy). Empurra o jogador; o stagger do jogador não trava o controle.
func apply_knockback(vel: Vector3, _stagger_time: float) -> void:
	_knockback = Vector3(vel.x, 0.0, vel.z)
	if vel.y > 0.0:
		velocity.y = vel.y


## Chamado pelo HitReceiver depois do HealthComponent. A tela vermelha vem do sinal `damaged`; aqui só a câmera.
func take_hit(hit: HitData) -> void:
	add_camera_shake(clampf(0.35 + hit.damage / 60.0, 0.35, 0.9))


func _on_died(_hit: HitData) -> void:
	die()

func _ready() -> void:
	GlobalPlayerVariables.player = self
	add_to_group(&"grass_trampler")   # amassa a grama (GrassField)
	GlobalPlayerVariables.player_hand = %HandItem
	%BodyMesh.hide()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	

	
	GlobalGameSettings.changed.connect(_apply_settings)
	_apply_settings()

func _process(delta: float) -> void:
	#RenderingServer.global_shader_parameter_set("player_pos", global_position)
	_update_camera_shake(delta)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clamp(head.rotation.x, deg_to_rad(-89), deg_to_rad(89))

	if Input.is_action_just_pressed("drop_item"):
		var carried := GlobalPlayerVariables.item_being_carried as PickableBody
		if carried:
			carried.drop()
			_log_carry(carried, &"released")
	elif Input.is_action_just_pressed("throw_item"):
		var carried := GlobalPlayerVariables.item_being_carried as PickableBody
		if carried:
			carried.throw(-%Camera3D.global_transform.basis.z)
			_log_carry(carried, &"thrown")

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		_headbob_effect(delta)
		_handle_crouch(delta)
	if GlobalDialogue.is_in_dialogue:
		return
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	_update_stamina(delta, direction != Vector3.ZERO)
	var speed = get_move_speed()

	if direction:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.z = move_toward(velocity.z, 0, speed)
	
	if get_interactable_component_at_shapecast():
		get_interactable_component_at_shapecast().hover_cursor(self)
		if Input.is_action_just_pressed("interact"):
			get_interactable_component_at_shapecast().interact_with(self)
			
	_knockback = _knockback.move_toward(Vector3.ZERO, knockback_friction * delta)
	var walk_velocity := velocity
	velocity.x += _knockback.x
	velocity.z += _knockback.z
	move_and_slide()
	velocity.x = walk_velocity.x
	velocity.z = walk_velocity.z

func _apply_settings() -> void:
	mouse_sensitivity = GlobalGameSettings.mouse_sensitivity
	camera.fov = GlobalGameSettings.fov

func _headbob_effect(delta):
	headbob_time += delta * self.velocity.length()
	%Camera3D.transform.origin = Vector3(
		cos(headbob_time * HEADBOB_FREQUENCY * 0.5) * HEADBOB_MOVE_AMOUNT,
		sin(headbob_time * HEADBOB_FREQUENCY) * HEADBOB_MOVE_AMOUNT,
		0
	)

func get_interactable_component_at_shapecast() -> InteractableComponent:
	if !GlobalDialogue.is_in_dialogue:
		
		for i in %InteractionCast.get_collision_count():
			
			# Allow colliding with player
			if i > 0 and %InteractionCast.get_collider(0) != $".":
				return null
			var collider = %InteractionCast.get_collider(i)
			if collider:
				return collider.get_node_or_null("InteractableComponent")
			#if collider and collider.get_node_or_null("InteractableComponent") is InteractableComponent:
				#_update_reticle_state(ReticlesType.INTERACTABLE)
				#return collider.get_node_or_null("InteractableComponent")
		#_update_reticle_state(ReticlesType.DEFAULT)
		return null
	else:
		return null


func die():
	get_tree().reload_current_scene()

# Chamada pelas armas. amount vai de 0.0 a 1.0.
func add_camera_shake(amount: float) -> void:
	_trauma = minf(_trauma + amount, 1.0)


func _update_camera_shake(delta: float) -> void:
	if _trauma <= 0.0:
		return

	_trauma = maxf(_trauma - shake_decay * delta, 0.0)

	# Elevar ao quadrado faz a tremida forte ser bem forte e a fraca ser sutil
	var shake := _trauma * _trauma
	var max_angle := deg_to_rad(shake_max_angle)

	camera.rotation = Vector3(
		randf_range(-1.0, 1.0) * max_angle * shake,
		randf_range(-1.0, 1.0) * max_angle * shake,
		randf_range(-1.0, 1.0) * max_angle * shake * 0.5   # inclinação lateral mais leve
	)

	# Quando termina, volta a câmera exatamente ao centro
	if _trauma <= 0.0:
		camera.rotation = Vector3.ZERO

func _update_stamina(delta: float, moving: bool) -> void:
	var wants_sprint := Input.is_action_pressed("sprint") and not is_crouching and not stamina.is_exhausted
	is_sprinting = wants_sprint and moving
	stamina.regen_multiplier = 3.5 if is_crouching else 1.0
	if is_sprinting:
		stamina.drain(sprint_stamina_cost * delta)
		if stamina.is_exhausted:
			is_sprinting = false

func get_move_speed() -> float:
	var mult := speed_multiplier
	for m in _speed_modifiers.values():
		mult *= m
	if is_sprinting:
		return sprint_speed * mult
	elif is_crouching:
		return walk_speed / 4.5 * mult
	return walk_speed * mult


## Liga uma redução de velocidade de `source` (1 = sem efeito). Chamar de novo atualiza.
func set_speed_modifier(source: Object, multiplier: float) -> void:
	_speed_modifiers[source.get_instance_id()] = multiplier


func clear_speed_modifier(source: Object) -> void:
	_speed_modifiers.erase(source.get_instance_id())


@onready var _original_capsule_height = $CollisionShape3D.shape.height
func _handle_crouch(delta) -> void:
	var was_crouched_last_frame = is_crouching
	if Input.is_action_pressed("crouch"):
		is_crouching = true
	elif is_crouching and not self.test_move(self.global_transform, Vector3(0,CROUCH_TRANSLATE,0)):
		is_crouching = false
	
	# Allow for crouch to heighten/extend a jump
	var translate_y_if_possible := 0.0
	if was_crouched_last_frame != is_crouching and not is_on_floor():
		translate_y_if_possible = CROUCH_JUMP_ADD if is_crouching else -CROUCH_JUMP_ADD
	# Make sure not to get player stuck in floor/ceiling during crouch jumps
	if translate_y_if_possible != 0.0:
		var result = KinematicCollision3D.new()
		self.test_move(self.global_transform, Vector3(0,translate_y_if_possible,0), result)
		self.position.y += result.get_travel().y
		%Head.position.y -= result.get_travel().y
		%Head.position.y = clampf(%Head.position.y, -CROUCH_TRANSLATE, 0)
	
	%Head.position.y = move_toward(%Head.position.y, -CROUCH_TRANSLATE if is_crouching else 0.0, 7.0 * delta)
	$CollisionShape3D.shape.height = _original_capsule_height - CROUCH_TRANSLATE if is_crouching else _original_capsule_height
	$CollisionShape3D.position.y = $CollisionShape3D.shape.height / 2

func deactivate_shaders() -> void:
	for i in %Shaders.get_children():
		i.visible = !i.visible


func _log_carry(body: PickableBody, verb: StringName) -> void:
	if GlobalInventory.inventory != null:
		GlobalInventory.inventory.log_carry(body, verb)
