class_name ThrownProjectile
extends Node
## Voo e impacto de um objeto arremessado (criado pelo OffHandThrowAction, como filho do objeto).
##   • STICK / SHATTER: voo controlado (gravidade própria + raycast a cada frame, não atravessa nada).
##     STICK crava no que bater (segue o osso/objeto atingido) e vira pegável; SHATTER quebra e
##     causa dano em área.
##   • EXPLODE: o objeto quica com a física normal e explode quando o pavio acaba.
## Inimigo morre com uma adaga cravada: ela solta e cai no chão.

## Camada de interação (InteractableComponent): o objeto cravado continua pegável.
const INTERACT_LAYER := 2
## Segurança: some se voar mais que isso sem bater em nada (s).
const MAX_FLIGHT_TIME := 12.0

var action: OffHandThrowAction
var thrower: CollisionObject3D
var hit_mask: int = 1
var damage_multiplier: float = 1.0
## Para emitir hit_landed (sons, tremor e efeitos de itens como roubo de vida).
var melee: MeleeController
var fuse_left: float = -1.0
var velocity: Vector3 = Vector3.ZERO

var _body: Node3D
var _flying := false
var _flight_time := 0.0
var _spin := Vector3.ZERO
var _base_basis := Basis.IDENTITY
var _saved_layer := 0
var _saved_mask := 0


var _exclude: Array[RID] = []


func _ready() -> void:
	_body = get_parent() as Node3D


## RIDs de todos os colisores de `root` (corpo, áreas de interação, hurtboxes...): o arremesso e a
## mira ignoram tudo do próprio jogador.
static func collect_rids(root: Node) -> Array[RID]:
	var out: Array[RID] = []
	if root == null:
		return out
	if root is CollisionObject3D:
		out.append((root as CollisionObject3D).get_rid())
	for n in root.find_children("*", "CollisionObject3D", true, false):
		out.append((n as CollisionObject3D).get_rid())
	return out


func launch(vel: Vector3) -> void:
	_body = get_parent() as Node3D
	velocity = vel
	_base_basis = _body.global_transform.basis.orthonormalized()
	_exclude = collect_rids(thrower)
	if _body is CollisionObject3D:
		_exclude.append((_body as CollisionObject3D).get_rid())
	if _body is CollisionObject3D:
		_saved_layer = (_body as CollisionObject3D).collision_layer
		_saved_mask = (_body as CollisionObject3D).collision_mask
	if _body is PickableBody:
		(_body as PickableBody).picked_up.connect(_on_picked_up)
	var rb := _body as RigidBody3D
	if action.impact == OffHandThrowAction.Impact.EXPLODE and rb != null:
		rb.freeze = false
		rb.linear_velocity = vel
		rb.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
		if thrower != null:
			rb.add_collision_exception_with(thrower)
		return
	if rb != null:
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.freeze = true
	_flying = true
	_orient()


func _physics_process(delta: float) -> void:
	if _body == null or not is_instance_valid(_body):
		return
	if action.impact == OffHandThrowAction.Impact.EXPLODE and fuse_left >= 0.0:
		fuse_left -= delta
		if fuse_left <= 0.0:
			explode(_body.global_position)
			_body.queue_free()
			return
	if not _flying:
		return
	_flight_time += delta
	if _flight_time > MAX_FLIGHT_TIME:
		_body.queue_free()
		return
	var from := _body.global_position
	velocity.y -= _gravity() * action.gravity_scale * delta
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, hit_mask)
	q.collide_with_areas = true
	q.hit_from_inside = false
	q.exclude = _exclude
	var res := _body.get_world_3d().direct_space_state.intersect_ray(q)
	if not res.is_empty():
		_impact(res)
		return
	_body.global_position = to
	_spin += action.spin_degrees * delta
	_orient()


func _impact(res: Dictionary) -> void:
	_flying = false
	var col: Node = res.collider
	var point: Vector3 = res.position
	var dir := velocity.normalized()
	match action.impact:
		OffHandThrowAction.Impact.STICK:
			deal_hit(col, point, res.normal, dir, action.damage, action.knockback_force)
			_stick(col, point, dir)
		_:
			explode(point, col)
			_body.queue_free()


## Crava no ponto atingido e passa a seguir quem foi atingido (osso, objeto, parede).
func _stick(col: Node, point: Vector3, dir: Vector3) -> void:
	_body.global_position = point + dir * action.stick_depth   # entra um pouco na superfície
	if col is Node3D and is_instance_valid(col) and not (col as Node).is_queued_for_deletion():
		_body.reparent(col, true)
	if _body is CollisionObject3D:
		# Só a camada de interação: dá para pegar, mas não empurra nem trava quem foi atingido.
		var co := _body as CollisionObject3D
		co.collision_layer = 0
		co.set_collision_layer_value(INTERACT_LAYER, true)
		co.collision_mask = 0
	var receiver := HitReceiver.find_for(col)
	if receiver != null and receiver.health != null and receiver.health.health > 0.0:
		receiver.health.died.connect(_unstick, CONNECT_ONE_SHOT)


