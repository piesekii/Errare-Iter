class_name Enemy
extends CharacterBody3D
## Corpo de um inimigo guiado por um cérebro (BTPlayer do LimboAI).
##
## Divisão de responsabilidades:
##   - Enemy (aqui): o CORPO. Sabe andar pelo navmesh, virar, tocar animação, levar golpe, morrer e lembrar
##     o que percebeu. Não decide nada.
##   - BehaviorTree (cérebro): DECIDE, usando as tasks Enemy* (mover, fugir, atacar...).
##   - EnemyData (.tres): os NÚMEROS (velocidades, alcances, golpes, nomes de animação).
## Trocar o cérebro/EnemyData de uma cena = outro inimigo, sem escrever código.
##
## Filhos esperados (achados sozinhos pelo tipo se os campos ficarem vazios):
## CollisionShape3D, NavigationAgent3D, DetectionComponent, HealthComponent, HitReceiver, EnemyAttacker, BTPlayer.

signal died(hit: HitData)
signal staggered(time: float)

enum Point { PLAYER, LAST_KNOWN, SUSPECT, HOME, PATROL }
enum Speed { WALK, RUN, CAUTIOUS }
## UNAWARE: não notou | SUSPICIOUS: está notando (barra enchendo) | DETECTED: vendo/ouvindo o alvo
## SEARCHING: já detectou mas perdeu o alvo de vista (vai ao último lugar conhecido).
enum Awareness { UNAWARE, SUSPICIOUS, DETECTED, SEARCHING }

@export var data: EnemyData
@export var animation_player: AnimationPlayer
@export var detection: DetectionComponent
@export var health: HealthComponent
@export var nav: NavigationAgent3D
@export var brain: BTPlayer
## Vazio = procura um RagdollComponent entre os filhos.
@export var ragdoll: RagdollComponent
@export var attacker: EnemyAttacker
## Pontos de patrulha opcionais (Marker3D no nível). Vazio = anda aleatório em volta do ponto inicial.
@export var patrol_markers: Array[Node3D] = []

var target: Player
var home_position: Vector3
var last_known_position: Vector3
var has_last_known := false
var suspect_position: Vector3
var has_suspect := false
var patrol_position: Vector3
var has_patrol_point := false
var _hurt_player: AudioStreamPlayer3D
var _critical_player: AudioStreamPlayer3D
var _last_index := {}   # lista de sons -> último índice sorteado
var stagger: float = 0.0
## Tempo restante de stun (StunFX): o próximo golpe do player vira riposte.
var stun_left: float = 0.0
var is_dead := false

var _knock := Vector3.ZERO
var _intent := Vector3.ZERO          # velocidade desejada (preenchida pelas tasks a cada tick)
var _intent_speed_kind: Speed = Speed.WALK
var _repath_t := 0.0
var _last_path_target := Vector3.INF
var _patrol_index := 0
var _prev_awareness := 0.0
var _warned_no_nav := false
var _anim_lock := false
var _turn_vel := 0.0             # velocidade angular atual (rad/s, com sinal)
var _face_yaw := 0.0             # para onde alguém pediu para olhar (rad)
var _face_speed_deg := -1.0      # velocidade máxima pedida (-1 = EnemyData)
var _has_face_request := false


func _ready() -> void:
	if data == null:
		data = EnemyData.new()
		push_warning("Enemy '%s' sem EnemyData: usando valores padrão." % name)
	if ragdoll == null:
		for c in get_children():
			if c is RagdollComponent:
				ragdoll = c
				break
	if animation_player == null:
		animation_player = _first(self, "AnimationPlayer") as AnimationPlayer
	if detection == null:
		detection = _first(self, "DetectionComponent") as DetectionComponent
	if health == null:
		health = _first(self, "HealthComponent") as HealthComponent
	if nav == null:
		nav = _first(self, "NavigationAgent3D") as NavigationAgent3D
	if brain == null:
		brain = _first(self, "BTPlayer") as BTPlayer
	if attacker == null:
		attacker = _first(self, "EnemyAttacker") as EnemyAttacker
	home_position = global_position
	add_to_group(&"grass_trampler")   # amassa a grama (GrassField)
	if nav != null:
		nav.path_desired_distance = 0.4
		nav.target_desired_distance = 0.4
	if brain != null:
		brain.agent_node = brain.get_path_to(self)
	if detection != null:
		detection.spotted.connect(_on_spotted)
	if health != null:
		health.died.connect(_on_died)
	_hurt_player = AudioStreamPlayer3D.new()
	_hurt_player.name = "HurtSound"
	add_child(_hurt_player)
	_critical_player = AudioStreamPlayer3D.new()   # separado: toca junto com o hurt
	_critical_player.name = "CriticalSound"
	add_child(_critical_player)
	var receiver := HitReceiver.find_for(self)
	if receiver:
		receiver.add_guard(_riposte_guard)


