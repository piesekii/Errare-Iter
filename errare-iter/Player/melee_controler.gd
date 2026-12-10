class_name MeleeController extends Node
## Controla ataques corpo a corpo: input buffer, combos, janela de hit, varredura,
## ângulo do golpe e feedback. Não sabe nada sobre inimigos específicos.
##
## Cena esperada (exemplo):
##   Player (CharacterBody3D)
##     Camera3D
##     ArmsModel (AnimationPlayer, Skeleton3D > BoneAttachment3D > Marker3D "HitPoint")
##     MeleeController   <- este script

signal attack_started(attack: AttackData)
signal hit_landed(hit: HitData)
signal combo_ended
## A arma bateu numa parede e voltou (o dono fica atordoado).
signal recoiled(point: Vector3, normal: Vector3)
signal weapon_changed(weapon: WeaponData)
## Começou a carregar o próximo golpe (botão segurado com uma barra cheia).
signal charge_started(attack: AttackData)
## Parou de carregar. `power` = multiplicador de dano/empurrão aplicado (1.0 = golpe normal; 0.0 = cancelado).
signal charge_ended(power: float)

enum State { IDLE, ATTACKING, SWITCHING, CHARGING, RECOIL }

@export var camera: Camera3D
@export var animation_player: AnimationPlayer
## Marker3D na mão: ponto de hit do soco (e referência do mundo). Com arma na mão, os pontos de hit
## vêm dos WeaponHitPoint (ou Node3D "weapon_hitpoint*") desenhados na cena da arma.
@export var hit_origin: Node3D
@export var owner_body: CollisionObject3D
@export_flags_3d_physics var hit_mask: int = 1
@export var weapon: WeaponData
## Estamina do dono. Atacar zera; o golpe forte exige 1 barra cheia.
## Vazio = procura um "StaminaComponent" dentro do owner_body; se não achar, ataca sem estamina.
@export var stamina: StaminaComponent
## Marker3D na mão onde o modelo da arma é encaixado (filho do BoneAttachment3D da mão).
## Se vazio, é criado automaticamente ao lado do hit_origin do punho.
## DICA: crie o WeaponSocket você mesmo na cena da mão e gire-o UMA vez até os eixos dele
## representarem a palma; depois toda arma só precisa de um WeaponGrip na própria cena.
@export var weapon_socket: Node3D
## Animação dos braços sem arma nenhuma (depois de guardar com holster()). Nome COMPLETO, com a library
## (ex.: "fists/idle"). Vazio = os braços ficam parados no último frame da animação de guardar.
@export var unarmed_idle_animation: StringName = &"Unnamerd-Idle"
## false: trocar de arma no meio de um golpe espera o golpe acabar. true: cancela o golpe.
@export var can_cancel_attack_to_switch: bool = false

## Vazio = não lê o input sozinho: quem manda é outro script via press_attack()/release_attack()
## (ex.: o OffHandController da mão esquerda).
@export var attack_action: StringName = &"attack"
@export var input_buffer_time: float = 0.25
## Segurar menos que isso (segundos) conta como toque: golpe normal, que zera a estamina.
@export var tap_threshold: float = 0.12
@export var sweep_steps: int = 3
@export var hitstop_time_scale: float = 0.05

@export_group("Ataque direcional (mouse)")
## Cursor solto (estilo Mordhau): o mouse move um pontinho dentro de um círculo em volta da mira e ele
## volta devagar para o centro. O golpe sai na direção da barra em que o pontinho está no clique.
## Quanto o cursor anda por pixel de mouse (1 = borda do círculo).
@export var cursor_sensitivity: float = 0.025
## Velocidade com que o cursor volta ao centro (raios por segundo).
@export var cursor_return_speed: float = 1.6
## Raio da zona da estocada no centro (fração do círculo).
@export_range(0.05, 0.9) var stab_zone: float = 0.35

@export_group("Golpe desajeitado (cursor fora das barras)")
## Clicar num buraco entre as barras solta o golpe da barra mais próxima, porém fraco.
@export_range(0.0, 1.0) var clumsy_damage_multiplier: float = 0.6
## Velocidade da animação do golpe desajeitado.
@export_range(0.1, 1.0) var clumsy_speed_multiplier: float = 0.75
## Golpe desajeitado não encadeia combo.
@export var clumsy_breaks_combo: bool = true
## Retícula com os tracinhos das direções. Vazio = sem retícula.
@export var direction_reticle_scene: PackedScene = preload("res://Assets/UI/HUD/directional_reticle.tscn")

