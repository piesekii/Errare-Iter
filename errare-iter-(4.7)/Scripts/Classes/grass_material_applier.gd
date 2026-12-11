@tool
class_name GrassMaterialApplier
extends Node3D
## Coloque no node pai das MultiMesh de grama (ex.: o node "Grass" da fase).
## Aplica `material` em todas as MultiMeshInstance3D filhas (e netas), como material_override.
##
## Cada grama ganha uma CÓPIA do material: os valores de `material` (vento, cores, pisoteio...)
## valem para todas, mas os parâmetros de `keep_from_grass` continuam os do material que o import
## criou para aquela grama (a textura e a altura dela).
## Texturas vazias em `material` (ex.: brush_texture) também são completadas com as da grama.
##
## Editor: aplica ao trocar o material. Depois de mudar VALORES dentro do material, clique em
## "Aplicar" (o Godot não avisa quando um parâmetro de shader muda). No jogo aplica ao iniciar.

@export var material: ShaderMaterial:
	set(value):
		material = value
		if is_inside_tree():
			apply()
## Parâmetros que cada grama mantém do material dela (vindo do import).
@export var keep_from_grass: Array[StringName] = [&"albedo_texture", &"albedo_color", &"blade_height"]
@export_tool_button("Aplicar", "Reload") var _apply_button: Callable = apply


func _ready() -> void:
	apply()


## Aplica em todas as MultiMesh filhas. Sem material: volta cada uma para o material do import.
func apply() -> void:
	var count := 0
	for mmi in _grass_children(self):
		mmi.material_override = _material_for(mmi)
		# No editor o GrassField não roda (não é @tool): chamar o método nele dá erro e interrompe o loop.
		if not Engine.is_editor_hint() and mmi.has_method(&"refresh_materials"):
			mmi.refresh_materials()   # GrassField: o pisoteio passa a usar o material novo
		count += 1
		if not Engine.is_editor_hint() and mmi.has_method(&"refresh_materials"):
			mmi.refresh_materials()   # GrassField: o pisoteio passa a usar o material novo

func _material_for(mmi: MultiMeshInstance3D) -> ShaderMaterial:
	if material == null:
		return null
	var mat := material.duplicate() as ShaderMaterial
	var original := _imported_material(mmi)
	if original == null:
		return mat
	for p in keep_from_grass:
		var v: Variant = original.get_shader_parameter(p)
		if v != null:
			mat.set_shader_parameter(p, v)
	# Texturas que o material geral deixou vazias vêm da grama (ex.: o pincel criado no import).
	for u in material.shader.get_shader_uniform_list() if material.shader != null else []:
		if u.type == TYPE_OBJECT and mat.get_shader_parameter(u.name) == null:
			var tex: Variant = original.get_shader_parameter(u.name)
			if tex != null:
				mat.set_shader_parameter(u.name, tex)
	return mat


## O material que o import pôs na mesh (o override não mexe nele, então dá para ler sempre).
func _imported_material(mmi: MultiMeshInstance3D) -> ShaderMaterial:
	if mmi.multimesh == null or mmi.multimesh.mesh == null or mmi.multimesh.mesh.get_surface_count() == 0:
		return null
	return mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial


func _grass_children(node: Node, out: Array[MultiMeshInstance3D] = []) -> Array[MultiMeshInstance3D]:
	for c in node.get_children():
		if c is MultiMeshInstance3D:
			out.append(c)
		_grass_children(c, out)
	return out