func _first(root: Node, type_name: String) -> Node:
	for n in root.find_children("*", type_name, true, false):
		return n
	return null


# ---------------------------------------------------------------- percepção

func get_target() -> Player:
	if target == null or not is_instance_valid(target):
		target = get_tree().get_first_node_in_group("Player") as Player
		if detection != null:
			detection.target = target
	return target


func awareness_state() -> Awareness:
	if detection == null:
		return Awareness.UNAWARE
	if detection.detected:
		return Awareness.DETECTED if detection.time_since_seen < 0.35 else Awareness.SEARCHING
	return Awareness.SUSPICIOUS if detection.awareness > 0.02 else Awareness.UNAWARE


func _update_perception() -> void:
	var t := get_target()
	if t == null or detection == null:
		return
	if detection.detected and detection.time_since_seen < 0.35:
		last_known_position = t.global_position
		has_last_known = true
	if not detection.detected:
		if detection.awareness > _prev_awareness + 0.0001:
			suspect_position = t.global_position   # onde percebeu algo
			has_suspect = true
		elif detection.awareness <= 0.02:
			has_suspect = false
	_prev_awareness = detection.awareness


func _on_spotted() -> void:
	has_suspect = false


# ---------------------------------------------------------------- pontos de interesse

func has_point(kind: Point) -> bool:
	match kind:
		Point.PLAYER: return get_target() != null
		Point.LAST_KNOWN: return has_last_known
		Point.SUSPECT: return has_suspect
		Point.PATROL: return has_patrol_point
	return true


func get_point(kind: Point) -> Vector3:
	match kind:
		Point.PLAYER: return get_target().global_position if get_target() != null else global_position
		Point.LAST_KNOWN: return last_known_position
		Point.SUSPECT: return suspect_position
		Point.HOME: return home_position
		Point.PATROL: return patrol_position
	return global_position


func flat_distance_to(p: Vector3) -> float:
	return Vector2(global_position.x - p.x, global_position.z - p.z).length()


func distance_to_target() -> float:
	var t := get_target()
	return flat_distance_to(t.global_position) if t != null else INF


func health_ratio() -> float:
	if health == null or health.max_health <= 0.0:
		return 1.0
	return health.health / health.max_health


## Escolhe o próximo ponto de patrulha (marcadores se houver, senão aleatório no navmesh perto de casa).
func pick_patrol_point(radius: float = -1.0) -> bool:
	if not patrol_markers.is_empty():
		_patrol_index = (_patrol_index + 1) % patrol_markers.size()
		patrol_position = patrol_markers[_patrol_index].global_position
		has_patrol_point = true
		return true
	var r := radius if radius > 0.0 else data.patrol_radius
	for i in 6:
		var angle := randf() * TAU
		var p := home_position + Vector3(cos(angle), 0.0, sin(angle)) * randf_range(r * 0.3, r)
		p = _snap_to_nav(p)
		if p.distance_to(global_position) > 1.5:
			patrol_position = p
			has_patrol_point = true
			return true
	return false


func _snap_to_nav(p: Vector3) -> Vector3:
	if nav == null:
		return p
	var map := nav.get_navigation_map()
	if not _nav_ready(map):
		return p
	return NavigationServer3D.map_get_closest_point(map, p)


# ---------------------------------------------------------------- movimento (as tasks só PEDEM)

func speed_of(kind: Speed) -> float:
	match kind:
		Speed.RUN: return data.run_speed
		Speed.CAUTIOUS: return data.cautious_speed
	return data.walk_speed


