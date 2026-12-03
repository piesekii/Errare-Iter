class_name DoorComponent
extends AnimatableBody3D
## Porta com tween. Pode exigir um item (chave) do inventário para abrir.
## O pivô da mesh precisa estar na dobradiça (no Blender).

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
@export var need_item: EnumItems.ItemsList
## Gasta a chave do inventário ao destrancar (só funciona se o ItemGrid tiver remove_item).
@export var consume_key := false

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


func _ready():
	basis_fechada = basis
	sync_to_physics = true   # movimento por script sem atravessar/empurrar o player errado
	if nav_link:
		nav_link.enabled = aberta

	var achados := find_children("*", "InteractableComponent", true, false)
	if achados.is_empty():
		push_warning("%s: nenhum InteractableComponent encontrado." % name)
		return
	componente = achados[0]
	componente.interacted.connect(_on_interacted)


func _on_interacted():
	if requires_key:
		if not _tem_chave():
			_tentar_trancada()
			return
		_destrancar()
	_alternar()


# ---------------------------------------------------------- CHAVE

func _tem_chave() -> bool:
	var grid = GlobalInventory._itemGrid
	if grid == null:
		push_warning("%s: inventário ainda não está pronto." % name)
		return false
	return grid.has_item(need_item)


func _destrancar():
	requires_key = false
	if consume_key:
		var grid = GlobalInventory._itemGrid
		if grid and grid.has_method("remove_item"):
			grid.remove_item(need_item)
		else:
			push_warning("%s: ItemGrid não tem remove_item(), a chave não foi gasta." % name)
	if sound_unlock:
		sound_unlock.play()
	unlocked.emit()


func _tentar_trancada():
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


# ---------------------------------------------------------- ABRIR / FECHAR

func _alternar():
	aberta = not aberta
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
