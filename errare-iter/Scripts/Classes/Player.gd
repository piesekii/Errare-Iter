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

@export_category("Água")
## Velocidade de subir segurando pulo.
@export var swim_up_speed: float = 10.0
## Velocidade de afundar segurando agachar.
@export var swim_down_speed: float = 8.0
## Gravidade dentro d'água (fração da normal).
@export_range(0.0, 1.0) var water_gravity_scale: float = 0.1
## Quanto a água freia o movimento (maior = mais "grossa").
@export var water_drag: float = 2.0

@export_category("Escadas")
## Altura máxima de degrau que o player sobe/desce sem pular.
@export var max_step_height: float = 0.5
## Velocidade mínima com que a câmera volta ao lugar depois de um degrau.
@export var stair_camera_speed: float = 3.0

@export_category("Noclip (só em debug)")
## Multiplicador de velocidade voando (correr = x3).
@export var noclip_speed_mult: float = 3.0
var noclip := false
var in_water := false

@export_category("Stamina")
## Estamina gasta por segundo correndo. O resto (barras, recarga) fica no StaminaComponent.
@export var sprint_stamina_cost: float = 20.0

@export_category("Camera Shake")
@export var shake_decay: float = 4.0
@export var shake_max_angle: float = 3.0
var _trauma: float = 0.0

@export_category("Combate")
## Velocidade enquanto ataca ou carrega um golpe (estilo Skyrim). 1 = sem lentidão.
@export_range(0.05, 1.0) var attack_move_multiplier: float = 0.4

@export_category("Atordoado (stun)")
## Velocidade enquanto atordoado (não ataca, não bloqueia, não usa itens).
@export_range(0.0, 1.0) var stun_move_multiplier: float = 0.4
## Inclinação máxima da câmera balançando (graus).
@export var stun_tilt_deg: float = 7.0
@export var stun_wobble_speed: float = 5.0
## Força da vinheta (bordas escuras) no auge do stun.
@export_range(0.0, 1.0) var stun_vignette_strength: float = 0.75
@export var stun_vignette_color := Color(0.05, 0.0, 0.0)

signal stunned(time: float)
var stun_time_left := 0.0
var _stun_total := 0.0
var _stun_t := 0.0
var _shake_rot := Vector3.ZERO
var _vignette: ColorRect
var _melee: MeleeController
var _attack_mod_key := RefCounted.new()   # chaves das reduções de velocidade
var _stun_mod_key := RefCounted.new()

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
	_setup_stair_rays()
	GlobalPlayerVariables.player = self
	add_to_group(&"grass_trampler")   # amassa a grama (GrassField)
	GlobalPlayerVariables.player_hand = %HandItem
	%BodyMesh.hide()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	

	
	GlobalGameSettings.changed.connect(_apply_settings)
	_apply_settings()
	_melee = _find_melee()
	_build_vignette()
	GlobalSave.player_ready(self)

func _process(delta: float) -> void:
	#RenderingServer.global_shader_parameter_set("player_pos", global_position)
	_update_camera_shake(delta)
	_update_attack_slowdown()
	_update_turn_cap(delta)
	_update_stun(delta)
	_apply_camera_rotation()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var yaw: float = -event.relative.x * mouse_sensitivity
		var pitch: float = -event.relative.y * mouse_sensitivity
		if _turn_cap_active:
			# Turn cap: durante o golpe a câmera gira no máximo X graus/s (o excesso é descartado).
			# Girar o mouse acelera ou atrasa o golpe (accel/drag) sem virar instantaneamente.
			yaw = clampf(yaw, -_yaw_budget, _yaw_budget)
			pitch = clampf(pitch, -_pitch_budget, _pitch_budget)
			_yaw_budget -= absf(yaw)
			_pitch_budget -= absf(pitch)
		rotate_y(yaw)
		head.rotate_x(pitch)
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
	if is_on_floor():
		_last_frame_was_on_floor = Engine.get_physics_frames()
	if is_on_floor():
		_last_safe_position = global_position
	if GlobalDialogue.is_in_dialogue or GlobalSave.menu_open:
		if not is_on_floor() and not noclip:
			velocity.y -= gravity * delta
		_slide_camera_smooth_back_to_origin(delta)
		return

	var input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	## Direção para onde a câmera olha (nadar e noclip seguem o olhar).
	var cam_direction: Vector3 = camera.global_transform.basis * Vector3(input_dir.x, 0, input_dir.y)

	in_water = _is_in_water()
	_handle_crouch(delta)

	if _handle_noclip(delta, cam_direction):
		_slide_camera_smooth_back_to_origin(delta)
		return

	_update_stamina(delta, direction != Vector3.ZERO)
	var speed = get_move_speed()

	if in_water:
		_handle_water_physics(delta, cam_direction, speed)
	else:
		var grounded := is_on_floor() or _snapped_to_stairs_last_frame
		if not grounded:
			velocity.y -= gravity * delta
		else:
			_headbob_effect(delta)
		if Input.is_action_just_pressed("jump") and grounded:
			velocity.y = jump_velocity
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
	if not _snap_up_stairs_check(delta):
		# Subir o degrau já move o corpo; só desliza quando não subiu.
		move_and_slide()
		_snap_down_to_stairs_check()
	velocity.x = walk_velocity.x
	velocity.z = walk_velocity.z
	_slide_camera_smooth_back_to_origin(delta)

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