@export_group("Recoil (arma batendo na parede)")
## Quanto tempo a animação volta para trás antes do stun assumir.
@export var recoil_rewind_time: float = 0.25
## Velocidade da animação voltando (negativa = de trás para frente).
@export var recoil_rewind_speed: float = 1.5
## Som do impacto na parede. Vazio = som padrão (StunFX).
@export var recoil_sounds: Array[AudioStream] = []
@export var recoil_volume_db: float = 0.0
## Superfícies com normal mais "para cima" que isto são chão: golpe no chão não ricocheteia.
@export_range(0.0, 1.0) var recoil_floor_normal_y: float = 0.7

## Multiplicador de dano vindo dos atributos (equipamentos/efeitos, via PlayerInventory).
var outgoing_damage_multiplier: float = 1.0
## Se definido, só começa um golpe quando devolver true (ex.: a outra mão está ocupada).
## Combos já começados continuam.
var can_act: Callable

var state: State = State.IDLE
var combo_index: int = -1
var current_attack: AttackData

var _buffer_timer: float = 0.0
var _hit_phase: int = 0   # 0 = antes, 1 = ativa, 2 = encerrada
var _already_hit: Dictionary = {}
var _last_points := PackedVector3Array()
var _weapon_instance: Node3D
var _weapon_hit_markers: Array[Node3D] = []
var _pending_weapon: WeaponData
var _pending_holster := false   # pedido de guardar a arma e ficar sem nenhuma
var _switch_token: int = 0
var _shape := SphereShape3D.new()
var _hitstop_token: int = 0
var _recoil_timer := 0.0
var _cursor := Vector2.ZERO           # cursor solto da mira (comprimento 0..1; y para baixo)
var _pressed_dir: int = AttackData.Direction.STAB   # direção no momento do clique
var _pressed_clumsy := false         # clique fora das barras
var _clumsy := false                 # o golpe em andamento é desajeitado
var _last_attack: AttackData
var _charge_attack: AttackData
var _reticle: Control
var _hit_reactive_this_swing := false
var _validated: Dictionary = {}   # WeaponData já conferidas (avisa só uma vez por arma)
var _weapon_grip: WeaponGrip
# Valores grip_* usados no último encaixe: se mudarem (Inspector Remote, tuner, código), a arma é reencaixada.
var _placed_pos := Vector3.ZERO
var _placed_rot := Vector3.ZERO
var _placed_scale: float = 1.0
# Golpe carregado: botão segurado, golpe sendo carregado, quanto da barra já foi gasto, e o encaixe
# "parado" da arma (o tremor soma em cima dele).
var _attack_held := false
var _charge_index: int = 0
var _charge_t: float = 0.0
var _charge_spent: float = 0.0
var _power: float = 1.0   # multiplicador de dano/empurrão do golpe em andamento
var _weapon_base_xform := Transform3D.IDENTITY

func _ready() -> void:
	# Sincroniza animação com a física (hit consistente).
	animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	animation_player.animation_finished.connect(_on_animation_finished)
	if stamina == null and owner_body != null:
		stamina = owner_body.find_child("StaminaComponent", true, false) as StaminaComponent
	if weapon_socket == null and hit_origin != null and hit_origin.get_parent() != null:
		weapon_socket = Marker3D.new()
		weapon_socket.name = "WeaponSocket"
		hit_origin.get_parent().add_child(weapon_socket)
	if weapon:
		var initial := weapon
		weapon = null
		equip(initial, true)

## Reencaixa a arma sozinha quando grip_position / grip_rotation_deg / grip_scale mudam.
## Funciona editando no Inspector da aba Remote com o jogo rodando.
func _process(_delta: float) -> void:
	_update_reticle()
	if _weapon_instance == null or weapon == null:
		return
	if weapon.grip_position != _placed_pos or weapon.grip_rotation_deg != _placed_rot \
			or not is_equal_approx(weapon.grip_scale, _placed_scale):
		refresh_weapon_placement()
	if state == State.CHARGING:
		_apply_tremble()

## Tremor da arma enquanto carrega: cresce com a carga e fica no máximo ao ficar pronto.
func _apply_tremble() -> void:
	if not has_weapon_instance():
		return
	var atk := _charge_attack if _charge_attack else weapon.light_chain[_charge_index]
	var k := _charge_level()
	var pos := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) \
			* atk.tremble_position * k
	var rot := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) \
			* deg_to_rad(atk.tremble_rotation_deg) * k
	_weapon_instance.transform = _weapon_base_xform * Transform3D(Basis.from_euler(rot), pos)

## Reaplica os grip_* atuais da arma equipada.
func refresh_weapon_placement() -> void:
	if _weapon_instance == null or weapon == null:
		return
	_place_weapon(_weapon_instance, weapon, _weapon_grip)
	_remember_placement()

func has_weapon_instance() -> bool:
	return _weapon_instance != null and is_instance_valid(_weapon_instance)

func _remember_placement() -> void:
	_placed_pos = weapon.grip_position
	_placed_rot = weapon.grip_rotation_deg
	_placed_scale = weapon.grip_scale

# ---------------------------------------------------------------- troca de arma

