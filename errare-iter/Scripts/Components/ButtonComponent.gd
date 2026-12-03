class_name InteractiveButton extends StaticBody3D
## Botão interativo (prefixo I_Button no Blender).
## Criado automaticamente pelo script de post-import:
##   I_ButtonXxx (StaticBody3D, este script)
##     Mesh                    <- a mesh do Blender (é ela que a animação move)
##     InteractableComponent   <- emite o sinal de interação
##     CollisionShape3D
##     AnimationPlayer         <- só com a animação "I_ButtonXxxPressed"

## Emitido assim que o player interage (ligue portas, luzes, etc. a ele).
signal pressed
## Emitido quando a animação de apertar termina.
signal animation_finished

@export var animation_player: AnimationPlayer
@export var animation_name: StringName = &""
## true = o botão só pode ser apertado uma vez.
@export var one_shot: bool = false
## true = ignora interações enquanto a animação toca.
@export var block_while_playing: bool = true

@export_group("Alvo Automático (PostImport)")
## Preenchido automaticamente quando o nome contém _I_ (ex: I_Button_Abrir_I_Door_Banheiro).
@export var target_interactable: Node

## Nomes de sinal procurados no InteractableComponent (ajuste ao seu componente).
const INTERACT_SIGNALS: Array[StringName] = [&"interacted", &"interact", &"on_interacted"]

var _used := false
var _playing := false
var _token := 0



func _ready() -> void:
	var component := get_node_or_null("InteractableComponent")
	if component == null:
		push_warning("%s: InteractableComponent não encontrado." % name)
		return

	var sig := _find_interact_signal(component)
	if sig == &"":
		push_warning("%s: nenhum sinal de interação no InteractableComponent (ajuste INTERACT_SIGNALS)." % name)
		return

	var argc := _signal_arg_count(component, sig)
	var callback: Callable = _on_interacted if argc == 0 else _on_interacted.unbind(argc)
	component.connect(sig, callback)


func _on_interacted() -> void:
	if one_shot and _used:
		return
	if block_while_playing and _playing:
		return
	_used = true
	pressed.emit()
	_trigger_target()
	_play()


func _trigger_target() -> void:
	if not is_instance_valid(target_interactable):
		return
	var target_sig := _find_interact_signal(target_interactable)
	if target_sig != &"":
		var argc := _signal_arg_count(target_interactable, target_sig)
		if argc == 0:
			target_interactable.emit_signal(target_sig)
		else:
			var args := []
			args.resize(argc)
			target_interactable.callv("emit_signal", [target_sig] + args)
	#if target_interactable.has_method("interact_with"):
		#target_interactable.interact_with(null, true)

func _play() -> void:
	_token += 1
	var my_token := _token
	_playing = true

	if animation_player != null and animation_name != &"" and animation_player.has_animation(animation_name):
		animation_player.play(animation_name)
		await animation_player.animation_finished
	else:
		# Fallback via Tween na Mesh filha
		var mesh := get_node_or_null("Mesh") as Node3D
		if mesh:
			var tween := create_tween()
			tween.tween_property(mesh, "position:y", -0.05, 0.1).set_trans(Tween.TRANS_SINE)
			tween.tween_property(mesh, "position:y", 0.0, 0.12).set_trans(Tween.TRANS_SINE)
			await tween.finished

	if my_token != _token:
		return
	_playing = false
	animation_finished.emit()


func _find_interact_signal(component: Object) -> StringName:
	for s in INTERACT_SIGNALS:
		if component.has_signal(s):
			return s
	# Fallback: primeiro sinal que não seja herdado de Node
	for info in component.get_signal_list():
		if not ClassDB.class_has_signal("Node", info.name):
			return StringName(info.name)
	return &""


func _signal_arg_count(component: Object, sig: StringName) -> int:
	for info in component.get_signal_list():
		if info.name == sig:
			return info.args.size()
	return 0
