class_name ItemIconRenderer
extends Node
## Gera o ícone de um item "fotografando" a própria mesh (a cena de `world_scene_path`).
##
## Como funciona: um SubViewport escondido, com mundo 3D próprio (luz + câmera ortográfica).
## Cada item é renderizado 1 vez, no formato dele no grid (2x1 vira uma foto 2:1), e fica em cache.
## Ângulo e zoom vêm do ItemData (grupo "Ícone"). Um `icon` manual no ItemData sempre tem prioridade.
##
## Não precisa adicionar na cena: ele se cria sozinho na primeira vez que um ícone é pedido.

## Emitido quando um ícone fica pronto (a UI redesenha).
signal icon_ready(data: ItemData)

## Resolução por célula do grid.
const PIXELS_PER_CELL := 128
## Lado máximo da foto (itens grandes).
const MAX_PIXELS := 512
## Folga em volta do modelo (1.0 = encostado na borda).
const MARGIN := 1.12

static var _instance: ItemIconRenderer
static var _cache := {}   # ItemData -> Texture2D (null = item sem mesh / não deu para gerar)

var _queue: Array[ItemData] = []
var _busy := false
var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D


## Ícone pronto, ou null (e começa a gerar). Conecte em `icon_ready` para redesenhar depois.
static func get_icon(data: ItemData) -> Texture2D:
	if data == null:
		return null
	if _cache.has(data):
		return _cache[data]
	var r := instance()
	if r != null:
		r._request(data)
	return null


## Redesenha `canvas` sempre que um ícone novo ficar pronto.
static func redraw_on_ready(canvas: CanvasItem) -> void:
	var r := instance()
	if r != null:
		r.icon_ready.connect(canvas.queue_redraw.unbind(1))


## Apaga o ícone guardado (ex.: mudou o ângulo em tempo de jogo). Sem argumento = todos.
static func clear_cache(data: ItemData = null) -> void:
	if data == null:
		_cache.clear()
	else:
		_cache.erase(data)


static func instance() -> ItemIconRenderer:
	if is_instance_valid(_instance):
		return _instance
	if Engine.is_editor_hint():
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	_instance = ItemIconRenderer.new()
	_instance.name = "ItemIconRenderer"
	tree.root.add_child.call_deferred(_instance)
	return _instance


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # funciona com o jogo pausado (inventário aberto)
	_build_stage()
	if not _queue.is_empty():
		_render_queue()


func _request(data: ItemData) -> void:
	if _queue.has(data):
		return
	_queue.append(data)
	if is_inside_tree() and not _busy:
		_render_queue()


# ---------------------------------------------------------------- estúdio de foto

func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true          # não enxerga (nem aparece) no mundo do jogo
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i.ONE * PIXELS_PER_CELL
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.78, 0.74)
	env.ambient_light_energy = 0.7
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key := DirectionalLight3D.new()       # luz principal (de cima, pela esquerda)
	key.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	key.light_energy = 1.2
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()       # contraluz fraca para destacar a borda
	rim.rotation_degrees = Vector3(-20.0, 150.0, 0.0)
	rim.light_energy = 0.4
	_viewport.add_child(rim)

	_pivot = Node3D.new()
	_viewport.add_child(_pivot)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_viewport.add_child(_camera)


func _render_queue() -> void:
	_busy = true
	while not _queue.is_empty():
		var data: ItemData = _queue.pop_front()
		if _cache.has(data):
			continue
		_cache[data] = await _render(data)
		icon_ready.emit(data)
	_busy = false


func _render(data: ItemData) -> Texture2D:
	var scene := data.get_world_scene()
	if scene == null:
		return null
	# Copia só as meshes: sem física, sem scripts rodando.
	var source := scene.instantiate()
	for c in _pivot.get_children():
		c.free()
	_copy_meshes(source, Transform3D.IDENTITY, true)
	source.free()
	if _pivot.get_child_count() == 0:
		return null

	_pivot.basis = Basis.from_euler(data.icon_rotation * (PI / 180.0))
	var bounds := _view_bounds()
	var px := _photo_size(data.size)
	var aspect := float(px.x) / float(px.y)
	var center := bounds.get_center()
	_camera.size = maxf(bounds.size.y, bounds.size.x / aspect) * MARGIN / maxf(data.icon_zoom, 0.01)
	_camera.position = Vector3(center.x, center.y, bounds.end.z + 1.0)
	_camera.near = 0.01
	_camera.far = bounds.size.z + 2.0

	_viewport.size = px
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _viewport.get_texture().get_image()
	for c in _pivot.get_children():
		c.free()
	if img == null or img.is_empty():
		return null   # ex.: rodando sem tela (headless)
	return ImageTexture.create_from_image(img)


## Recria as MeshInstance3D da cena dentro do pivô, já com a transformação acumulada.
func _copy_meshes(node: Node, xf: Transform3D, is_root: bool) -> void:
	var here := xf
	if node is Node3D and not is_root:
		here = xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).visible and (node as MeshInstance3D).mesh != null:
		var src := node as MeshInstance3D
		var mi := MeshInstance3D.new()
		mi.mesh = src.mesh
		mi.material_override = src.material_override
		for i in src.get_surface_override_material_count():
			mi.set_surface_override_material(i, src.get_surface_override_material(i))
		mi.transform = here
		_pivot.add_child(mi)
	for c in node.get_children():
		_copy_meshes(c, here, false)


## Caixa que envolve todas as meshes, no espaço da câmera (que olha para -Z).
func _view_bounds() -> AABB:
	var first := true
	var box := AABB()
	for mi: MeshInstance3D in _pivot.get_children():
		var aabb := mi.mesh.get_aabb()
		var to_view := _pivot.transform * mi.transform
		for i in 8:
			var p := to_view * aabb.get_endpoint(i)
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box


## Tamanho da foto no formato do item (2x1 -> 256x128), limitado a MAX_PIXELS.
func _photo_size(cells: Vector2i) -> Vector2i:
	var s := Vector2(maxi(cells.x, 1), maxi(cells.y, 1)) * PIXELS_PER_CELL
	var k := minf(1.0, MAX_PIXELS / maxf(s.x, s.y))
	return Vector2i((s * k).round())
