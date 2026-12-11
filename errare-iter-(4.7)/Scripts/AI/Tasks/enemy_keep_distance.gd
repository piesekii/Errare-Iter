@tool
class_name EnemyKeepDistance
extends EnemyAction
## Mantém o alvo numa faixa de distância: se chegou perto demais, recua; longe demais, se aproxima devagar;
## na faixa, fica encarando. Roda para sempre (RUNNING); FAILURE só se estiver encurralado ao recuar.

@export var point: Enemy.Point = Enemy.Point.PLAYER
## -1 = EnemyData.keep_distance_min / keep_distance_max.
@export var min_distance: float = -1.0
@export var max_distance: float = -1.0
@export var approach_speed: Enemy.Speed = Enemy.Speed.CAUTIOUS
@export var retreat_speed: Enemy.Speed = Enemy.Speed.RUN

var _dest := Vector3.INF
var _replan := 0.0


func _generate_name() -> String:
	return "Manter distância de %s" % Enemy.Point.keys()[point]


func _enter() -> void:
	_dest = Vector3.INF
	_replan = 0.0


func _tick(delta: float) -> Status:
	if enemy == null or not enemy.has_point(point):
		return FAILURE
	var p := enemy.get_point(point)
	var lo := min_distance if min_distance >= 0.0 else enemy.data.keep_distance_min
	var hi := max_distance if max_distance >= 0.0 else enemy.data.keep_distance_max
	var d := enemy.flat_distance_to(p)
	if d < lo:
		_replan -= delta
		if _dest == Vector3.INF or _replan <= 0.0 or enemy.flat_distance_to(_dest) < 1.0:
			_dest = enemy.find_flee_point(p, 4.0)
			_replan = 0.4
			if _dest == Vector3.INF:
				return FAILURE
		enemy.move_to(_dest, retreat_speed, delta)
	elif d > hi:
		_dest = Vector3.INF
		enemy.move_to(p, approach_speed, delta)
	else:
		_dest = Vector3.INF
		enemy.face_toward(p, delta)
	return RUNNING
