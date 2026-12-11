@tool
class_name EnemyCheckStaggered
extends EnemyCondition
## SUCCESS enquanto o inimigo está atordoado (levou um golpe forte).


func _generate_name() -> String:
	return "Está atordoado"


func _tick(_delta: float) -> Status:
	return SUCCESS if enemy != null and enemy.is_staggered() else FAILURE
