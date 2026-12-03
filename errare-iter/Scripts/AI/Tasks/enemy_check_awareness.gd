@tool
class_name EnemyCheckAwareness
extends EnemyCondition
## SUCCESS se o estado de percepção do inimigo for o escolhido.
## UNAWARE: não notou nada | SUSPICIOUS: está notando algo | DETECTED: vendo/ouvindo o alvo agora
## SEARCHING: já o detectou, mas perdeu de vista (vai procurar).

@export var state: Enemy.Awareness = Enemy.Awareness.DETECTED


func _generate_name() -> String:
	return "Percepção é %s" % Enemy.Awareness.keys()[state]


func _tick(_delta: float) -> Status:
	return SUCCESS if enemy != null and enemy.awareness_state() == state else FAILURE
