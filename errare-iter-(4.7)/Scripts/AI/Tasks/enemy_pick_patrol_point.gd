@tool
class_name EnemyPickPatrolPoint
extends EnemyAction
## Escolhe o próximo ponto de patrulha (marcadores do Enemy, ou aleatório perto de casa) e o guarda para
## o EnemyMoveTo (point = PATROL). SUCCESS se achou, FAILURE se não.

## -1 = EnemyData.patrol_radius.
@export var radius: float = -1.0


func _generate_name() -> String:
	return "Escolher ponto de patrulha"


func _tick(_delta: float) -> Status:
	return SUCCESS if enemy.pick_patrol_point(radius) else FAILURE
