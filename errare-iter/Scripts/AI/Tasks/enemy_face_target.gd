@tool
class_name EnemyFaceTarget
extends EnemyAction
## Gira para encarar um ponto. SUCCESS quando o ângulo restante é menor que `tolerance_deg`.

@export var point: Enemy.Point = Enemy.Point.PLAYER
@export var tolerance_deg: float = 15.0
## -1 = EnemyData.turn_speed_deg.
@export var turn_speed_deg: float = -1.0


func _generate_name() -> String:
	return "Encarar %s (±%d°)" % [Enemy.Point.keys()[point], int(tolerance_deg)]


func _tick(delta: float) -> Status:
	if enemy == null or not enemy.has_point(point):
		return FAILURE
	var left := enemy.face_toward(enemy.get_point(point), delta, turn_speed_deg)
	return SUCCESS if left <= tolerance_deg else RUNNING
