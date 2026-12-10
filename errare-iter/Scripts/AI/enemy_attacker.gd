class_name EnemyAttacker
extends Node
## Executa os golpes do inimigo: toca a animação, abre a janela de dano e entrega o HitData.
## Quem DECIDE atacar é o cérebro (task EnemyAttack); aqui só se executa. Filho do Enemy.
##
## O dano vem da ARMA: as formas (CollisionShape3D) dos WeaponHitbox na cena do inimigo
## (ex.: arma instanciada dentro de BA_hand_r). Durante a janela de dano cada forma é varrida
## do frame anterior ao atual, como o MeleeController faz com os WeaponHitPoint do jogador.
## Sem WeaponHitbox o golpe NÃO causa dano (aviso no Output).
## EnemyAttackData.hitbox_groups escolhe quais WeaponHitbox (pelo "group") o golpe usa; vazio = todas.

signal started(attack: EnemyAttackData)
signal hit_landed(hit: HitData)
signal finished(attack: EnemyAttackData, completed: bool)

var enemy: Enemy
var current: EnemyAttackData
## Posições intermediárias testadas entre um frame e outro (mais = mais preciso em golpe rápido).
@export_range(1, 8) var sweep_steps: int = 3
var _t := 0.0
var _length := 0.0
var _hit_done := false
var _already_hit: Dictionary = {}   # id do alvo (HitReceiver) -> true; um acerto por golpe
var _shapes: Array[CollisionShape3D] = []
var _last_xforms: Dictionary = {}    # CollisionShape3D -> Transform3D do frame anterior
var _warned_no_hitbox := false
var _warned_scale: Dictionary = {}
var _scaled_shapes: Dictionary = {}  # CollisionShape3D -> {src, k, shape}: cópia já escalada
var _ready_at: Dictionary = {}   # EnemyAttackData -> tempo (segundos) em que volta a ficar disponível
var _clock := 0.0


func _ready() -> void:
	enemy = get_parent() as Enemy


func is_busy() -> bool:
	return current != null


## Golpes que servem agora: distância dentro do alcance e fora do cooldown.
func usable_attacks(distance: float) -> Array[EnemyAttackData]:
	var out: Array[EnemyAttackData] = []
	if enemy == null or enemy.data == null:
		return out
	for a in enemy.data.attacks:
		if a != null and distance >= a.min_range and distance <= a.max_range \
				and _clock >= float(_ready_at.get(a, 0.0)):
			out.append(a)
	return out


## Sorteia um golpe possível pelo peso. null se nenhum serve.
func pick_attack(distance: float) -> EnemyAttackData:
	var list := usable_attacks(distance)
	if list.is_empty():
		return null
	var total := 0.0
	for a in list:
		total += maxf(a.weight, 0.0)
	if total <= 0.0:
		return list[0]
	var r := randf() * total
	for a in list:
		r -= maxf(a.weight, 0.0)
		if r <= 0.0:
			return a
	return list[-1]


func begin(attack: EnemyAttackData) -> bool:
	if attack == null or current != null or enemy == null:
		return false
	current = attack
	_t = 0.0
	_hit_done = false
	_already_hit.clear()
	_last_xforms.clear()
	_collect_shapes()
	_length = attack.duration
	var player := enemy.animation_player
	if player != null and attack.animation != &"" and player.has_animation(attack.animation):
		if _length <= 0.0:
			_length = player.get_animation(attack.animation).length / maxf(attack.animation_speed, 0.01)
		player.play(attack.animation, 0.1, attack.animation_speed)
	if _length <= 0.0:
		_length = attack.fallback_duration
	_ready_at[attack] = _clock + _length + attack.cooldown
	started.emit(attack)
	return true


func cancel() -> void:
	if current == null:
		return
	var a := current
	current = null
	finished.emit(a, false)


func _physics_process(delta: float) -> void:
	_clock += delta
	if current == null:
		return
	_t += delta
	var anim_t := _t * current.animation_speed   # tempo "dentro da animação"
	# Mira acompanha o alvo só no começo do golpe.
	if anim_t <= current.track_until and enemy.target != null:
		enemy.face_toward(enemy.target.global_position, delta, current.turn_speed_deg)
	if anim_t >= current.hit_start and anim_t <= current.hit_end:
		_sweep()
	if _t >= _length:
		var a := current
		current = null
		finished.emit(a, true)


## A arma bateu em cenário (não no chão): cancela o golpe, faísca e atordoa o inimigo.
func _try_recoil(space: PhysicsDirectSpaceState3D, q: PhysicsShapeQueryParameters3D) -> bool:
	var info := space.get_rest_info(q)
	if info.is_empty():
		return false
	var normal: Vector3 = info.normal
	if normal.y > 0.7:
		return false   # chão
	var stun_time := current.recoil_stun_time
	StunFX.impact(enemy, info.point, normal)
	StunFX.stun(enemy, stun_time)   # Enemy.stun cancela o golpe
	return true


