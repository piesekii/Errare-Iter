@tool
class_name EnemyIdle
extends EnemyAction
## Fica parado por um tempo sorteado (toca a animação de idle sozinho). SUCCESS ao acabar.

## -1 = EnemyData.idle_time_min / idle_time_max.
@export var min_time: float = -1.0
@export var max_time: float = -1.0

var _left := 0.0


func _generate_name() -> String:
	return "Ficar parado"


func _enter() -> void:
	var lo := min_time if min_time >= 0.0 else enemy.data.idle_time_min
	var hi := max_time if max_time >= 0.0 else enemy.data.idle_time_max
	_left = randf_range(minf(lo, hi), maxf(lo, hi))


func _tick(delta: float) -> Status:
	enemy.stop()
	_left -= delta
	return SUCCESS if _left <= 0.0 else RUNNING
