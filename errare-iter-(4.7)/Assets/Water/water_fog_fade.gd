extends FogVolume
## Some com a neblina perto da câmera (plano de corte à frente dela). Do SimpleFPSController (CC0).

@export var fade_distance := 5.0


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam == null:
		return
	var n := -cam.global_transform.basis.z
	var p := cam.global_transform.origin + n * fade_distance
	material.set_shader_parameter("fade_plane", Vector4(n.x, n.y, n.z, p.dot(n)))
