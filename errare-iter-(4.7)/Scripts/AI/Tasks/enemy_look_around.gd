@tool
class_name EnemyLookAround
extends EnemyAction
## Olha de um lado para o outro por `duration` segundos (procurando). SUCCESS ao acabar.

@export var duration: float = 3.0
@export var sweep_degrees: float = 70.0
## Quantas idas-e-vindas durante a duração.
@export var sweeps: float = 1.5

var _t := 0.0
var _base_yaw := 0.0


func _generate_name() -> String:
	return "Olhar em volta (%.1fs)" % duration


func _enter() -> void:
	_t = 0.0
	_base_yaw = enemy.rotation.y
	if enemy.animation_player != null and enemy.data.anim_look_around != &"" \
			and enemy.animation_player.has_animation(enemy.data.anim_look_around):
		enemy.animation_player.play(enemy.data.anim_look_around, 0.2)


func _tick(delta: float) -> Status:
	enemy.stop()
	_t += delta
	var k := clampf(_t / maxf(duration, 0.01), 0.0, 1.0)
	enemy.rotation.y = _base_yaw + deg_to_rad(sweep_degrees) * sin(k * TAU * sweeps)
	return SUCCESS if _t >= duration else RUNNING
