class_name DialoguePortrait
extends SubViewportContainer
## Retrato 3D da caixa de diálogo: mostra o modelo do NPC/objeto num SubViewport com mundo próprio.
##
## Filhos esperados (já vêm na cena do balloon): SubViewport > Camera3D "Camera", luzes e Node3D "Model".
## A luz e a câmera padrão podem ser ajustadas na cena. Uma Camera3D dentro da cena do retrato
## (portrait_scene do DialogueComponent) substitui a câmera padrão.

## Margem do enquadramento automático (1 = o modelo encosta na borda).
@export var frame_margin: float = 1.25
## Direção de onde a câmera automática olha o modelo (do modelo para a câmera).
@export var view_direction: Vector3 = Vector3(0.35, 0.15, 1.0)

@onready var _viewport: SubViewport = $SubViewport
@onready var _camera: Camera3D = $SubViewport/Camera
@onready var _model_root: Node3D = $SubViewport/Model

var _anim: AnimationPlayer


func _ready() -> void:
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true


## Mostra o retrato de `component`: a cena dele ou, sem cena, uma cópia das malhas do objeto.
func show_for(component: DialogueComponent) -> void:
	clear()
	if component == null or not component.show_portrait:
		hide()
		return
	var model: Node3D
	if component.portrait_scene != null:
		model = component.portrait_scene.instantiate() as Node3D
	if model == null:
		model = Node3D.new()
		_copy_meshes(component.get_parent(), model)
	if model.get_child_count() == 0 and model.get_script() == null and not model is VisualInstance3D:
		model.free()
		hide()
		return
	_model_root.add_child(model)
	var found := model.find_children("*", "AnimationPlayer", true, false)
	_anim = found[0] as AnimationPlayer if not found.is_empty() else null
	var own_cams := model.find_children("*", "Camera3D", true, false)
	if not own_cams.is_empty():
		(own_cams[0] as Camera3D).current = true
	else:
		_camera.current = true
		_frame(model)
	show()


func clear() -> void:
	_anim = null
	for c in _model_root.get_children():
		c.queue_free()
		_model_root.remove_child(c)


## Toca uma animação do retrato. Devolve se achou.
func play(anim_name: String) -> bool:
	return GlobalDialogue.play_on(_anim, anim_name)


func _frame(model: Node3D) -> void:
	var box := _bounds(model)
	if box.size == Vector3.ZERO:
		box = AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.5, 0.05) * frame_margin
	var dist := radius / sin(deg_to_rad(_camera.fov * 0.5))
	var dir := view_direction.normalized() if view_direction.length_squared() > 0.0 else Vector3.BACK
	_camera.position = center + dir * dist
	_camera.look_at(center, Vector3.UP)
	_camera.near = maxf(dist - radius * 2.0, 0.01)
	_camera.far = dist + radius * 4.0


func _bounds(root: Node3D) -> AABB:
	var first := true
	var box := AABB()
	for n in root.find_children("*", "VisualInstance3D", true, false) + [root]:
		var vi := n as VisualInstance3D
		if vi == null or not vi.visible:
			continue
		var aabb := vi.get_aabb()
		if aabb.size == Vector3.ZERO:
			continue
		var xf := _relative_transform(vi, root)
		for i in 8:
			var p := xf * aabb.get_endpoint(i)
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box


func _relative_transform(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Copia só o visual (MeshInstance3D) de `source` para `into`, mantendo as posições relativas.
static func _copy_meshes(source: Node, into: Node3D, xf: Transform3D = Transform3D.IDENTITY, is_root: bool = true) -> void:
	var here := xf
	if source is Node3D and not is_root:
		here = xf * (source as Node3D).transform
	if source is MeshInstance3D and (source as MeshInstance3D).visible and (source as MeshInstance3D).mesh != null:
		var src := source as MeshInstance3D
		var mi := MeshInstance3D.new()
		mi.mesh = src.mesh
		mi.material_override = src.material_override
		for i in src.get_surface_override_material_count():
			mi.set_surface_override_material(i, src.get_surface_override_material(i))
		mi.transform = here
		into.add_child(mi)
	for c in source.get_children():
		_copy_meshes(c, into, here, false)