## Último lugar com chão embaixo (as almas caem aqui, não no fundo de um buraco).
var _last_safe_position := Vector3.ZERO

func die():
	GlobalSave.player_died(self, _last_safe_position if _last_safe_position != Vector3.ZERO else global_position)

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

	_shake_rot = Vector3(
		randf_range(-1.0, 1.0) * max_angle * shake,
		randf_range(-1.0, 1.0) * max_angle * shake,
		randf_range(-1.0, 1.0) * max_angle * shake * 0.5   # inclinação lateral mais leve
	)

	# Quando termina, volta a câmera exatamente ao centro
	if _trauma <= 0.0:
		_shake_rot = Vector3.ZERO


# ================================================================ combate: lentidão e stun

func _find_melee() -> MeleeController:
	var found := find_children("*", "MeleeController", true, false)
	for m in found:
		if (m as MeleeController).owner_body == self:
			return m
	return found[0] as MeleeController if not found.is_empty() else null


var _turn_cap_active := false
var _yaw_budget := 0.0
var _pitch_budget := 0.0

## Orçamento de giro do próximo frame, pelo turn_cap_deg do golpe em andamento (AttackData).
func _update_turn_cap(delta: float) -> void:
	var cap := _melee.current_turn_cap() if _melee else 0.0
	_turn_cap_active = cap > 0.0
	if _turn_cap_active:
		_yaw_budget = deg_to_rad(cap) * delta
		_pitch_budget = _yaw_budget


## Atacando ou carregando um golpe: anda bem mais devagar.
func _update_attack_slowdown() -> void:
	var attacking := _melee != null and (_melee.state == MeleeController.State.ATTACKING \
			or _melee.state == MeleeController.State.CHARGING or _melee.state == MeleeController.State.RECOIL)
	if attacking and not is_stunned():   # atordoado já anda devagar: não acumula
		set_speed_modifier(_attack_mod_key, attack_move_multiplier)
	else:
		clear_speed_modifier(_attack_mod_key)


## Atordoa o player: anda devagar, não ataca, não bloqueia, câmera balança e as bordas escurecem.
## Usado pelo recoil na parede e pela guarda quebrada (efeito padrão do jogo).
func stun(time: float) -> void:
	if time <= 0.0:
		return
	if stun_time_left <= 0.0:
		_stun_t = 0.0
	stun_time_left = maxf(stun_time_left, time)
	_stun_total = maxf(_stun_total if stun_time_left > 0.0 else 0.0, stun_time_left)
	set_speed_modifier(_stun_mod_key, stun_move_multiplier)
	if _melee:
		_melee.interrupt()
	add_camera_shake(0.35)
	stunned.emit(time)


func is_stunned() -> bool:
	return stun_time_left > 0.0


func _update_stun(delta: float) -> void:
	var strength := 0.0
	if stun_time_left > 0.0:
		stun_time_left = maxf(stun_time_left - delta, 0.0)
		_stun_t += delta
		# entra rápido, sai suave
		strength = minf(_stun_t / 0.12, 1.0) * clampf(stun_time_left / 0.35, 0.0, 1.0)
		if stun_time_left <= 0.0:
			clear_speed_modifier(_stun_mod_key)
			_stun_total = 0.0
	if _vignette:
		(_vignette.material as ShaderMaterial).set_shader_parameter(&"strength", strength * stun_vignette_strength)
		_vignette.visible = strength > 0.001
	_stun_strength = strength


var _stun_strength := 0.0

func _apply_camera_rotation() -> void:
	var tilt := 0.0
	var pitch := 0.0
	if _stun_strength > 0.0:
		tilt = sin(_stun_t * stun_wobble_speed) * deg_to_rad(stun_tilt_deg) * _stun_strength
		pitch = sin(_stun_t * stun_wobble_speed * 0.7 + 1.3) * deg_to_rad(stun_tilt_deg * 0.3) * _stun_strength
	camera.rotation = _shake_rot + Vector3(pitch, 0.0, tilt)