## Pede para andar até `dest` neste frame. Devolve false se não há caminho.
func move_to(dest: Vector3, kind: Speed, delta: float) -> bool:
	if is_dead or stagger > 0.0 or is_attacking():
		return true
	var dir := _direction_to(dest, delta)
	if dir == Vector3.ZERO:
		return nav == null or nav.is_target_reachable() or not _has_navmesh()
	_intent = dir * speed_of(kind)
	_intent_speed_kind = kind
	return true


## O mapa só responde depois da primeira sincronização (1º frame físico); antes disso a consulta dá erro.
func _nav_ready(map: RID) -> bool:
	return NavigationServer3D.map_get_iteration_id(map) != 0 and not NavigationServer3D.map_get_regions(map).is_empty()


func _has_navmesh() -> bool:
	return nav != null and _nav_ready(nav.get_navigation_map())


func _direction_to(dest: Vector3, delta: float) -> Vector3:
	var next := dest
	if nav != null and _has_navmesh():
		_repath_t -= delta
		if _repath_t <= 0.0 or _last_path_target.distance_to(dest) > 1.0:
			nav.target_position = dest
			_last_path_target = dest
			_repath_t = data.repath_interval
		if nav.is_navigation_finished():
			return Vector3.ZERO
		next = nav.get_next_path_position()
	elif not data.straight_line_fallback:
		return Vector3.ZERO
	elif not _warned_no_nav:
		_warned_no_nav = true
		push_warning("Enemy '%s': nível sem NavigationRegion3D; andando em linha reta (EnemyData.straight_line_fallback)." % name)
	var d := next - global_position
	d.y = 0.0
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.ZERO


## PEDE para girar o corpo em direção a um ponto. Devolve o ângulo restante (graus).
## O giro em si acontece uma vez por frame em _apply_turn (com aceleração). Se várias coisas pedirem
## no mesmo frame, vale o último pedido; pedidos das tasks/ataque têm prioridade sobre "olhar para onde anda".
func face_toward(p: Vector3, _delta: float, turn_speed_deg: float = -1.0) -> float:
	var to := p - global_position
	to.y = 0.0
	if to.length_squared() < 0.0001:
		return 0.0
	_face_yaw = atan2(-to.x, -to.z)   # frente = -Z
	_face_speed_deg = turn_speed_deg
	_has_face_request = true
	return absf(rad_to_deg(angle_difference(rotation.y, _face_yaw)))


## Gira em direção ao pedido do frame, acelerando e freando (EnemyData.turn_acceleration_deg).
## Sem pedido, o giro em andamento freia e para no último alvo pedido (sem passar do ponto).
func _apply_turn(delta: float) -> void:
	var accel := deg_to_rad(data.turn_acceleration_deg)
	if is_dead:
		_has_face_request = false
		_turn_vel = 0.0
		return
	var max_speed := deg_to_rad(_face_speed_deg if _face_speed_deg > 0.0 else data.turn_speed_deg)
	if not _has_face_request:
		if is_zero_approx(_turn_vel) or accel <= 0.0:
			_turn_vel = 0.0
			return
		max_speed = absf(_turn_vel)   # sem pedido: não acelera mais, só freia até o último alvo
	_has_face_request = false
	var diff := angle_difference(rotation.y, _face_yaw)
	if accel <= 0.0:
		_turn_vel = 0.0
		var step := max_speed * delta
		rotation.y += clampf(diff, -step, step)
		return
	# Velocidade com que ainda dá para frear a tempo de parar no alvo: v = sqrt(2·a·ângulo).
	var desired := signf(diff) * minf(max_speed, sqrt(2.0 * accel * absf(diff)))
	_turn_vel = move_toward(_turn_vel, desired, accel * delta)
	var turn := _turn_vel * delta
	if signf(turn) == signf(diff) and absf(turn) >= absf(diff):
		rotation.y = _face_yaw   # chegou: não passa do ponto
		_turn_vel = 0.0
	else:
		rotation.y = wrapf(rotation.y + turn, -PI, PI)


