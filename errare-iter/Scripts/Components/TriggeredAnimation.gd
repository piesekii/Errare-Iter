class_name TriggeredAnimation
extends AnimatableBody3D
## Objeto animado do Blender (prefixo A_): toca a action dele quando uma alavanca/botão o aciona.
## Criado pelo BlenderGodotWorkflow:
##   A_Xxx (este script; o corpo se move com a animação, então a colisão acompanha)
##     Mesh, CollisionShape3D, AnimationPlayer
## Custom Properties no Blender: one_shot, toggle, animation ("nome da action"), interactable.
## Com um InteractableComponent filho (property "interactable"), o player também ativa direto.

signal started
signal finished

@export var animation_player: AnimationPlayer
@export var animation_name: StringName = &""
## Só toca uma vez (ex.: ponte que cai).
@export var one_shot := true
## Acionar de novo toca de trás para frente (ex.: portão que sobe e desce). Ignorado com one_shot.
@export var toggle := false

var is_on := false
var _used := false


func _ready() -> void:
	# sync_to_physics atrapalha a AnimationPlayer quando a animação gira e move ao mesmo tempo.
	sync_to_physics = false
	var interactable := get_node_or_null("InteractableComponent")
	if interactable and interactable.has_signal(&"interacted"):
		interactable.interacted.connect(trigger)
	_restore_state()


## Depois de descansar/morrer: ponte que caiu continua caída (pula para o fim da animação).
func _restore_state() -> void:
	var s = GlobalSave.get_state(self)
	if not (s is Dictionary):
		return
	_used = s.get("used", false)
	is_on = s.get("on", false)
	if one_shot and _used:
		var interactable := get_node_or_null("InteractableComponent")
		if interactable:
			interactable.set("playerCanInteract", false)
	if is_on and animation_player != null and animation_player.has_animation(animation_name):
		animation_player.play(animation_name)
		animation_player.seek(animation_player.get_animation(animation_name).length, true)


func trigger() -> void:
	if one_shot and _used:
		return
	if animation_player == null or not animation_player.has_animation(animation_name):
		push_warning("%s: sem animação '%s'." % [name, animation_name])
		return
	_used = true
	if one_shot:
		# já foi: some a opção de interagir
		var interactable := get_node_or_null("InteractableComponent")
		if interactable:
			interactable.set("playerCanInteract", false)
	is_on = not is_on if (toggle and not one_shot) else true
	GlobalSave.set_state(self, {"on": is_on, "used": _used})
	if is_on:
		animation_player.play(animation_name)
	else:
		animation_player.play_backwards(animation_name)
	started.emit()
	await animation_player.animation_finished
	finished.emit()
