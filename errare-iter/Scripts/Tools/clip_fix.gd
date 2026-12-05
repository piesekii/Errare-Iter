extends Node3D
## Evita que a arma/mão atravessem paredes (viewmodel): z clip + FOV próprio nos materiais.
##
## Fica na raiz da cena da mão. Vale para a mão e para TUDO que entrar dentro dela depois
## (armas, escudos, velas, itens equipados): cada malha nova recebe o ajuste assim que aparece.
## O material é DUPLICADO na cópia da mão, então o mesmo item no chão continua normal.
## Só materiais padrão (StandardMaterial3D/ORMMaterial3D); ShaderMaterial fica como está.

@export var z_clip_scale: float = 0.5
@export var fov: float = 75.0

const _APPLIED := &"_clip_fix_applied"


func _ready() -> void:
	# owned = false: inclui as malhas de dentro de cenas instanciadas (.glb/.blend).
	for node in find_children("*", "MeshInstance3D", true, false):
		_apply(node as MeshInstance3D)
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D and is_ancestor_of(node):
		# Adiado: a cena da arma termina de montar (e pode trocar materiais no _ready dela) antes.
		_apply.call_deferred(node)


func _apply(mesh_node: MeshInstance3D) -> void:
	if not is_instance_valid(mesh_node) or mesh_node.mesh == null or mesh_node.has_meta(_APPLIED):
		return
	mesh_node.set_meta(_APPLIED, true)
	if mesh_node.material_override is BaseMaterial3D:
		mesh_node.material_override = _fixed(mesh_node.material_override)
		return
	for i in mesh_node.mesh.get_surface_count():
		# Material que está realmente na tela (override da superfície > material da malha).
		var material := mesh_node.get_active_material(i) as BaseMaterial3D
		if material != null:
			mesh_node.set_surface_override_material(i, _fixed(material))


## Cópia do material com z clip e FOV próprios.
func _fixed(material: BaseMaterial3D) -> BaseMaterial3D:
	var copy := material.duplicate() as BaseMaterial3D
	copy.use_z_clip_scale = true
	copy.z_clip_scale = z_clip_scale
	copy.use_fov_override = true
	copy.fov_override = fov
	return copy
