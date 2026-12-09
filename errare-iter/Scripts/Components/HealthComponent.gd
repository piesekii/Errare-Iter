class_name HealthComponent
extends Node
## Vida de qualquer coisa (inimigo, player, caixa destrutível).
## Como usar: adicione como filho do corpo. O HitReceiver (também filho do corpo) acha este node
## sozinho e entrega cada golpe em take_hit(). Dano que não vem de golpe (queda, armadilha, veneno)
## entra por take_damage().
##
## Reações (animação, som, morte) ficam em quem ouve os sinais, não aqui.

const BLOOD_PARTICLES = preload("uid://ybpjopmn4f60")
const SPARK_PARTICLES = preload("uid://c8lrakfoxiscb")

## Vida atual / máxima mudou (use para barra de vida e vinheta de dano).
signal health_changed(current: float, maximum: float)
## Levou dano. `hit` é null quando o dano não veio de um golpe (take_damage).
signal damaged(amount: float, hit: HitData)
signal died(hit: HitData)

@export var max_health: float = 100.0
## Imune: o golpe só faz faísca.
@export var invulnerable := false

@export_group("Almas e persistência")
## Almas que o player ganha quando isto morre.
@export var souls := 0
## Morto continua morto mesmo depois de descansar na fogueira (bosses, inimigos únicos).
@export var stays_dead := false

@export_group("Feedback")
@export var use_blood_particles := false
@export var use_spark_particles := false
@export var damage_sounds: Array[AudioStream] = []
@export var audio_player: AudioStreamPlayer3D

var health: float
var is_dead := false


func _ready() -> void:
	health = max_health
	if stays_dead and GlobalSave.get_state(get_parent()) == "dead":
		get_parent().queue_free.call_deferred()


## Chamado pelo HitReceiver, já com os multiplicadores de parte do corpo, costas e resistência.
func take_hit(hit: HitData) -> void:
	_apply(hit.damage, hit.point, hit)
	if get_parent() is Player:
		if GlobalInventory.inventory != null:
			var text := "Took %s damage" % String.num(hit.damage, 1)
			#if hit.blocked:
				#text += " (blocked %s)" % String.num(hit.blocked_damage, 1)
			GlobalInventory.inventory.notify(text)
	hit.killed = is_dead


## Dano que não vem de golpe. `point` só serve para posicionar as partículas.
func take_damage(amount: float, point: Vector3 = Vector3.ZERO) -> void:
	_apply(amount, point, null)


func heal(amount: float) -> void:
	if is_dead or amount <= 0.0:
		return
	health = minf(health + amount, max_health)
	health_changed.emit(health, max_health)


## Mata na hora, sem dano nem partículas (queda no vazio, cutscene...).
func kill() -> void:
	if is_dead:
		return
	health = 0.0
	is_dead = true
	health_changed.emit(health, max_health)
	_on_death()
	died.emit(null)


func _apply(amount: float, point: Vector3, hit: HitData) -> void:
	if is_dead:
		return
	if invulnerable:
		if use_spark_particles:
			_spawn(SPARK_PARTICLES, point)
		return
	health = maxf(health - amount, 0.0)
	_play_sound()
	if use_blood_particles:
		_spawn(BLOOD_PARTICLES, point)
	if use_spark_particles:
		_spawn(SPARK_PARTICLES, point)
	damaged.emit(amount, hit)
	health_changed.emit(health, max_health)
	if health <= 0.0:
		is_dead = true
		_on_death()
		died.emit(hit)


func _on_death() -> void:
	if get_parent() is Player:
		return
	GlobalSave.add_souls(souls)
	if stays_dead:
		GlobalSave.set_state(get_parent(), "dead")


func _play_sound() -> void:
	if audio_player == null or damage_sounds.is_empty():
		return
	audio_player.stream = damage_sounds.pick_random()
	audio_player.pitch_scale = randf_range(0.8, 1.2)
	audio_player.play()


## Partículas ficam na cena (não no corpo): se o corpo morrer e der queue_free, elas terminam.
func _spawn(scene: PackedScene, where: Vector3) -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var p := scene.instantiate() as Node3D
	root.add_child(p)
	p.global_position = where
	p.set("emitting", true)
