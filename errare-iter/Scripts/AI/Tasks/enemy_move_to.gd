@tool
class_name EnemyMoveTo
extends EnemyAction
## Anda até um ponto de interesse (jogador, último lugar visto, onde ouviu algo, casa, ponto de patrulha).
## SUCCESS ao chegar. FAILURE se o ponto não existe ou não há caminho. RUNNING enquanto anda.

@export var point: Enemy.Point = Enemy.Point.PLAYER
@export var speed: Enemy.Speed = Enemy.Speed.WALK
## Distância em que considera que chegou. -1 = automático (EnemyData.engage_distance para o jogador, 0.8 nos outros).
@export var stop_distance: float = -1.0


func _generate_name() -> String:
	return "Ir para %s (%s)" % [Enemy.Point.keys()[point], Enemy.Speed.keys()[speed]]


func _tick(delta: float) -> Status:
	if enemy == null or not enemy.has_point(point):
		return FAILURE
	var dest := enemy.get_point(point)
	var stop := stop_distance
	if stop < 0.0:
		stop = enemy.data.engage_distance if point == Enemy.Point.PLAYER else 0.8
	if enemy.flat_distance_to(dest) <= stop:
		return SUCCESS
	if not enemy.move_to(dest, speed, delta):
		return FAILURE
	return RUNNING
