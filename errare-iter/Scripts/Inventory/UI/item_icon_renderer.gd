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

## Resolução final por célula do grid.
const PIXELS_PER_CELL := 128
## Lado máximo do ícone final (itens grandes).
const MAX_PIXELS := 512
## A foto é tirada maior que o ícone e depois recortada (melhor qualidade).
const SUPERSAMPLE := 2
## Folga do enquadramento da câmera (grande de propósito: o recorte acerta o tamanho depois).
const CAMERA_MARGIN := 1.4
## Folga em volta do objeto no ícone final (1.0 = encostado na borda).
const MARGIN := 1.1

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
	# A câmera "teleporta" a cada foto: com interpolação de física ela seria desenhada na posição
	# antiga por 1 frame (foto errada). Desliga para este node e todos os filhos.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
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
	copy_meshes(source, _pivot)
	source.free()
	if _pivot.get_child_count() == 0:
		return null

	_pivot.basis = Basis.from_euler(data.icon_rotation * (PI / 180.0))
	var bounds := meshes_bounds(_pivot, _pivot.transform)
	var px := _photo_size(data.size)
	var shot := px * SUPERSAMPLE
	var aspect := float(px.x) / float(px.y)
	var center := bounds.get_center()
	# Enquadramento folgado; o tamanho certo vem do recorte em _crop_to_object.
	_camera.size = maxf(bounds.size.y, bounds.size.x / aspect) * CAMERA_MARGIN
	_camera.position = Vector3(center.x, center.y, bounds.end.z + 1.0)
	_camera.near = 0.01
	_camera.far = bounds.size.z + 2.0
	_camera.reset_physics_interpolation()
	_pivot.reset_physics_interpolation()

	_viewport.size = shot
	await get_tree().process_frame   # deixa tamanho/câmera serem aplicados antes da foto
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _viewport.get_texture().get_image()
	for c in _pivot.get_children():
		c.free()
	if img == null or img.is_empty():
		return null   # ex.: rodando sem tela (headless)
	img = _crop_to_object(img, px, data.icon_zoom)
	return ImageTexture.create_from_image(img) if img != null else null


## Recorta a foto nos pixels visíveis do objeto e encaixa no formato do item, centralizado.
## Assim o objeto sempre preenche o ícone, não importa como a câmera enquadrou.
func _crop_to_object(img: Image, px: Vector2i, zoom: float) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	var used := img.get_used_rect()   # retângulo dos pixels não transparentes
	if used.size.x <= 0 or used.size.y <= 0:
		return null
	var aspect := float(px.x) / float(px.y)
	var box := Vector2(used.size)
	if box.x / box.y > aspect:
		box.y = box.x / aspect
	else:
		box.x = box.y * aspect
	box *= MARGIN / maxf(zoom, 0.01)
	var out_size := Vector2i(box.ceil()).max(Vector2i.ONE)
	var out := Image.create_empty(out_size.x, out_size.y, false, Image.FORMAT_RGBA8)
	# Centraliza o objeto. Com zoom > 1 o destino pode ficar negativo: recorta a sobra.
	var dst := Vector2i(((Vector2(out_size) - Vector2(used.size)) * 0.5).round())
	var src := used
	if dst.x < 0:
		src.position.x -= dst.x
		src.size.x += 2 * dst.x
		dst.x = 0
	if dst.y < 0:
		src.position.y -= dst.y
		src.size.y += 2 * dst.y
		dst.y = 0
	out.blit_rect(img, src, dst)
	out.resize(px.x, px.y, Image.INTERPOLATE_LANCZOS)
	return out


## Recria as MeshInstance3D de `source` dentro de `into` (só o visual: sem física nem scripts).
## Usado também pelo ItemModelPreview (modelo girando na lore).
static func copy_meshes(source: Node, into: Node3D) -> void:
	_copy_meshes_rec(source, Transform3D.IDENTITY, true, into)


static func _copy_meshes_rec(node: Node, xf: Transform3D, is_root: bool, into: Node3D) -> void:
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
		into.add_child(mi)
	for c in node.get_children():
		_copy_meshes_rec(c, here, false, into)


## Caixa que envolve as meshes filhas de `holder`, vista através de `view` (a transformação
## aplicada a elas). Para a câmera do ícone, `view` = transformação do pivô.
static func meshes_bounds(holder: Node3D, view: Transform3D = Transform3D.IDENTITY) -> AABB:
	var first := true
	var box := AABB()
	for mi in holder.get_children():
		if not mi is MeshInstance3D:
			continue
		var aabb: AABB = mi.mesh.get_aabb()
		var to_view: Transform3D = view * mi.transform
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
