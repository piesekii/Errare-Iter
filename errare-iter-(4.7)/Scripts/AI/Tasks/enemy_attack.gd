@tool
class_name EnemyAttack
extends EnemyAction
## Faz um golpe do EnemyData: sorteia (pelo peso) entre os que servem para a distância atual.
## RUNNING durante o golpe; SUCCESS ao terminar; FAILURE se nenhum golpe serve ou foi interrompido (stagger).
## Se o cérebro abortar esta task no meio do golpe, o golpe é cancelado.

var _attack: EnemyAttackData
var _done := false
var _completed := false


func _generate_name() -> String:
	return "Atacar (golpe sorteado)"


func _enter() -> void:
	_done = false
	_completed = false
	_attack = null
	if enemy == null or enemy.attacker == null:
		return
	if not enemy.attacker.finished.is_connected(_on_finished):
		enemy.attacker.finished.connect(_on_finished)
	_attack = enemy.attacker.pick_attack(enemy.distance_to_target())
	if _attack == null or not enemy.attacker.begin(_attack):
		_attack = null


func _tick(_delta: float) -> Status:
	if _attack == null:
		return FAILURE
	if not _done:
		return RUNNING
	return SUCCESS if _completed else FAILURE


func _exit() -> void:
	if enemy != null and enemy.attacker != null:
		if enemy.attacker.finished.is_connected(_on_finished):
			enemy.attacker.finished.disconnect(_on_finished)
		if not _done:
			enemy.attacker.cancel()


func _on_finished(_a: EnemyAttackData, completed: bool) -> void:
	_done = true
	_completed = completed