## Pede a troca de arma. Sequência: guarda a atual -> troca o modelo -> saca a nova.
## Vários pedidos seguidos: só o mais recente vale. `instant` pula as animações (uso no _ready).
func equip(new_weapon: WeaponData, instant: bool = false) -> void:
	if new_weapon == null:
		return
	var was_holstering := _pending_holster
	_pending_holster = false   # equipar algo desiste de guardar
	if instant:
		_switch_token += 1  # invalida qualquer troca em andamento
		_pending_weapon = null
		_cancel_charge()
		_mount(new_weapon)
		state = State.IDLE
		combo_index = -1
		current_attack = null
		_power = 1.0
		_hit_phase = 0
		_play_idle()
		return
	# Mesma arma e nada na fila: nada a fazer. Se estava guardando, ela é guardada e sacada de novo.
	if new_weapon == weapon and _pending_weapon == null and not was_holstering:
		return
	_pending_weapon = new_weapon
	_start_switch_request()

## Guarda a arma atual (toca a animação de guardar) e fica sem nenhuma: sem modelo e sem atacar.
## Segue as mesmas regras de equip(): espera/cancela golpe, desiste de carga, pedido mais recente vale.
func holster() -> void:
	if weapon == null and _pending_weapon == null:
		return   # já está sem arma
	_pending_weapon = null
	_pending_holster = true
	_start_switch_request()

func is_holstered() -> bool:
	return weapon == null

## Inicia (ou deixa na fila) a troca pedida por equip()/holster().
func _start_switch_request() -> void:
	match state:
		State.IDLE:
			_run_switch()
		State.ATTACKING:
			# Sem cancelamento: _end_combo() retoma a troca quando o golpe acabar.
			if can_cancel_attack_to_switch:
				_end_combo()
		State.CHARGING:
			# Trocar de arma desiste da carga (sem golpe, sem gastar estamina).
			_cancel_charge()
			_run_switch()
		# SWITCHING: a sequência em andamento já pega o pedido mais recente.

func _run_switch() -> void:
	state = State.SWITCHING
	_buffer_timer = 0.0
	_switch_token += 1
	var token := _switch_token
	while _pending_weapon != null or _pending_holster:
		if weapon != null:
			await _play_and_wait(weapon.anim_name(weapon.holster_animation))
			if token != _switch_token:
				return
		if _pending_holster:
			_pending_holster = false
			_unmount()
			continue   # pode ter chegado um equip() enquanto guardava
		var next := _pending_weapon  # o pedido mais recente vale
		if next == null:
			break
		_pending_weapon = null
		_mount(next)
		await _play_and_wait(next.anim_name(next.draw_animation))
		if token != _switch_token:
			return
	state = State.IDLE
	_play_idle()

func _play_and_wait(anim: StringName) -> void:
	if anim == &"" or not animation_player.has_animation(anim):
		return
	animation_player.play(anim, 0.1)
	await get_tree().create_timer(animation_player.get_animation(anim).length).timeout

## Tira a arma da mão e fica sem nenhuma. Não toca animação.
func _unmount() -> void:
	if _weapon_instance:
		_weapon_instance.queue_free()
		_weapon_instance = null
	weapon = null
	_weapon_hit_markers.clear()
	_weapon_grip = null
	_already_hit.clear()
	weapon_changed.emit(null)

## Troca o modelo na mão e o ponto de hit. Não toca animação.
func _mount(new_weapon: WeaponData) -> void:
	if _weapon_instance:
		_weapon_instance.queue_free()
		_weapon_instance = null
	weapon = new_weapon
	_already_hit.clear()

	# Library de animações da arma: registrada com o nome = id da arma.
	if new_weapon.animations != null:
		var lib_name := new_weapon.library_name()
		if not animation_player.has_animation_library(lib_name):
			animation_player.add_animation_library(lib_name, new_weapon.animations)
		elif animation_player.get_animation_library(lib_name) != new_weapon.animations:
			push_warning("Arma '%s': já existe outra library '%s' no AnimationPlayer; usando a existente." % [new_weapon.debug_name(), lib_name])
	_validate_once(new_weapon)

	_weapon_hit_markers.clear()
	_weapon_grip = null
	if new_weapon.scene != null and weapon_socket != null:
		_weapon_instance = new_weapon.scene.instantiate() as Node3D
		_normalize_socket()
		weapon_socket.add_child(_weapon_instance)

		# Marcadores desenhados na cena da arma: WeaponGrip (pegada) e WeaponHitPoint (pontos de hit).
		var grip: WeaponGrip = null
		for n in _weapon_instance.find_children("*", "Node3D", true, false):
			if n is WeaponGrip:
				if grip == null:
					grip = n as WeaponGrip
			elif n is WeaponHitPoint or String(n.name).begins_with("weapon_hitpoint"):
				_weapon_hit_markers.append(n as Node3D)
		_weapon_grip = grip
		_place_weapon(_weapon_instance, new_weapon, grip)
		_remember_placement()

		if _weapon_hit_markers.is_empty():
			push_warning("Arma '%s': nenhum WeaponHitPoint na cena; usando o ponto do punho." % new_weapon.debug_name())

	weapon_changed.emit(weapon)

