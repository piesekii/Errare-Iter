class_name DummyEnemy extends CharacterBody3D
## Inimigo de teste: reage a golpes (knockback, stagger) e morre quando a vida zera.
## Filhos esperados: CollisionShape3D, HitReceiver e HealthComponent (a vida fica no HealthComponent).

@export var gravity: float = 20.0
@export var knockback_friction: float = 14.0

var _knock: Vector3 = Vector3.ZERO
var stagger: float = 0.0


# Chamado pelo HitReceiver
func apply_knockback(vel: Vector3, stagger_time: float) -> void:
	_knock = Vector3(vel.x, 0.0, vel.z)
	velocity.y = vel.y
	stagger = maxf(stagger, stagger_time)


# Chamado pelo HitReceiver, depois do HealthComponent (hit.killed já está certo)
func take_hit(hit: HitData) -> void:
	# hit.local_direction decide a animação de reação:
	#   z > 0.5 = veio de frente | z < -0.5 = pelas costas | x = lado
	# ex.: $AnimationPlayer.play("hit_front" if hit.from_front else "hit_back")
	if hit.killed:
		queue_free()


func _physics_process(delta: float) -> void:
	stagger = maxf(stagger - delta, 0.0)
	_knock = _knock.move_toward(Vector3.ZERO, knockback_friction * delta)
	velocity.x = _knock.x
	velocity.z = _knock.z
	if not is_on_floor():
		velocity.y -= gravity * delta
	# if stagger <= 0.0: ... sua IA aqui
	move_and_slide()
