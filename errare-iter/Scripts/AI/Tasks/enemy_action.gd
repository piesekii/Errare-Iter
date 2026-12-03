@tool
class_name EnemyAction
extends BTAction
## Base das ações de inimigo: já entrega `enemy` (o dono do BTPlayer) pronto para usar.

var enemy: Enemy


func _setup() -> void:
	enemy = agent as Enemy


func _get_configuration_warnings() -> PackedStringArray:
	return PackedStringArray()