## Confere o WeaponData contra o AnimationPlayer e avisa no Output (uma vez por arma).
func _validate_once(w: WeaponData) -> void:
	if _validated.has(w):
		return
	_validated[w] = true
	for issue in w.validate(animation_player):
		push_warning("Arma '%s': %s" % [w.debug_name(), issue])

## Encaixa o modelo no WeaponSocket.
##   transform = ajuste fino (grip_* do WeaponData) * inverso da pegada (WeaponGrip)
## O inverso da pegada põe o WeaponGrip exatamente no socket; o ajuste fino mexe a partir dali
## (e a escala gira em torno da mão, não da origem do modelo).
## Sem WeaponGrip só vale o ajuste fino (comportamento antigo).
func _place_weapon(inst: Node3D, w: WeaponData, grip: WeaponGrip) -> void:
	var fine := Transform3D(
			Basis.from_euler(w.grip_rotation_deg * (PI / 180.0)).scaled(Vector3.ONE * w.grip_scale),
			w.grip_position)
	var align := Transform3D.IDENTITY
	if grip != null:
		var g := _transform_in(inst, grip)
		# Ignora a escala do próprio marker: só posição e orientação importam.
		align = Transform3D(g.basis.orthonormalized(), g.origin).affine_inverse()
	_weapon_base_xform = fine * align
	inst.transform = _weapon_base_xform