func _build_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.name = "StunVignette"
	layer.layer = 5
	add_child(layer)
	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.visible = false
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float strength = 0.0;
uniform vec4 tint : source_color = vec4(0.05, 0.0, 0.0, 1.0);
void fragment() {
	float d = distance(UV, vec2(0.5)) * 1.45;
	float v = smoothstep(0.35, 1.0, d) * strength;
	COLOR = vec4(tint.rgb, v);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"tint", stun_vignette_color)
	_vignette.material = mat
	layer.add_child(_vignette)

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
## Altura da cabeça pelo agachar (0 = em pé). Somada ao deslize dos degraus em _apply_head_height.
var _head_crouch_y := 0.0
func _handle_crouch(delta) -> void:
	var was_crouched_last_frame = is_crouching
	# Na água e no noclip o agachar vira "descer"; o player fica em pé.
	var wants_crouch: bool = Input.is_action_pressed("crouch") and not in_water and not noclip
	if wants_crouch:
		is_crouching = true
	elif is_crouching and not self.test_move(self.global_transform, Vector3(0,CROUCH_TRANSLATE,0)):
		is_crouching = false
	
	# Agachar no ar encolhe as pernas para cima (crouch jump estilo Source): alcança bordas mais altas.
	var translate_y_if_possible := 0.0
	if was_crouched_last_frame != is_crouching and not is_on_floor() and not _snapped_to_stairs_last_frame:
		translate_y_if_possible = CROUCH_JUMP_ADD if is_crouching else -CROUCH_JUMP_ADD
	# Make sure not to get player stuck in floor/ceiling during crouch jumps
	if translate_y_if_possible != 0.0:
		var result = KinematicCollision3D.new()
		self.test_move(self.global_transform, Vector3(0,translate_y_if_possible,0), result)
		self.position.y += result.get_travel().y
		_head_crouch_y -= result.get_travel().y
		_head_crouch_y = clampf(_head_crouch_y, -CROUCH_TRANSLATE, 0)
	
	_head_crouch_y = move_toward(_head_crouch_y, -CROUCH_TRANSLATE if is_crouching else 0.0, 7.0 * delta)
	_apply_head_height()
	$CollisionShape3D.shape.height = _original_capsule_height - CROUCH_TRANSLATE if is_crouching else _original_capsule_height
	$CollisionShape3D.position.y = $CollisionShape3D.shape.height / 2


# ================================================================ água

## Está dentro de alguma área do grupo "water_area" (WaterVolume)?
func _is_in_water() -> bool:
	for area in get_tree().get_nodes_in_group(&"water_area"):
		if area is Area3D and area.overlaps_body(self):
			return true
	return false


