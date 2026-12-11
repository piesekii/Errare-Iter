class_name HitReceiver extends Node

## Multiplicador do empurrão em ragdolls (1 = o osso atingido ganha a velocidade do knockback).
const RAGDOLL_IMPULSE_SCALE := 1.0
signal hit_received(hit: HitData)

@export var damage_multiplier: float = 1.0
@export_range(0.0, 1.0) var knockback_resistance: float = 0.8
@export var rigid_impulse_multiplier: float = 1.0
## Vida do alvo. Vazio = procura um HealthComponent irmão (filho do mesmo corpo).
@export var health: HealthComponent
## Atributos do alvo (defesa). Vazio = procura um StatsComponent irmão ou dentro de um irmão.
@export var stats: StatsComponent

## Defesas ativas (ex.: escudo erguido). Cada uma é um Callable(hit: HitData) chamado com o dano já
## calculado; pode reduzir dano/empurrão e marcar hit.blocked / hit.parried / hit.guard_broken.
var _guards: Array[Callable] = []


func add_guard(guard: Callable) -> void:
	if not _guards.has(guard):
		_guards.append(guard)


func remove_guard(guard: Callable) -> void:
	_guards.erase(guard)

func _ready() -> void:
	if get_parent() == null:
		return
	for c in get_parent().get_children():
		if health == null and c is HealthComponent:
			health = c
		if stats == null and c is StatsComponent:
			stats = c
	if stats == null:
		# O PlayerInventory cria o StatsComponent como filho dele: procura depois que tudo ficou pronto.
		_find_stats_deferred.call_deferred()


func _find_stats_deferred() -> void:
	if stats == null and get_parent() != null:
		var found := get_parent().find_children("*", "StatsComponent", true, false)
		if not found.is_empty():
			stats = found[0]

static func find_for(collider: Node) -> HitReceiver:
	# Se o collider for uma HurtboxPart com referência direta, retorna na hora (O(1))
	if collider is HurtboxPart and collider.hit_receiver:
		return collider.hit_receiver
		
	var n: Node = collider
	for i in 8: # Aumentado de 4 para 8 para alcançar ossos profundos
		if n == null:
			return null
		for c in n.get_children():
			if c is HitReceiver:
				return c
		n = n.get_parent()
	return null

static func deliver(collider: Node, hit: HitData) -> bool:
		# Ragdoll (osso físico de um corpo morto): empurra o osso e conta como acerto (hitstop/feedback).
	if collider is PhysicalBone3D:
		var pb := collider as PhysicalBone3D
		if not pb.is_simulating_physics():
			return false   # inimigo vivo: os ossos físicos ainda não valem
		pb.apply_impulse(hit.knockback * pb.mass * RAGDOLL_IMPULSE_SCALE, hit.point - pb.global_position)
		return true
	var r := find_for(collider)
	if r:
		# Se acertou uma parte específica do corpo, aplica os modificadores dela antes
		if collider is HurtboxPart:
			collider.apply_part_modifiers(hit)
		r.receive(hit)
		return true
	if collider is RigidBody3D:
		push_rigid(collider, hit, 1.0)
		return true
	return false

static func push_rigid(body: RigidBody3D, hit: HitData, mult: float) -> void:
	var impulse := hit.knockback * mult * sqrt(body.mass)
	body.apply_impulse(impulse, hit.point - body.global_position)

func receive(hit: HitData) -> void:
	var body := get_parent() as Node3D
	if body == null:
		return

	hit.local_direction = body.global_transform.basis.inverse() * hit.direction
	hit.from_behind = hit.local_direction.z < -0.5
	hit.from_front = hit.local_direction.z > 0.5

	if hit.from_behind and hit.attack != null:
		hit.damage *= hit.attack.backstab_multiplier
	hit.damage *= damage_multiplier
	if stats != null:
		hit.damage = stats.mitigate_damage(hit.damage)   # defesa da armadura
	hit.knockback *= (1.0 - knockback_resistance)

	for guard in _guards.duplicate():
		if guard.is_valid():
			guard.call(hit)
	if hit.parried:
		hit_received.emit(hit)   # aparado: nem empurrão, nem dano, nem reação
		return

	if body is RigidBody3D:
		push_rigid(body, hit, rigid_impulse_multiplier)
	elif body.has_method("apply_knockback"):
		body.apply_knockback(hit.knockback, hit.stagger_time)

	# Vida primeiro: assim o corpo já sabe, em take_hit, se o golpe matou (hit.killed).
	if health != null:
		health.take_hit(hit)

	if body.has_method("take_hit"):
		body.take_hit(hit)

	hit_received.emit(hit)
