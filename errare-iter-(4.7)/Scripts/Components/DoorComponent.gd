class_name DoorComponent
extends AnimatableBody3D
## Porta com tween. Pode exigir um item (chave), abrir só de um lado ou só por alavanca/botão.
## O pivô da mesh precisa estar na dobradiça (no Blender).
## Alavancas e botões chamam trigger(): abre/fecha sem checar chave nem lado.

signal opened
signal closed
signal unlocked
signal locked_attempt   # tentou abrir sem a chave (use para tocar som, mostrar texto, etc.)

@export var angle := 90.0
@export var duration := 2.5
## Passagem na navmesh (criada pelo BlenderGodotWorkflow). Ligada só com a porta totalmente aberta.
@export var nav_link: NavigationLink3D

@export_group("Trava")
## Se ligado, a porta começa trancada e precisa do item abaixo.
@export var requires_key := false
@export var need_item: ItemData
## Gasta a chave do inventário ao destrancar.
@export var consume_key := false
## Só abre por alavanca/botão (trigger). Interagir direto só faz ela tremer.
@export var remote_only := false

const SIDE_ANY := 0
const SIDE_FRONT := 1
const SIDE_BACK := 2
## Lado de onde o player consegue abrir. FRONT = lado +Z da porta fechada (a "frente" no Blender, -Y).
## Depois de aberta pelo lado certo uma vez, passa a abrir dos dois lados (atalho).
@export_enum("Qualquer", "Frente", "Trás") var open_side: int = SIDE_ANY

@export_group("Mensagens")
## Vazio = sem mensagem. %s = nome do item.
@export var text_need_item := "Precisa de %s"
@export var text_wrong_side := "Não abre deste lado"
@export var text_locked := "Trancada"

@export_group("Feedback")
@export var sound_open: AudioStreamPlayer3D
@export var sound_close: AudioStreamPlayer3D
@export var sound_locked: AudioStreamPlayer3D
@export var sound_unlock: AudioStreamPlayer3D
## Tremida da porta quando está trancada (graus, 0 = desliga).
@export var rattle_angle := 2.0

var componente: InteractableComponent
var aberta := false
var tw: Tween
var tw_rattle: Tween
var basis_fechada: Basis
var ang_atual := 0.0
var _closed_xf: Transform3D


func _ready():
	basis_fechada = basis
	_closed_xf = global_transform
	_restore_state()
	sync_to_physics = true   # movimento por script sem atravessar/empurrar o player errado
	if nav_link:
		nav_link.enabled = aberta

	var achados := find_children("*", "InteractableComponent", true, false)
	if achados.is_empty():
		push_warning("%s: nenhum InteractableComponent encontrado." % name)
		return
	componente = achados[0]
	componente.interacted_by_character.connect(_on_interacted)


func _on_interacted(character: Node3D = null):
	if remote_only:
		_tentar_trancada(text_locked)
		return
	if open_side != SIDE_ANY and character != null and _side_of(character) != open_side:
		_tentar_trancada(text_wrong_side)
		return
	if requires_key:
		if not _tem_chave():
			_tentar_trancada(text_need_item % need_item.display_name if need_item and text_need_item.contains("%s") else text_need_item)
			return
		_destrancar()
	if open_side != SIDE_ANY:
		open_side = SIDE_ANY   # abriu pelo lado certo: agora vale dos dois lados
		_save_state()
	_alternar()


## Aciona pela alavanca/botão: abre/fecha ignorando chave, lado e remote_only.
func trigger() -> void:
	_alternar()


func _side_of(character: Node3D) -> int:
	var local := _closed_xf.affine_inverse() * character.global_position
	return SIDE_FRONT if local.z >= 0.0 else SIDE_BACK


func _avisar(text: String) -> void:
	if text != "" and GlobalInventory.inventory != null:
		GlobalInventory.inventory.notify(text, "door_" + str(get_instance_id()), 0.0, &"warning")


# ---------------------------------------------------------- CHAVE

func _tem_chave() -> bool:
	if need_item == null:
		push_warning("%s: requires_key ligado, mas need_item está vazio." % name)
		return false
	return GlobalInventory.has_item(need_item)


func _destrancar():
	requires_key = false
	_save_state()
	if consume_key:
		GlobalInventory.remove_item(need_item)
	if sound_unlock:
		sound_unlock.play()
	unlocked.emit()


func _tentar_trancada(text := ""):
	_avisar(text)
	locked_attempt.emit()
	if sound_locked:
		sound_locked.play()
	_tremer()


func _tremer():
	if rattle_angle <= 0.0 or (tw and tw.is_valid() and tw.is_running()):
		return   # não treme se a porta está se mexendo
	if tw_rattle and tw_rattle.is_valid():
		tw_rattle.kill()
	tw_rattle = create_tween()
	tw_rattle.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tw_rattle.tween_method(_tremida, 0.0, 1.0, 0.3)
	tw_rattle.tween_callback(_aplicar_angulo.bind(ang_atual))


func _tremida(t: float):
	# oscila e vai perdendo força
	var off := sin(t * TAU * 3.0) * deg_to_rad(rattle_angle) * (1.0 - t)
	_aplicar_angulo(ang_atual + off)


# ---------------------------------------------------------- PERSISTÊNCIA (GlobalSave)
# Aberta, destrancada e "já abriu pelo lado certo" continuam assim depois de descansar/morrer.

func _save_state() -> void:
	GlobalSave.set_state(self, {"open": aberta, "unlocked": not requires_key, "side_any": open_side == SIDE_ANY})


func _restore_state() -> void:
	var s = GlobalSave.get_state(self)
	if not (s is Dictionary):
		return
	if s.get("unlocked", false):
		requires_key = false
	if s.get("side_any", false):
		open_side = SIDE_ANY
	if s.get("open", false):
		aberta = true
		_set_angulo(deg_to_rad(angle))
	if nav_link:
		nav_link.enabled = aberta


# ---------------------------------------------------------- ABRIR / FECHAR

func _alternar():
	aberta = not aberta
	_save_state()
	if tw_rattle and tw_rattle.is_valid():
		tw_rattle.kill()
	if tw and tw.is_valid():
		tw.kill()

	var som := sound_open if aberta else sound_close
	if som:
		som.play()
	if aberta:
		opened.emit()
	else:
		closed.emit()

	# Fechando: a passagem some na hora. Abrindo: só vale quando a porta terminar de abrir.
	if nav_link and not aberta:
		nav_link.enabled = false

	tw = create_tween()
	tw.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	var alvo := deg_to_rad(angle) if aberta else 0.0
	tw.tween_method(_set_angulo, ang_atual, alvo, duration)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_on_tween_done)


func _on_tween_done():
	if nav_link:
		nav_link.enabled = aberta


func _set_angulo(a: float):
	ang_atual = a
	_aplicar_angulo(a)


func _aplicar_angulo(a: float):
	basis = Basis(Vector3.UP, a) * basis_fechada
