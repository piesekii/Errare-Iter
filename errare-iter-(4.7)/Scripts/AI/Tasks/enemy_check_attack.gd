@tool
class_name EnemyCheckAttack
extends EnemyCondition
## SUCCESS se existe um golpe utilizável agora (alcance e cooldown) OU se já está no meio de um golpe
## (assim um seletor dinâmico não cancela o golpe por causa do cooldown que acabou de começar).


func _generate_name() -> String:
	return "Pode atacar"


func _tick(_delta: float) -> Status:
	if enemy == null or enemy.attacker == null:
		return FAILURE
	if enemy.attacker.is_busy():
		return SUCCESS
	return SUCCESS if not enemy.attacker.usable_attacks(enemy.distance_to_target()).is_empty() else FAILURE
