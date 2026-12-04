class_name ItemModelPreview
extends SubViewportContainer
## Mostra a mesh do item girando no eixo Y, levemente inclinada (usado no modo "história/lore").
## Fica no ItemInfoPanel, acima do texto. Tamanho = custom_minimum_size (altura) + largura do painel.
## Funciona com o jogo pausado.

## Graus por segundo.
@export var spin_speed: float = 35.0
## Inclinação para a câmera (graus): mostra um pouco do topo.
@export_range(-60.0, 60.0) var tilt: float = 18.0
## Folga em volta do modelo (1.0 = encosta na borda no ponto mais largo do giro).
@export_range(1.0, 2.0) var margin: float = 1.15
@export var ambient_color := Color(0.8, 0.78, 0.74)

var _viewport: SubViewport
var _tilt_node: Node3D
var _spin: Node3D
var _model: Node3D
var _camera: Camera3D
var _current: ItemData
var _radius := 0.5


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_stage()
	resized.connect(_fit_camera)
	hide()


func _process(delta: float) -> void:
	if visible and _spin != null:
		_spin.rotate_y(deg_to_rad(spin_speed) * delta)


## Mostra `data` girando (null esconde). Reabrir o mesmo item não reinicia o giro.
func show_item(data: ItemData) -> void:
	if data == null or _viewport == null:
		clear()
		return
	if data == _current and visible:
		return
	_current = data
	for c in _model.get_children():
		c.free()
	var scene := data.get_world_scene()
	if scene == null:
		hide()
		return
	var source := scene.instantiate()
	ItemIconRenderer.copy_meshes(source, _model)
	source.free()
	if _model.get_child_count() == 0:
		hide()
		return
	# Centraliza o modelo no eixo de giro e começa no mesmo ângulo do ícone.
	var bounds := ItemIconRenderer.meshes_bounds(_model)
	_model.position = -bounds.get_center()
	_spin.rotation = Vector3(0.0, deg_to_rad(data.icon_rotation.y), 0.0)
	_tilt_node.rotation = Vector3(deg_to_rad(tilt), 0.0, 0.0)
	_radius = _bounding_radius(bounds)
	show()
	_fit_camera()


func clear() -> void:
	_current = null
	hide()
	if _model != null:
		for c in _model.get_children():
			c.free()


# ---------------------------------------------------------------- palco 3D

func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient_color
	env.ambient_light_energy = 0.7
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	key.light_energy = 1.2
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20.0, 150.0, 0.0)
	rim.light_energy = 0.4
	_viewport.add_child(rim)

	# Hierarquia: inclinação fixa > giro em Y > modelo centralizado.
	_tilt_node = Node3D.new()
	_viewport.add_child(_tilt_node)
	_spin = Node3D.new()
	_tilt_node.add_child(_spin)
	_model = Node3D.new()
	_spin.add_child(_model)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_viewport.add_child(_camera)


## Raio da esfera que envolve o modelo: cabe na tela em qualquer ângulo do giro.
func _bounding_radius(bounds: AABB) -> float:
	var r := 0.0
	var c := bounds.get_center()
	for i in 8:
		r = maxf(r, bounds.get_endpoint(i).distance_to(c))
	return maxf(r, 0.01)


func _fit_camera() -> void:
	if _camera == null or size.x <= 0.0 or size.y <= 0.0:
		return
	# Ajusta pelo lado menor do painel para a esfera inteira caber.
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT if size.y <= size.x else Camera3D.KEEP_WIDTH
	_camera.size = _radius * 2.0 * margin
	_camera.position = Vector3(0.0, 0.0, _radius + 1.0)
	_camera.near = 0.01
	_camera.far = _radius * 2.0 + 2.0
