@tool
class_name WeaponEditorPreview extends Node
## PRÉ-VISUALIZAÇÃO DA ARMA NA MÃO, DENTRO DO EDITOR.
##
## Como usar:
##   1. Adicione este node (WeaponEditorPreview) como filho do Player. Só isso.
##   2. A arma equipada no MeleeController (campo `weapon`) aparece na mão, no viewport 3D.
##   3. Abra o .tres da arma (duplo clique no FileSystem) e arraste grip_position / grip_rotation_deg /
##      grip_scale no Inspector: a arma se mexe na hora. Ctrl+S salva.
##
## A arma de pré-visualização NÃO é salva na cena (não tem owner) e não existe no jogo.
## Ela usa a mesma conta de encaixe do MeleeController. Se mudar uma, mude a outra
## (o teste de paridade em tests/ compara as duas).
##
## A mão aparece na pose em que está no editor (rest). Para ver a pose real do jogo, selecione o
## AnimationPlayer e posicione o cursor da animação de idle no painel de animação.

## O MeleeController. Vazio = procura sozinho entre os irmãos.
@export var melee: MeleeController
## Opcional: pré-visualizar outra arma sem mexer no MeleeController (ex.: arrastar o .tres da espada aqui).
@export var weapon_override: WeaponData
@export var enabled: bool = true

const HOLDER_NAME := "__WeaponPreviewHolder"

var _holder: Node3D
var _inst: Node3D
var _grip: WeaponGrip
var _align := Transform3D.IDENTITY
var _weapon: WeaponData
var _scene: PackedScene
var _socket: Node3D
var _sig := []


func _ready() -> void:
	_cleanup_orphans()
	set_process(_is_active())


func _exit_tree() -> void:
	_clear()


func _process(_delta: float) -> void:
	if not _is_active():
		_clear()
		return
	var w := _current_weapon()
	var socket := _current_socket()
	if w == null or socket == null or w.scene == null:
		_clear()
		return
	# Recria o modelo se a arma, a cena ou o socket mudaram.
	if w != _weapon or w.scene != _scene or socket != _socket or not is_instance_valid(_inst):
		_rebuild(w, socket)
		if _inst == null:
			return
	# Cancela a escala/espelhamento da cadeia da mão (igual ao _normalize_socket do controller).
	var s := socket.global_transform.basis.get_scale()
	if absf(s.x) > 1e-6 and absf(s.y) > 1e-6 and absf(s.z) > 1e-6:
		var want := Vector3.ONE / s
		if not _holder.scale.is_equal_approx(want):
			_holder.scale = want
	var sig := [w.grip_position, w.grip_rotation_deg, w.grip_scale]
	if sig != _sig:
		_sig = sig
		_inst.transform = local_transform(w, _align)


## Mesma conta do MeleeController._place_weapon: fine * align.
static func local_transform(w: WeaponData, align: Transform3D) -> Transform3D:
	var fine := Transform3D(
			Basis.from_euler(w.grip_rotation_deg * (PI / 180.0)).scaled(Vector3.ONE * w.grip_scale),
			w.grip_position)
	return fine * align


## Inverso da pegada (WeaponGrip) dentro da cena da arma; identidade se não houver pegada.
static func align_for(inst: Node3D, grip: Node3D) -> Transform3D:
	if grip == null:
		return Transform3D.IDENTITY
	var t := Transform3D.IDENTITY
	var n: Node3D = grip
	while n != null and n != inst:
		t = n.transform * t
		n = n.get_parent() as Node3D
	return Transform3D(t.basis.orthonormalized(), t.origin).affine_inverse()


func _is_active() -> bool:
	return enabled and (Engine.is_editor_hint() or has_meta(&"force_preview"))


func _current_weapon() -> WeaponData:
	if weapon_override != null:
		return weapon_override
	var m := _melee()
	return m.get("weapon") as WeaponData if m != null else null


func _current_socket() -> Node3D:
	var m := _melee()
	return m.get("weapon_socket") as Node3D if m != null else null


func _melee() -> Node:
	if melee != null and is_instance_valid(melee):
		return melee
	var p := get_parent()
	if p == null:
		return null
	for c in p.get_children():
		var sc: Script = c.get_script()
		if sc != null and sc.get_global_name() == &"MeleeController":
			return c
	return null


func _rebuild(w: WeaponData, socket: Node3D) -> void:
	_clear()
	_weapon = w
	_scene = w.scene
	_socket = socket
	_sig = []
	_holder = Node3D.new()
	_holder.name = HOLDER_NAME   # sem owner: não vai para o .tscn
	socket.add_child(_holder, false, Node.INTERNAL_MODE_BACK)
	_inst = w.scene.instantiate() as Node3D
	if _inst == null:
		push_warning("WeaponEditorPreview: a cena da arma '%s' não tem Node3D na raiz." % w.debug_name())
		_clear()
		return
	_holder.add_child(_inst)
	_grip = null
	for n in _inst.find_children("*", "WeaponGrip", true, false):
		_grip = n
		break
	_align = align_for(_inst, _grip)


func _clear() -> void:
	if is_instance_valid(_holder):
		if _holder.get_parent() != null:
			_holder.get_parent().remove_child(_holder)
		_holder.queue_free()
	_holder = null
	_inst = null
	_grip = null
	_weapon = null
	_scene = null
	_socket = null


## Se o editor recarregou a cena com um holder perdido, apaga.
func _cleanup_orphans() -> void:
	var socket := _current_socket()
	if socket == null:
		return
	for c in socket.get_children(true):
		if c.name == HOLDER_NAME:
			c.queue_free()
