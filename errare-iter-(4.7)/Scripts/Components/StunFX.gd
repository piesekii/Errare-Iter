class_name StunFX
extends RefCounted
## Efeitos padrão de "atordoado" (stun), usados pelo player e pelos inimigos:
##   impact(): faíscas + som de metal no ponto do impacto (arma batendo na parede, guarda quebrada)
##   stars(): estrelinhas girando sobre a cabeça de quem está atordoado
## Quem é atordoado implementa stun(time): Player.stun() e Enemy.stun().

const SPARKS_SCENE := "res://Assets/Particles/spark_particle.tscn"
const DEFAULT_SOUND := "res://Assets/Sounds/Hit4.wav"
const STARS_NAME := "StunStars"


## Atordoa qualquer coisa que saiba ser atordoada (tem stun(time)).
static func stun(target: Node, time: float) -> void:
	if target != null and target.has_method(&"stun"):
		target.stun(time)


## Faíscas + som de metal no ponto. `sounds` vazio = som padrão.
static func impact(context: Node, point: Vector3, normal: Vector3 = Vector3.UP, sounds: Array = [], volume_db := 0.0, with_sound := true) -> void:
	if context == null or not context.is_inside_tree():
		return
	var root := context.get_tree().current_scene
	if root == null:
		return
	var scene := load(SPARKS_SCENE) as PackedScene
	if scene:
		var p := scene.instantiate() as Node3D
		root.add_child(p)
		p.global_position = point + normal * 0.03
		if p is GPUParticles3D:
			(p as GPUParticles3D).emitting = true
			(p as GPUParticles3D).finished.connect(p.queue_free)
		else:
			p.get_tree().create_timer(2.0).timeout.connect(p.queue_free)
	if not with_sound:
		return
	var stream: AudioStream = null
	if not sounds.is_empty():
		stream = sounds[randi() % sounds.size()]
	elif ResourceLoader.exists(DEFAULT_SOUND):
		stream = load(DEFAULT_SOUND)
	if stream:
		var a := AudioStreamPlayer3D.new()
		a.stream = stream
		a.volume_db = volume_db
		a.pitch_scale = randf_range(0.85, 1.1)
		root.add_child(a)
		a.global_position = point
		a.finished.connect(a.queue_free)
		a.play()


## Estrelinhas girando sobre `target` por `time` segundos (renova se já houver).
static func stars(target: Node3D, time: float, height := 1.8) -> void:
	if target == null or not target.is_inside_tree() or time <= 0.0:
		return
	var existing := target.get_node_or_null(STARS_NAME) as StunStars
	if existing:
		existing.refresh(time)
		return
	var s := StunStars.new()
	s.name = STARS_NAME
	s.time_left = time
	s.position = Vector3(0, height, 0)
	target.add_child(s)
