class_name InteractiveButton extends StaticBody3D
## Botão (prefixo I_Button) ou alavanca (prefixo I_Lever) interativos.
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
## true = cada interação alterna: a 1ª toca a animação, a 2ª toca de trás para frente (alavanca liga/desliga).
@export var toggle: bool = false
## Objetos acionados (portas, A_ animados, luzes...). Quem tiver trigger() é chamado; senão emite a interação.
@export var targets: Array[Node] = []

var is_on := false

@export_group("Alvo Automático (PostImport)")
## Preenchido automaticamente quando o nome contém _I_ (ex: I_Button_Abrir_I_Door_Banheiro).
@export var target_interactable: Node

## Nomes de sinal procurados no InteractableComponent (ajuste ao seu componente).
const INTERACT_SIGNALS: Array[StringName] = [&"interacted", &"interact", &"on_interacted"]

var _used := false
var _playing := false
var _token := 0



func _ready() -> void:
	_restore_state()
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
	is_on = not is_on if toggle else true
	GlobalSave.set_state(self, {"on": is_on, "used": _used})
	pressed.emit()
	_trigger_target(target_interactable)
	for t in targets:
		_trigger_target(t)
	_play()


func _trigger_target(target: Node) -> void:
	if not is_instance_valid(target):
		return
	if target.has_method(&"trigger"):
		target.trigger()
		return
	if target is InteractableComponent and target.get_parent().has_method(&"trigger"):
		target.get_parent().trigger()
		return
	var target_sig := _find_interact_signal(target)
	if target_sig != &"":
		var argc := _signal_arg_count(target, target_sig)
		if argc == 0:
			target.emit_signal(target_sig)
		else:
			var args := []
			args.resize(argc)
			target.callv("emit_signal", [target_sig] + args)
	#if target.has_method("interact_with"):
		#target.interact_with(null, true)

func _play() -> void:
	_token += 1
	var my_token := _token
	_playing = true

	if animation_player != null and animation_name != &"" and animation_player.has_animation(animation_name):
		if toggle and not is_on:
			animation_player.play_backwards(animation_name)
		else:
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


## Depois de descansar/morrer: alavanca puxada continua puxada (sem tocar a animação de novo).
func _restore_state() -> void:
	var s = GlobalSave.get_state(self)
	if not (s is Dictionary):
		return
	_used = s.get("used", false)
	is_on = s.get("on", false)
	if toggle and is_on and animation_player != null and animation_player.has_animation(animation_name):
		animation_player.play(animation_name)
		animation_player.seek(animation_player.get_animation(animation_name).length, true)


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