## Ponto longe de `threat`, alcançável: usado para fugir. Vector3.INF se está encurralado.
func find_flee_point(threat: Vector3, step: float = 6.0) -> Vector3:
	var away := global_position - threat
	away.y = 0.0
	away = away.normalized() if away.length_squared() > 0.0001 else Vector3.FORWARD
	var best := Vector3.INF
	var best_score := flat_distance_to(threat) + 0.75   # precisa melhorar ao menos isso
	for i in 9:
		var ang := deg_to_rad((i - 4) * 30.0)
		var dir := away.rotated(Vector3.UP, ang)
		var p := _snap_to_nav(global_position + dir * step)
		var d := Vector2(p.x - threat.x, p.z - threat.z).length()
		var moved := Vector2(p.x - global_position.x, p.z - global_position.z).length()
		if moved < 1.0:
			continue
		if d > best_score:
			best_score = d
			best = p
	return best


func stop() -> void:
	_intent = Vector3.ZERO


# ---------------------------------------------------------------- combate

func is_attacking() -> bool:
	return attacker != null and attacker.is_busy()


func is_staggered() -> bool:
	return stagger > 0.0


## Chamado pelo HitReceiver.
## Durante um golpe, o EnemyAttackData decide: hyper_armor = não é empurrado;
## uninterruptible = não cambaleia (o golpe continua até o fim).
func apply_knockback(vel: Vector3, stagger_time: float) -> void:
	if is_dead:
		return
	var atk: EnemyAttackData = attacker.current if attacker != null else null
	if atk == null or not atk.hyper_armor:
		_knock = Vector3(vel.x, 0.0, vel.z)
		velocity.y = maxf(vel.y, velocity.y)
	if atk != null and atk.uninterruptible:
		return
	var st := stagger_time * data.stagger_multiplier
	if st > 0.0:
		stagger = maxf(stagger, st)
		if attacker != null:
			attacker.cancel()
		_play(data.anim_hit, true)
		staggered.emit(st)


## Golpe aparado (parry do escudo): interrompe o ataque mesmo com hyper armor/uninterruptible e cambaleia.
func parried(stagger_time: float) -> void:
	stun(stagger_time)


## Atordoado (efeito padrão: parry, arma batendo na parede...). Interrompe qualquer golpe,
## não anda nem ataca, e mostra estrelinhas sobre a cabeça.
func stun(time: float) -> void:
	if is_dead or time <= 0.0:
		return
	if attacker != null:
		attacker.cancel()
	var st := time * data.stagger_multiplier
	stagger = maxf(stagger, st)
	stun_left = maxf(stun_left, st)
	var anim := data.anim_stunned
	if anim == &"":
		anim = data.anim_parried if data.anim_parried != &"" else data.anim_hit
	_play(anim, true)
	StunFX.stars(self, stagger, data.stun_stars_height)
	staggered.emit(st)


## Riposte: o primeiro golpe do player num inimigo atordoado é crítico (EnemyData.riposte_multiplier).
func _riposte_guard(hit: HitData) -> void:
	if stun_left <= 0.0 or is_dead or hit.blocked or not (hit.attacker is Player):
		return
	hit.damage *= data.riposte_multiplier
	hit.critical = true
	hit.riposte = true
	stun_left = 0.0   # um riposte por stun
	if GlobalInventory.inventory:
		GlobalInventory.inventory.notify("Riposte em %s!" % data.get_display_name(), "", 0.0, &"parried")


## Empurrão do escudo do player: drena a guarda (EnemyGuard), se houver.
func shoved() -> void:
	for c in get_children():
		if c is EnemyGuard:
			c.shoved()


## O golpe atual pode ser aparado?
func can_be_parried() -> bool:
	return attacker != null and attacker.current != null and attacker.current.parryable


## Chamado pelo HitReceiver depois do HealthComponent (hit.killed já está certo).
func take_hit(hit: HitData) -> void:
	if hit.killed or not is_dead:
		_play_random(_hurt_player, data.hurt_sounds, data.hurt_volume_db)
		if hit.critical:
			_play_random(_critical_player, data.critical_hurt_sounds, data.critical_volume_db)
	if is_dead:
		return
	if detection != null and not hit.killed:
		detection.alert()   # levou golpe: sabe onde o player está
		if hit.attacker != null:
			last_known_position = hit.attacker.global_position
			has_last_known = true


