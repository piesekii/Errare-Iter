class_name GrassField
extends MultiMeshInstance3D
## Um pedaço de grama gerado pelo import (objetos "Grass..." do Blender viram MultiMesh).
## Em tempo de jogo envia ao Grass.gdshader as posições de quem amassa a grama.
##
## Quem amassa: qualquer Node3D no grupo "grass_trampler" (Player e Enemy entram sozinhos).
## Raio de cada um: metadado "trample_radius" no node (padrão DEFAULT_RADIUS).
## Vários GrassField dividem os mesmos materiais: só o primeiro de cada frame faz o trabalho.

const GROUP := &"grass_trampler"
## Tem que bater com o tamanho do array `tramplers` no shader.
const MAX_TRAMPLERS := 16
const DEFAULT_RADIUS := 0.6

static var _materials := {}       # ShaderMaterial -> quantos GrassField usam
static var _last_frame := -1

var _registered: Array[ShaderMaterial] = []


func _ready() -> void:
	refresh_materials()


func _exit_tree() -> void:
	_unregister()


## Chame depois de trocar o material (o GrassMaterialApplier chama sozinho).
func refresh_materials() -> void:
	_unregister()
	_registered = _my_materials()
	for m in _registered:
		_materials[m] = int(_materials.get(m, 0)) + 1


func _unregister() -> void:
	for m in _registered:
		var n := int(_materials.get(m, 0)) - 1
		if n <= 0:
			_materials.erase(m)
		else:
			_materials[m] = n
	_registered.clear()


func _process(_delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	var data := PackedVector4Array()
	data.resize(MAX_TRAMPLERS)
	var nodes := get_tree().get_nodes_in_group(GROUP)
	var cam := get_viewport().get_camera_3d()
	if nodes.size() > MAX_TRAMPLERS and cam != null:
		# Muitos: fica com os mais perto da câmera (é onde dá para ver a grama amassando).
		var c := cam.global_position
		nodes.sort_custom(func(a: Node, b: Node) -> bool:
			return (a as Node3D).global_position.distance_squared_to(c) \
					< (b as Node3D).global_position.distance_squared_to(c))
	var i := 0
	for n in nodes:
		if i >= MAX_TRAMPLERS:
			break
		var body := n as Node3D
		if body == null or not body.is_visible_in_tree():
			continue
		var p := body.global_position
		data[i] = Vector4(p.x, p.y, p.z, float(body.get_meta(&"trample_radius", DEFAULT_RADIUS)))
		i += 1
	for m: ShaderMaterial in _materials:
		m.set_shader_parameter(&"tramplers", data)


func _my_materials() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if material_override is ShaderMaterial:
		out.append(material_override)
	if multimesh != null and multimesh.mesh != null:
		for s in multimesh.mesh.get_surface_count():
			var m := multimesh.mesh.surface_get_material(s)
			if m is ShaderMaterial and not out.has(m):
				out.append(m)
	return out