## O inimigo morreu: solta e cai no chão (continua pegável).
func _unstick(_hit: HitData = null) -> void:
	if not is_instance_valid(_body):
		return
	var tree := _body.get_tree()
	_body.reparent(tree.current_scene if tree.current_scene != null else tree.root, true)
	_restore_collision()
	if _body is RigidBody3D:
		(_body as RigidBody3D).freeze = false


func _on_picked_up() -> void:
	_flying = false
	_restore_collision()
	queue_free()   # virou um objeto pegável comum


func _restore_collision() -> void:
	if _body is CollisionObject3D:
		(_body as CollisionObject3D).collision_layer = _saved_layer
		(_body as CollisionObject3D).collision_mask = _saved_mask
		if _body.has_node("InteractableComponent"):
			(_body as CollisionObject3D).set_collision_layer_value(INTERACT_LAYER, true)


## Dano em área (poção, granada) com queda pela distância. Atinge cada alvo uma vez só.
## `direct`: o que foi acertado em cheio (leva o dano todo).
func explode(at: Vector3, direct: Node = null) -> void:
	var direct_receiver := HitReceiver.find_for(direct) if direct != null else null
	var world := _body.get_world_3d() if _body != null else null
	if world == null:
		return
	var shape := SphereShape3D.new()
	shape.radius = action.radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), at)
	q.collision_mask = hit_mask | (thrower.collision_layer if thrower != null and action.hurts_thrower else 0)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	if _body is CollisionObject3D:
		q.exclude = [(_body as CollisionObject3D).get_rid()]
	var done := {}
	for r in world.direct_space_state.intersect_shape(q, 64):
		var col: Node = r.collider
		if col == null or not col is Node3D:
			continue
		var receiver := HitReceiver.find_for(col)
		var key: Object = receiver if receiver != null else col
		if done.has(key):
			continue
		done[key] = true
		var is_thrower := thrower != null and (col == thrower or (receiver != null and receiver.get_parent() == thrower))
		if is_thrower and not action.hurts_thrower:
			continue
		var target := (col as Node3D).global_position
		# Distância até o ponto mais perto do corpo (dos pés até ~1,8 m), não só até os pés.
		var closest := target + Vector3.UP * clampf(at.y - target.y, 0.0, 1.8)
		var dist := at.distance_to(closest)
		var k := clampf(1.0 - dist / maxf(action.radius, 0.01), 0.25, 1.0)
		if col == direct or (receiver != null and receiver == direct_receiver):
			k = 1.0
		var dir := (target - at).normalized() if dist > 0.01 else Vector3.UP
		deal_hit(col, target, -dir, dir, action.area_damage * k, action.area_knockback * k, Vector3.UP * action.area_knockback * 0.4 * k)
	if action.effect_scene != null:
		var fx := action.effect_scene.instantiate() as Node3D
		if fx != null:
			var tree := get_tree()
			(tree.current_scene if tree.current_scene != null else tree.root).add_child(fx)
			fx.global_position = at


## Monta o HitData e entrega pelo mesmo caminho dos golpes corpo a corpo (HitReceiver).
func deal_hit(col: Node, point: Vector3, normal: Vector3, dir: Vector3, dmg: float, knockback: float, extra := Vector3.ZERO) -> HitData:
	var hit := HitData.new()
	hit.attacker = thrower
	hit.attack = action.make_attack_data()
	hit.collider = col
	hit.direction = dir
	hit.point = point
	hit.normal = normal
	hit.damage = dmg * damage_multiplier
	hit.knockback = dir * knockback + extra
	hit.stagger_time = action.stagger_time
	hit.power = 1.0
	hit.reactive = HitReceiver.deliver(col, hit)
	if melee != null and is_instance_valid(melee):
		melee.hit_landed.emit(hit)
	return hit


func _orient() -> void:
	if velocity.length() < 0.01:
		return
	var basis := _base_basis
	if action.align_to_velocity:
		var fwd := velocity.normalized()
		var up := Vector3.UP if absf(fwd.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
		basis = Basis.looking_at(fwd, up)
	basis = basis * Basis.from_euler(_spin * (PI / 180.0))
	_body.global_transform = Transform3D(basis.orthonormalized() * Basis.from_scale(_body.global_transform.basis.get_scale()), _body.global_position)


func _gravity() -> float:
	return ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