## Nadar: anda para onde a câmera olha, pulo sobe, agachar desce, a água freia tudo.
func _handle_water_physics(delta: float, cam_direction: Vector3, speed: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * water_gravity_scale * delta
	velocity += cam_direction * speed * delta * water_drag
	if Input.is_action_pressed("jump"):
		velocity.y += swim_up_speed * delta
	if Input.is_action_pressed("crouch"):
		velocity.y -= swim_down_speed * delta
	velocity = velocity.lerp(Vector3.ZERO, water_drag * delta)


# ================================================================ noclip

func _handle_noclip(delta: float, cam_direction: Vector3) -> bool:
	if OS.has_feature("debug") and InputMap.has_action(&"noclip") and Input.is_action_just_pressed(&"noclip"):
		noclip = not noclip
		velocity = Vector3.ZERO
	$CollisionShape3D.disabled = noclip
	if not noclip:
		return false
	var speed := walk_speed * noclip_speed_mult
	if Input.is_action_pressed("sprint"):
		speed *= 3.0
	var dir := cam_direction
	if Input.is_action_pressed("jump"):
		dir += Vector3.UP
	if Input.is_action_pressed("crouch"):
		dir += Vector3.DOWN
	velocity = dir.limit_length(1.0) * speed
	global_position += velocity * delta
	return true


# ================================================================ escadas

var _snapped_to_stairs_last_frame := false
var _last_frame_was_on_floor := -INF
var _stairs_below: RayCast3D
var _stairs_ahead: RayCast3D
var _stair_camera_offset := 0.0   # câmera ainda "atrasada" depois de um degrau (some aos poucos)


## Cria os dois raycasts dos degraus (não precisa mexer na cena).
func _setup_stair_rays() -> void:
	_stairs_below = RayCast3D.new()
	_stairs_below.name = "StairsBelowRayCast3D"
	_stairs_below.target_position = Vector3(0, -(max_step_height + 0.25), 0)
	_stairs_ahead = RayCast3D.new()
	_stairs_ahead.name = "StairsAheadRayCast3D"
	_stairs_ahead.target_position = Vector3(0, -(max_step_height + 0.05), 0)
	for ray in [_stairs_below, _stairs_ahead]:
		ray.collision_mask = collision_mask
		ray.add_exception(self)
		ray.enabled = false   # só atualiza quando chamado
		add_child(ray, false, Node.INTERNAL_MODE_BACK)


func is_surface_too_steep(normal: Vector3) -> bool:
	return normal.angle_to(Vector3.UP) > floor_max_angle


func _is_stair_collider(collider: Object) -> bool:
	return collider is StaticBody3D or collider is CSGShape3D or collider is GridMap


## Descendo degraus: cola no chão em vez de "voar" do degrau.
func _snap_down_to_stairs_check() -> void:
	var did_snap := false
	_stairs_below.force_raycast_update()
	var floor_below: bool = _stairs_below.is_colliding() and not is_surface_too_steep(_stairs_below.get_collision_normal())
	var was_on_floor_last_frame: bool = Engine.get_physics_frames() == _last_frame_was_on_floor
	if not is_on_floor() and velocity.y <= 0 and (was_on_floor_last_frame or _snapped_to_stairs_last_frame) and floor_below:
		var body_test_result := KinematicCollision3D.new()
		if test_move(global_transform, Vector3(0, -max_step_height, 0), body_test_result):
			_offset_camera_for_step(body_test_result.get_travel().y)
			position.y += body_test_result.get_travel().y
			apply_floor_snap()
			did_snap = true
	_snapped_to_stairs_last_frame = did_snap


## Subindo degraus: se há um degrau baixo à frente, teleporta para cima dele.
func _snap_up_stairs_check(delta: float) -> bool:
	if not is_on_floor() and not _snapped_to_stairs_last_frame:
		return false
	if velocity.y > 0 or (velocity * Vector3(1, 0, 1)).length() == 0:
		return false
	var expected_move_motion := velocity * Vector3(1, 0, 1) * delta
	var step_pos_with_clearance := global_transform.translated(expected_move_motion + Vector3(0, max_step_height * 2, 0))
	var down_check_result := KinematicCollision3D.new()
	if test_move(step_pos_with_clearance, Vector3(0, -max_step_height * 2, 0), down_check_result) \
			and _is_stair_collider(down_check_result.get_collider()):
		var step_height := ((step_pos_with_clearance.origin + down_check_result.get_travel()) - global_position).y
		if step_height > max_step_height or step_height <= 0.01 \
				or (down_check_result.get_position() - global_position).y > max_step_height:
			return false
		_stairs_ahead.global_position = down_check_result.get_position() + Vector3(0, max_step_height, 0) \
				+ expected_move_motion.normalized() * 0.1
		_stairs_ahead.force_raycast_update()
		if _stairs_ahead.is_colliding() and not is_surface_too_steep(_stairs_ahead.get_collision_normal()):
			var new_pos := step_pos_with_clearance.origin + down_check_result.get_travel()
			_offset_camera_for_step(new_pos.y - global_position.y)
			global_position = new_pos
			apply_floor_snap()
			_snapped_to_stairs_last_frame = true
			return true
	return false


## O corpo pulou `dy` num degrau: a câmera fica onde estava e desliza até o lugar.
func _offset_camera_for_step(dy: float) -> void:
	_stair_camera_offset = clampf(_stair_camera_offset - dy, -max_step_height * 2.0, max_step_height * 2.0)
	_apply_head_height()


func _slide_camera_smooth_back_to_origin(delta: float) -> void:
	if _stair_camera_offset == 0.0:
		return
	var move_amount := maxf(velocity.length() * delta, stair_camera_speed * delta)
	_stair_camera_offset = move_toward(_stair_camera_offset, 0.0, move_amount)
	_apply_head_height()


## Head.y = agachar + deslize do degrau. (O Neck fica livre para a animação de respiração.)
func _apply_head_height() -> void:
	head.position.y = _head_crouch_y + _stair_camera_offset


func deactivate_shaders() -> void:
	for i in %Shaders.get_children():
		i.visible = !i.visible


func _log_carry(body: PickableBody, verb: StringName) -> void:
	if GlobalInventory.inventory != null:
		GlobalInventory.inventory.log_carry(body, verb)