## Sorteia um som da lista (sem repetir o anterior) e toca no corpo do inimigo.
func _play_random(player: AudioStreamPlayer3D, list: Array[AudioStream], volume_db: float) -> void:
	if list.is_empty() or player == null:
		return
	var key := list.hash()
	var i := randi() % list.size()
	if list.size() > 1 and i == int(_last_index.get(key, -1)):
		i = (i + 1 + randi() % (list.size() - 1)) % list.size()
	_last_index[key] = i
	player.stream = list[i]
	player.volume_db = volume_db
	player.pitch_scale = randf_range(1.0 - data.hurt_pitch_variation, 1.0 + data.hurt_pitch_variation)
	player.play()


func _on_died(hit: HitData) -> void:
	die(hit)


func die(hit: HitData = null) -> void:
	if is_dead:
		return
	is_dead = true
	if brain != null:
		brain.active = false
	if attacker != null:
		attacker.cancel()
	_intent = Vector3.ZERO
	for p in find_children("*", "HurtboxPart", true, false):
		(p as Area3D).collision_layer = 0
	collision_layer = 0
	# Ragdoll (se marcado e montado); senão, animação de morte de sempre.
	var ragdolled := ragdoll != null and ragdoll.enabled and ragdoll.start(hit)
	if not ragdolled:
		_play(data.anim_death, true)
	died.emit(hit)
	if ragdolled:
		if ragdoll.corpse_time > 0.0:   # <= 0: o corpo fica para sempre
			get_tree().create_timer(ragdoll.corpse_time).timeout.connect(queue_free)
	elif data.corpse_time <= 0.0:
		queue_free()
	else:
		get_tree().create_timer(data.corpse_time).timeout.connect(queue_free)


# ---------------------------------------------------------------- animação

func _play(anim: StringName, lock: bool = false) -> void:
	_anim_lock = lock
	if animation_player == null or anim == &"" or not animation_player.has_animation(anim):
		return
	if animation_player.current_animation != anim or not animation_player.is_playing():
		animation_player.play(anim, 0.15)


func _update_locomotion_animation() -> void:
	if is_dead or is_attacking():
		return
	if stagger > 0.0:
		return
	var moving := Vector2(velocity.x, velocity.z).length() > 0.15
	var anim := data.anim_idle
	if moving:
		anim = data.anim_run if _intent_speed_kind == Speed.RUN else data.anim_walk
	_play(anim)


# ---------------------------------------------------------------- loop

func _physics_process(delta: float) -> void:
	_update_perception()
	_publish_blackboard()

	stagger = maxf(stagger - delta, 0.0)
	stun_left = maxf(stun_left - delta, 0.0)
	_knock = _knock.move_toward(Vector3.ZERO, data.knockback_friction * delta)

	var want := _intent
	if is_dead or stagger > 0.0 or is_attacking():
		want = Vector3.ZERO
	var flat := Vector3(velocity.x, 0.0, velocity.z).move_toward(want, data.acceleration * delta)
	velocity.x = flat.x + _knock.x
	velocity.z = flat.z + _knock.z
	if not is_on_floor():
		velocity.y -= data.gravity * delta
	# Vira para onde está andando (se uma task não pediu para olhar outro lugar).
	if want.length_squared() > 0.01 and not is_attacking() and not _has_face_request:
		face_toward(global_position + want, delta)
	_apply_turn(delta)
	_intent = Vector3.ZERO   # as tasks pedem de novo no próximo tick
	move_and_slide()
	_update_locomotion_animation()


## Espelha o estado no Blackboard, para usar as tasks prontas do LimboAI (BTCheckVar...) se quiser.
func _publish_blackboard() -> void:
	if brain == null or brain.blackboard == null:
		return
	var bb := brain.blackboard
	bb.set_var(&"awareness", int(awareness_state()))
	bb.set_var(&"distance_to_target", distance_to_target())
	bb.set_var(&"health_ratio", health_ratio())
	bb.set_var(&"staggered", stagger > 0.0)
	bb.set_var(&"attacking", is_attacking())