## Formas de acerto: CollisionShape3D ativas dentro dos WeaponHitbox do inimigo.
## Refeito a cada golpe, então trocar a arma em jogo funciona.
func _collect_shapes() -> void:
	_shapes.clear()
	var groups: Array[StringName] = current.hitbox_groups if current != null else []
	for n in enemy.find_children("*", "Area3D", true, false):
		if not (n is WeaponHitbox or String(n.name).begins_with("weapon_hitbox")):
			continue
		if not groups.is_empty():
			var g: StringName = n.group if n is WeaponHitbox else &""
			if not groups.has(g):
				continue
		for c in n.find_children("*", "CollisionShape3D", true, false):
			var cs := c as CollisionShape3D
			if cs.shape != null and not cs.disabled:
				_shapes.append(cs)
	if _shapes.is_empty() and not _warned_no_hitbox:
		_warned_no_hitbox = true
		push_warning("Inimigo '%s': nenhum WeaponHitbox com CollisionShape3D%s; os golpes não vão causar dano." % [
				enemy.name, (" no(s) grupo(s) %s" % [groups]) if not groups.is_empty() else ""])


## Transform sem escala (consultas de física ignoram escala; ela vai para a forma em _query_shape).
func _clean_xform(cs: CollisionShape3D) -> Transform3D:
	return cs.global_transform.orthonormalized()


## Forma usada na consulta: a do CollisionShape3D multiplicada pela escala global.
## Cópia em cache; refeita se a escala ou a forma mudar. Escala desigual usa a média (com aviso).
func _query_shape(cs: CollisionShape3D) -> Shape3D:
	var s := cs.global_transform.basis.get_scale()
	var k := (s.x + s.y + s.z) / 3.0
	if absf(k - 1.0) < 0.001:
		return cs.shape
	if not _warned_scale.has(cs) and maxf(s.x, maxf(s.y, s.z)) - minf(s.x, minf(s.y, s.z)) > 0.01 * k:
		_warned_scale[cs] = true
		push_warning("Inimigo '%s': a forma '%s' tem escala desigual %s; usando a média %.3f." % [enemy.name, cs.name, s, k])
	var cached: Dictionary = _scaled_shapes.get(cs, {})
	if cached.get("src") == cs.shape and absf(float(cached.get("k", 0.0)) - k) < 0.0001:
		return cached.shape
	var scaled := _scale_shape(cs.shape, k)
	_scaled_shapes[cs] = {src = cs.shape, k = k, shape = scaled}
	return scaled


func _scale_shape(shape: Shape3D, k: float) -> Shape3D:
	if shape is SphereShape3D:
		var sp := shape.duplicate() as SphereShape3D
		sp.radius *= k
		return sp
	if shape is CapsuleShape3D:
		var cap := shape.duplicate() as CapsuleShape3D
		cap.radius *= k
		cap.height *= k
		return cap
	if shape is CylinderShape3D:
		var cyl := shape.duplicate() as CylinderShape3D
		cyl.radius *= k
		cyl.height *= k
		return cyl
	if shape is BoxShape3D:
		var box := shape.duplicate() as BoxShape3D
		box.size *= k
		return box
	if shape is ConvexPolygonShape3D:
		var cvx := shape.duplicate() as ConvexPolygonShape3D
		var pts := cvx.points
		for i in pts.size():
			pts[i] *= k
		cvx.points = pts
		return cvx
	push_warning("Inimigo '%s': forma do tipo %s não suporta escala no acerto." % [enemy.name, shape.get_class()])
	return shape

## Varre cada forma da arma do transform anterior ao atual.
## Um alvo (HitReceiver) é atingido UMA vez por golpe.
func _sweep() -> void:
	if _shapes.is_empty():
		return
	var a := current
	var forward := -enemy.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var space := enemy.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = a.hit_mask
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.exclude = [enemy.get_rid()]

	for cs in _shapes:
		if not is_instance_valid(cs) or cs.disabled:
			continue
		var to := _clean_xform(cs)
		var from: Transform3D = _last_xforms.get(cs, to)
		_last_xforms[cs] = to
		q.shape = _query_shape(cs)
		var steps := sweep_steps if from != to else 1
		for i in range(1, steps + 1):
			var xf := from.interpolate_with(to, float(i) / steps)
			q.transform = xf
			for r in space.intersect_shape(q, 16):
				var collider := r.collider as Node
				if collider == null:
					continue
				var receiver := HitReceiver.find_for(collider)
				if receiver == null and a.recoil_on_wall and not _hit_done and MeleeController.is_world_geometry(collider):
					if _try_recoil(space, q):
						return
					continue
				if receiver == null or receiver.get_parent() == enemy or receiver.get_parent() is Enemy:
					continue   # sem fogo amigo (e ignora a própria hurtbox)
				var key := receiver.get_instance_id()
				if _already_hit.has(key):
					continue
				_already_hit[key] = true
				_hit_done = true
				var dir: Vector3 = (collider as Node3D).global_position - enemy.global_position
				dir.y = 0.0
				dir = dir.normalized() if dir.length_squared() > 0.0001 else forward
				var hit := HitData.new()
				hit.attacker = enemy
				hit.attack = a.to_attack_data()
				hit.collider = collider
				hit.damage = a.damage * enemy.data.damage_multiplier
				hit.knockback = dir * a.knockback_force + Vector3.UP * a.launch_force
				hit.stagger_time = a.stagger_time
				hit.direction = dir
				hit.point = xf.origin
				hit.normal = -dir
				hit.reactive = true
				if HitReceiver.deliver(collider, hit):
					hit_landed.emit(hit)
