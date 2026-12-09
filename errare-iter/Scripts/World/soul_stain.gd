class_name SoulStain
extends Area3D
## Almas deixadas onde o player morreu. Interaja para recuperar. Criada pelo GlobalSave.

var amount := 0
var _mesh: MeshInstance3D
var _t := 0.0


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.6
	col.shape = shape
	col.position.y = 0.4
	add_child(col)

	_mesh = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 1.0, 0.6)
	mat.emission_enabled = true
	mat.emission = Color(0.3, 1.0, 0.5)
	sphere.material = mat
	_mesh.mesh = sphere
	_mesh.position.y = 0.4
	add_child(_mesh)

	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.6)
	light.light_energy = 1.5
	light.omni_range = 3.0
	light.position.y = 0.5
	add_child(light)

	var interactable := InteractableComponent.new()
	interactable.name = "InteractableComponent"
	add_child(interactable)   # liga a camada de interação (2) neste Area3D
	interactable.interacted.connect(_on_interacted)


func _process(delta: float) -> void:
	_t += delta
	_mesh.position.y = 0.4 + sin(_t * 2.0) * 0.08


func _on_interacted() -> void:
	GlobalSave.recover_lost_souls()
	queue_free()
