@tool
class_name EnemyCondition
extends BTCondition
## Base das condições de inimigo: já entrega `enemy` (o dono do BTPlayer) pronto para usar.

var enemy: Enemy


func _setup() -> void:
	enemy = agent as Enemy
