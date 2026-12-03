@tool
class_name EnemyCheckDistance
extends EnemyCondition
## SUCCESS se a distância até o ponto estiver entre min e max (max < 0 = sem limite).

@export var point: Enemy.Point = Enemy.Point.PLAYER
@export var min_distance: float = 0.0
@export var max_distance: float = 2.0


func _generate_name() -> String:
	return "Distância de %s entre %.1f e %s" % [Enemy.Point.keys()[point], min_distance,
			"∞" if max_distance < 0.0 else "%.1f" % max_distance]


func _tick(_delta: float) -> Status:
	if enemy == null or not enemy.has_point(point):
		return FAILURE
	var d := enemy.flat_distance_to(enemy.get_point(point))
	return SUCCESS if d >= min_distance and (max_distance < 0.0 or d <= max_distance) else FAILURE
