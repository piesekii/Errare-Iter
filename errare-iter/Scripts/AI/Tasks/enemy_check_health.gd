@tool
class_name EnemyCheckHealth
extends EnemyCondition
## SUCCESS se a vida (fração 0..1) estiver abaixo de `below_ratio`.

## -1 = EnemyData.flee_health_ratio.
@export var below_ratio: float = -1.0


func _generate_name() -> String:
	return "Vida abaixo de %s" % ("flee_health_ratio" if below_ratio < 0.0 else "%d%%" % int(below_ratio * 100.0))


func _tick(_delta: float) -> Status:
	if enemy == null:
		return FAILURE
	var limit := below_ratio if below_ratio >= 0.0 else enemy.data.flee_health_ratio
	return SUCCESS if enemy.health_ratio() < limit else FAILURE
