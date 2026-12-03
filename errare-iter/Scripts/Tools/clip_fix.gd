extends Node3D
## Evita que a arma/mão atravessem paredes (viewmodel): z clip + FOV próprio nos materiais.

@export var z_clip_scale: float = 0.5
@export var fov: float = 75.0


func _ready() -> void:
	# owned = false: inclui as malhas de dentro de cenas instanciadas (.glb/.blend).
	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null:
			continue
		for i in mesh_node.mesh.get_surface_count():
			# Material que está realmente na tela (override > material da malha).
			var material := mesh_node.get_active_material(i) as StandardMaterial3D
			if material == null:
				continue
			material.use_z_clip_scale = true
			material.z_clip_scale = z_clip_scale
			material.use_fov_override = true
			material.fov_override = fov
