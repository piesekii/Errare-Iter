@tool
class_name EnemyFlee
extends EnemyAction
## Foge de um ponto de perigo (padrão: o jogador) até ficar a `safe_distance` dele.
## SUCCESS ao ficar seguro. FAILURE se estiver encurralado (sem lugar para onde fugir): deixe o cérebro
## cair numa alternativa (ex.: atacar).

@export var from: Enemy.Point = Enemy.Point.PLAYER
@export var speed: Enemy.Speed = Enemy.Speed.RUN
## Distância segura. -1 = EnemyData.flee_safe_distance.
@export var safe_distance: float = -1.0

var _dest := Vector3.INF
var _replan := 0.0


func _generate_name() -> String:
	return "Fugir de %s" % Enemy.Point.keys()[from]


func _enter() -> void:
	_dest = Vector3.INF
	_replan = 0.0


func _tick(delta: float) -> Status:
	if enemy == null or not enemy.has_point(from):
		return FAILURE
	var threat := enemy.get_point(from)
	var safe := safe_distance if safe_distance >= 0.0 else enemy.data.flee_safe_distance
	if enemy.flat_distance_to(threat) >= safe:
		return SUCCESS
	_replan -= delta
	if _dest == Vector3.INF or _replan <= 0.0 or enemy.flat_distance_to(_dest) < 1.0:
		_dest = enemy.find_flee_point(threat)
		_replan = 0.5
		if _dest == Vector3.INF:
			return FAILURE   # encurralado
	enemy.move_to(_dest, speed, delta)
	return RUNNING