## Transform de `node` relativo a `root` (root é ancestral de node). Não depende da árvore.
func _transform_in(root: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node3D = node
	while n != null and n != root:
		t = n.transform * t
		n = n.get_parent() as Node3D
	return t

## O socket herda a escala minúscula da cadeia da mão. Cancela essa escala UMA vez no socket,
## assim tudo que fica dentro dele (a arma) trabalha em escala 1 = tamanho real do modelo.
## Usa a escala COM SINAL: se algum node da mão estiver espelhado (mão direita feita espelhando a esquerda),
## o sinal negativo também é cancelado, senão a arma sai gigante ou invertida.
func _normalize_socket() -> void:
	var parent := weapon_socket.get_parent_node_3d()
	if parent == null:
		return
	var ps := parent.global_transform.basis.get_scale()
	if absf(ps.x) < 0.000001 or absf(ps.y) < 0.000001 or absf(ps.z) < 0.000001:
		push_warning("WeaponSocket: escala do pai inválida %s; não normalizei." % ps)
		return
	weapon_socket.scale = Vector3.ONE / ps
func _play_idle(blend: float = 0.1) -> void:
	if weapon == null:
		if unarmed_idle_animation != &"" and animation_player.has_animation(unarmed_idle_animation):
			animation_player.play(unarmed_idle_animation, blend)
		return
	var idle := weapon.anim_name(weapon.idle_animation)
	if idle != &"" and animation_player.has_animation(idle):
		animation_player.play(idle, blend)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_cursor = (_cursor + (event as InputEventMouseMotion).relative * cursor_sensitivity).limit_length(1.0)
	if attack_action == &"":
		return
	if event.is_action_pressed(attack_action):
		press_attack()
	elif event.is_action_released(attack_action):
		release_attack()


## Equivale a apertar o botão de ataque (bufferizado; segurar carrega, se a arma permitir).
func press_attack() -> void:
	var aim := aim_result()   # direção decidida NO clique (mesmo se o golpe sair depois, no combo)
	_pressed_dir = aim.dir
	_pressed_clumsy = aim.clumsy
	_buffer_timer = input_buffer_time
	_attack_held = true


func release_attack() -> void:
	_attack_held = false


## Atacando, carregando ou trocando de arma.
func is_busy() -> bool:
	return state != State.IDLE


## Modelo da arma montado na mão (null = mão vazia).
func weapon_instance() -> Node3D:
	return _weapon_instance if is_instance_valid(_weapon_instance) else null


## Volta para a animação de idle da arma atual (ou da mão vazia).
func play_idle(blend: float = 0.1) -> void:
	_play_idle(blend)

func _physics_process(delta: float) -> void:
	_buffer_timer = maxf(_buffer_timer - delta, 0.0)
	_cursor = _cursor.move_toward(Vector2.ZERO, cursor_return_speed * delta)
	if weapon == null or weapon.light_chain.is_empty():
		return

	match state:
		State.IDLE:
			if _buffer_timer > 0.0:
				if _owner_stunned():
					_buffer_timer = 0.0   # atordoado: não ataca
				elif can_act.is_valid() and not can_act.call():
					_buffer_timer = 0.0   # a outra mão está ocupada: o clique é descartado
				else:
					_attack_or_charge(0)
		State.CHARGING:
			_update_charge(delta)
		State.ATTACKING:
			_update_attack()
		State.RECOIL:
			_recoil_timer -= delta
			if _recoil_timer <= 0.0:
				_end_combo()

# ---------------------------------------------------------------- golpe carregado

## Segurar o botão com uma barra cheia carrega o golpe; senão ele sai normal na hora.
func _attack_or_charge(index: int) -> void:
	var atk := _resolve_attack(index)
	if atk == null:
		return
	if _attack_held and _can_charge():
		_begin_charge(index, atk)
	else:
		_start_attack_data(atk, index, false, 1.0)

## Pode carregar: há pelo menos 1 barra de estamina cheia.
func _can_charge() -> bool:
	return stamina != null and stamina.has_full_bar()

## Carga atual (0..1) enquanto segura o golpe; 0 fora da carga. Usado por som/efeitos.
func charge_level() -> float:
	return _charge_level() if state == State.CHARGING else 0.0

## Quanto da barra do golpe já foi consumida (0..1).
func _charge_level() -> float:
	return clampf(_charge_spent / stamina.bar_size, 0.0, 1.0) if stamina != null else 0.0

## Trava no primeiro frame da animação do golpe e começa a consumir a barra.
func _begin_charge(index: int, atk: AttackData) -> void:
	state = State.CHARGING
	_buffer_timer = 0.0
	_charge_index = index
	_charge_attack = atk
	_charge_t = 0.0
	_charge_spent = 0.0
	var anim := weapon.anim_name(atk.animation)
	if animation_player.has_animation(anim):
		animation_player.play(anim, atk.blend_in, 0.0)
		animation_player.seek(0.0, true)
	charge_started.emit(atk)

func _update_charge(delta: float) -> void:
	var atk := _charge_attack
	_charge_t += delta
	# Consome no máximo UMA barra por golpe, no ritmo de charge_time.
	var want := stamina.bar_size * delta / maxf(atk.charge_time, 0.01)
	_charge_spent += stamina.spend(minf(want, stamina.bar_size - _charge_spent))
	var full := _charge_spent >= stamina.bar_size - 0.001 or stamina.value <= 0.0
	if _attack_held and not full:
		return
	_release_charge()

## Solta o golpe. Toque curto = golpe normal (zera a estamina); senão sai com o bônus proporcional à carga.
func _release_charge() -> void:
	var index := _charge_index
	var atk := _charge_attack
	var tap := _charge_t < tap_threshold
	var power := 1.0
	if not tap:
		power = 1.0 + atk.heavy_extra * lerpf(0.1, 1.0, _charge_level())
	if tap and stamina != null:
		stamina.restore(_charge_spent)   # toque não é carga: devolve o que o começo da carga gastou
	_finish_charge(0.0 if tap else power)
	_start_attack_data(atk, index, not tap, power)

## Encerra o estado de carga (restaura a arma parada).
func _finish_charge(power: float) -> void:
	if has_weapon_instance():
		_weapon_instance.transform = _weapon_base_xform
	charge_ended.emit(power)

## Desiste da carga sem atacar (troca de arma). A estamina já gasta não volta.
func _cancel_charge() -> void:
	if state != State.CHARGING:
		return
	state = State.IDLE
	_finish_charge(0.0)

# ---------------------------------------------------------------- combo / estado

func _start_attack(index: int) -> void:
	var atk := _resolve_attack(index)
	if atk:
		_start_attack_data(atk, index, false, 1.0)


# ---------------------------------------------------------------- direção (mouse)

## A arma tem golpes com direção? (senão vale o combo antigo, na ordem da lista)
func is_directional() -> bool:
	if weapon == null:
		return false
	for a in weapon.light_chain:
		if a != null and a.direction != AttackData.Direction.ANY:
			return true
	return false


## Direções com pelo menos um golpe nesta arma.
func available_directions() -> Array[int]:
	var out: Array[int] = []
	if weapon == null:
		return out
	for a in weapon.light_chain:
		if a != null and a.direction != AttackData.Direction.ANY and not out.has(a.direction):
			out.append(a.direction)
	return out


## Ângulo central (graus, 0 = direita, 90 = cima) de cada barra de direção.
const DIRECTION_ANGLE := {
	AttackData.Direction.RIGHT: 0.0, AttackData.Direction.OVERHEAD: 90.0,
	AttackData.Direction.LEFT: 180.0, AttackData.Direction.UNDERHAND: 270.0,
}


## Onde o cursor solto está: {dir, clumsy}. Centro = estocada; dentro de uma barra = aquela direção;
## num buraco entre barras = a barra mais próxima, com clumsy = true (golpe desajeitado).
func aim_result() -> Dictionary:
	if _cursor.length() < stab_zone:
		return {"dir": AttackData.Direction.STAB, "clumsy": false}
	var dirs := available_directions().filter(func(d): return DIRECTION_ANGLE.has(d))
	if dirs.is_empty():
		return {"dir": AttackData.Direction.STAB, "clumsy": false}
	var ang := rad_to_deg(atan2(-_cursor.y, _cursor.x))
	var half := (weapon.bar_width_deg() if weapon else 60.0) * 0.5
	var best: int = dirs[0]
	var best_diff := 999.0
	for d in dirs:
		var diff := absf(angle_difference(deg_to_rad(ang), deg_to_rad(DIRECTION_ANGLE[d])))
		diff = rad_to_deg(diff)
		if diff < best_diff:
			best_diff = diff
			best = d
	return {"dir": best, "clumsy": best_diff > half}


## Direção que o cursor aponta agora (veja aim_result).
func aimed_direction() -> int:
	return aim_result().dir


## Posição do cursor solto (comprimento 0..1, y para baixo). Usado pela retícula.
func cursor_position() -> Vector2:
	return _cursor


## Golpe que sai agora: sem direção = o próximo da lista; com direção = sorteado entre os da direção
## do clique. Direção sem golpe cai na estocada; sem estocada, qualquer golpe.
func _resolve_attack(index: int) -> AttackData:
	if weapon == null or weapon.light_chain.is_empty():
		return null
	if not is_directional():
		return weapon.light_chain[clampi(index, 0, weapon.light_chain.size() - 1)]
	var pool := _attacks_for(_pressed_dir)
	if pool.is_empty():
		pool = _attacks_for(AttackData.Direction.STAB)
	if pool.is_empty():
		pool = _attacks_for(AttackData.Direction.ANY)
	if pool.is_empty():
		pool = weapon.light_chain.filter(func(a): return a != null)
	if pool.size() > 1 and pool.has(_last_attack):
		pool.erase(_last_attack)   # não repete o mesmo golpe seguido
	var atk: AttackData = pool[randi() % pool.size()]
	_last_attack = atk
	return atk


func _attacks_for(dir: int) -> Array:
	return weapon.light_chain.filter(func(a): return a != null and a.direction == dir)


## Limite de giro da câmera agora (graus/s; 0 = livre): do começo do golpe até o fim do dano.
func current_turn_cap() -> float:
	if state != State.ATTACKING or current_attack == null:
		return 0.0
	if animation_player.current_animation_position > current_attack.hit_end:
		return 0.0
	return current_attack.turn_cap_deg


func _update_reticle() -> void:
	var show := weapon != null and not is_holstered() and is_directional() and state != State.SWITCHING
	if _reticle == null:
		if not show or direction_reticle_scene == null:
			return
		var layer := CanvasLayer.new()
		layer.name = "DirectionReticleLayer"
		add_child(layer)
		_reticle = direction_reticle_scene.instantiate()
		layer.add_child(_reticle)
	_reticle.visible = show
	if show and _reticle.has_method(&"set_state"):
		var avail := available_directions()
		var aim := aim_result()
		var aimed: int = aim.dir
		var clumsy: bool = aim.clumsy
		if state == State.ATTACKING and current_attack:
			aimed = current_attack.direction   # mostra o golpe em andamento
			clumsy = _clumsy
		elif state == State.CHARGING and _charge_attack:
			aimed = _charge_attack.direction
			clumsy = _pressed_clumsy
		_reticle.set_state(avail, aimed, _cursor, weapon.bar_width_deg(), stab_zone, clumsy)

## `charged` = saiu de uma carga (a estamina já foi gasta aos poucos, não zera). `power` multiplica dano e empurrão.
func _start_attack_data(attack: AttackData, index: int, charged: bool, power: float) -> void:
	if stamina != null and not charged:
		stamina.consume_partial()   # regra: golpe normal só gasta a barra em recarga; barras cheias ficam
	_power = power
	combo_index = index
	current_attack = attack
	var attack_anim := weapon.anim_name(current_attack.animation)
	state = State.ATTACKING
	_buffer_timer = 0.0
	_hit_phase = 0
	_already_hit.clear()
	_hit_reactive_this_swing = false
	_clumsy = _pressed_clumsy and is_directional()
	_pressed_clumsy = false
	_shape.radius = current_attack.hit_radius
	animation_player.play(attack_anim, current_attack.blend_in,
			current_attack.speed * weapon.attack_speed * (clumsy_speed_multiplier if _clumsy else 1.0))
	attack_started.emit(current_attack)

func _update_attack() -> void:
	var t := animation_player.current_animation_position

	if _hit_phase == 0 and t >= current_attack.hit_start:
		_hit_phase = 1
		_last_points = _sample_points()
	if _hit_phase == 1:
		_sweep()
		if t >= current_attack.hit_end:
			_hit_phase = 2

	# Chain: input bufferizado dentro da janela dispara o próximo golpe.
	if _buffer_timer > 0.0 and t >= current_attack.chain_open and t <= current_attack.chain_close \
			and not (_clumsy and clumsy_breaks_combo):
		var next := combo_index + 1
		if next < weapon.light_chain.size():
			_attack_or_charge(next)

func _on_animation_finished(anim_name: StringName) -> void:
	if state == State.RECOIL:
		return   # o timer do recoil encerra
	if state == State.ATTACKING and current_attack and anim_name == weapon.anim_name(current_attack.animation):
		_end_combo()

func _end_combo() -> void:
	var blend_out := current_attack.blend_out if current_attack != null else 0.1
	state = State.IDLE
	combo_index = -1
	current_attack = null
	_power = 1.0
	_hit_phase = 0
	var switching := _pending_weapon != null or _pending_holster  # troca pedida durante o golpe
	if not switching:
		_play_idle(blend_out)
	combo_ended.emit()
	if switching:
		_run_switch()

# ---------------------------------------------------------------- detecção

## Pontos que varrem o golpe: os WeaponHitPoint da cena da arma (ou o ponto do punho).
func _sample_points() -> PackedVector3Array:
	var pts := PackedVector3Array()
	for m in _weapon_hit_markers:
		if is_instance_valid(m):
			pts.append(m.global_position)
	if pts.is_empty():
		pts.append(hit_origin.global_position)
	return pts

## Varre a esfera do ponto anterior ao atual (evita atravessar alvo em golpe rápido).
## Um alvo (HitReceiver) é atingido UMA vez por golpe, pela parte mais próxima da esfera.
func _sweep() -> void:
	var current := _sample_points()
	if _last_points.size() != current.size():
		_last_points = current
	var space := hit_origin.get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _shape
	params.collision_mask = hit_mask
	params.collide_with_areas = true  # HurtboxPart é Area3D
	if owner_body:
		params.exclude = [owner_body.get_rid()]

	for j in current.size():
		var from := _last_points[j]
		var motion := current[j] - from
		for i in range(1, sweep_steps + 1):
			var p := from.lerp(current[j], float(i) / sweep_steps)
			params.transform = Transform3D(Basis(), p)

			# Candidatos deste passo: no máximo 1 por alvo, o mais perto de p.
			var candidates: Dictionary = {}  # key -> {col, dist}
			for r in space.intersect_shape(params, 16):
				var col := r.collider as Node
				if col == null:
					continue
				var key := _target_key(col)
				if key == 0 or _already_hit.has(key):
					continue
				var dist := _distance_to_shape(col, r.shape, p)
				if not candidates.has(key) or dist < candidates[key].dist:
					candidates[key] = {"col": col, "dist": dist}

			for key in candidates:
				_already_hit[key] = true
				_apply_hit(candidates[key].col, p, motion)
				if state != State.ATTACKING:
					return   # ricocheteou: o golpe acabou aqui
	_last_points = current

## Identifica "quem" foi atingido: o HitReceiver (se houver) ou o próprio collider.
## Retorna 0 para colliders que devem ser ignorados (corpo inteiro de um alvo que já tem hurtboxes por osso).
func _target_key(col: Node) -> int:
	# Ragdoll: um acerto por corpo e por golpe (vale o osso mais perto). Vivo = ignorado.
	if col is PhysicalBone3D:
		var pb := col as PhysicalBone3D
		return pb.get_parent().get_instance_id() if pb.is_simulating_physics() else 0
	var receiver := HitReceiver.find_for(col)
	if receiver:
		if not (col is HurtboxPart) and receiver.has_meta(&"has_hurtboxes"):
			return 0
		return receiver.get_instance_id()
	return col.get_instance_id()

func _distance_to_shape(col: Node, shape_index: int, p: Vector3) -> float:
	var co := col as CollisionObject3D
	if co == null:
		return 0.0
	var cs := co.shape_owner_get_owner(co.shape_find_owner(shape_index)) as Node3D
	if cs:
		return cs.global_position.distance_to(p)
	return co.global_position.distance_to(p)

# ---------------------------------------------------------------- ângulo + dano

func _apply_hit(col: Node, sample_pos: Vector3, motion: Vector3) -> void:
	var atk := current_attack
	var cam_basis := camera.global_transform.basis

	# 1) Direção real do golpe: o que a animação "quer" + o que a mão realmente fez.
	var swing := (cam_basis * atk.get_swing_direction()).normalized()
	var dir := swing
	if motion.length() > 0.001:
		dir = swing.lerp(motion.normalized(), atk.motion_influence).normalized()

	# 2) Ponto e normal da superfície (raycast curto na direção do golpe).
	var point := sample_pos
	var normal := -dir
	var ray := PhysicsRayQueryParameters3D.create(
			sample_pos - dir * 0.5, sample_pos + dir * (atk.hit_radius + 0.5), hit_mask)
	ray.collide_with_areas = true  # HurtboxPart é Area3D
	if owner_body:
		ray.exclude = [owner_body.get_rid()]
	var res := hit_origin.get_world_3d().direct_space_state.intersect_ray(ray)
	if not res.is_empty() and res.collider == col:
		point = res.position
		normal = res.normal

	# 3) Raspão: golpe perpendicular à normal perde força.
	var facing := clampf(dir.dot(-normal), 0.0, 1.0)
	var angle_factor := lerpf(atk.glancing_multiplier, 1.0, facing)

	# 4) Monta o HitData.
	var hit := HitData.new()
	hit.attacker = owner_body
	hit.attack = atk
	hit.collider = col
	hit.direction = dir
	hit.point = point
	hit.normal = normal
	hit.angle_factor = angle_factor
	hit.damage = atk.damage * weapon.damage_multiplier * angle_factor * _power * outgoing_damage_multiplier \
			* (clumsy_damage_multiplier if _clumsy else 1.0)
	hit.knockback = (dir * atk.knockback_force + Vector3.UP * atk.launch_force) \
			* weapon.knockback_multiplier * angle_factor * _power
	hit.stagger_time = atk.stagger_time
	hit.camera_kick = Vector2(atk.camera_kick.x, atk.camera_kick.y * signf(atk.get_swing_direction().x))
	hit.power = _power

	# 5) Entrega ao alvo e dá feedback só se ele reagiu (parede não congela o jogo).
	hit.reactive = HitReceiver.deliver(col, hit)
	if hit.reactive:
		_hit_reactive_this_swing = true
		_hitstop(atk.hitstop)
	hit_landed.emit(hit)
	if hit.deflected and state == State.ATTACKING:
		_recoil(point, normal, 0.0, false)   # armadura/guarda: a arma volta, sem atordoar
	elif not hit.reactive and _should_recoil(col, normal):
		_recoil(point, normal)


# ---------------------------------------------------------------- recoil (parede)

func _owner_stunned() -> bool:
	return owner_body != null and owner_body.has_method(&"is_stunned") and owner_body.is_stunned()


## Bateu em cenário parado (não em alvo, nem no chão), antes de acertar alguém neste golpe.
func _should_recoil(col: Node, normal: Vector3) -> bool:
	if state != State.ATTACKING or current_attack == null or not current_attack.recoil_on_wall:
		return false
	if _hit_reactive_this_swing or normal.y > recoil_floor_normal_y:
		return false
	return is_world_geometry(col)


## Cenário: corpo estático (paredes, CSG, GridMap), sem HitReceiver.
static func is_world_geometry(col: Node) -> bool:
	if col == null or HitReceiver.find_for(col) != null:
		return false
	return col is StaticBody3D or col is CSGShape3D or col is GridMap   # portas e pontes (AnimatableBody3D) contam


## A arma volta para trás, faísca, e o dono fica atordoado (StunFX).
## `stun_time` < 0 = recoil_stun_time do golpe; 0 = só volta, sem stun. `fx` = faísca + som aqui.
func _recoil(point: Vector3, normal: Vector3, stun_time := -1.0, fx := true) -> void:
	var atk := current_attack
	state = State.RECOIL
	_hit_phase = 2
	_buffer_timer = 0.0
	_recoil_timer = recoil_rewind_time
	var anim := weapon.anim_name(atk.animation)
	if animation_player.current_animation == anim:
		animation_player.play(anim, -1, -recoil_rewind_speed)
	if fx:
		StunFX.impact(self, point, normal, recoil_sounds if not recoil_sounds.is_empty() else [], recoil_volume_db)
	_hitstop(atk.hitstop)
	recoiled.emit(point, normal)
	var t := atk.recoil_stun_time if stun_time < 0.0 else stun_time
	if t > 0.0:
		StunFX.stun(owner_body, t)


## Cancela golpe/carga em andamento (ex.: o dono foi atordoado). O recoil termina sozinho.
func interrupt() -> void:
	match state:
		State.CHARGING:
			_cancel_charge()
		State.ATTACKING:
			_end_combo()

## Congela o jogo por um instante (impacto). Usado também pelo escudo (parry).
func hitstop(duration: float) -> void:
	_hitstop(duration)


func _hitstop(duration: float) -> void:
	if duration <= 0.0:
		return
	_hitstop_token += 1
	var token := _hitstop_token
	Engine.time_scale = hitstop_time_scale
	# ignore_time_scale = true: o timer conta em tempo real.
	await get_tree().create_timer(duration, true, false, true).timeout
	if token == _hitstop_token:
		Engine.time_scale = 1.0
