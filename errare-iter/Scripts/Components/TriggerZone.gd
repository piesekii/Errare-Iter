class_name TriggerZone
extends Area3D
## Zona de gatilho (prefixo TR_ no Blender). Aciona os alvos quando alguém entra.
##   targets: portas, objetos A_, botões... (quem tiver trigger() é chamado; senão emite a interação)
##   one_shot: só aciona uma vez (lembrado depois de descansar na fogueira)
##   toggle + toggle_on_exit: aciona ao entrar e de novo quando o último sai (ex.: porta aberta enquanto há alguém dentro)
##   toggle sem toggle_on_exit: cada entrada alterna (1ª liga, 2ª desliga)
##   triggered_by_player / triggered_by_npc: quem ativa (NPC = qualquer corpo que se move e não é o player)

signal triggered(body: Node3D)

@export var targets: Array[Node] = []
@export var one_shot := true
@export var toggle := false
## Com toggle: sair da zona aciona de novo. Desligado: cada entrada alterna.
@export var toggle_on_exit := false
@export var triggered_by_player := true
@export var triggered_by_npc := false

var is_on := false
var _used := false
var _inside: Array[Node3D] = []


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0xFFFFFFFF   # detecta tudo; quem conta é filtrado em _counts()
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	var s = GlobalSave.get_state(self)
	if s is Dictionary:
		_used = s.get("used", false)
		is_on = s.get("on", false)


func _counts(body: Node3D) -> bool:
	if body is Player:
		return triggered_by_player
	# NPC: qualquer corpo que se move (inimigos, NPCs, objetos físicos), nunca o cenário parado
	if body is CharacterBody3D or body is RigidBody3D:
		return triggered_by_npc
	return false


func _on_body_entered(body: Node3D) -> void:
	if not _counts(body):
		return
	_inside.append(body)
	if _inside.size() > 1:
		return   # já tinha alguém dentro
	if toggle and toggle_on_exit:
		_fire(body, true)
	elif toggle:
		_fire(body, not is_on)
	else:
		_fire(body, true)


func _on_body_exited(body: Node3D) -> void:
	if not _inside.has(body):
		return
	_inside.erase(body)
	if _inside.is_empty() and toggle and toggle_on_exit and is_on:
		_fire(body, false, true)


func _fire(body: Node3D, on: bool, is_exit := false) -> void:
	if one_shot and _used and not is_exit:
		return
	_used = true
	is_on = on
	GlobalSave.set_state(self, {"on": is_on, "used": _used})
	triggered.emit(body)
	for t in targets:
		_trigger_target(t)


func _trigger_target(target: Node) -> void:
	if not is_instance_valid(target):
		return
	if target.has_method(&"trigger"):
		target.trigger()
	elif target is InteractableComponent and target.get_parent().has_method(&"trigger"):
		target.get_parent().trigger()
	elif target.has_signal(&"interacted"):
		target.emit_signal(&"interacted")
