@tool
class_name WaterVolume
extends CSGBox3D
## Volume de água nadável. Arraste a cena water_volume.tscn para o nível e mude o Size.
##
## • O player nada dentro da área (grupo "water_area"): anda para onde olha, pulo sobe, agachar desce.
## • Câmera debaixo d'água: tela ondulada + tinta + neblina (a neblina precisa de Volumetric Fog
##   ligado no WorldEnvironment).
## • Sons opcionais ao entrar/sair.
## Baseado no WaterMaker3D do SimpleFPSController (CC0).

@export_group("Aparência")
@export var water_texture_move_speed := Vector3(0.0025, 0.0025, 0.0025)
@export var water_texture_uv_scale := 0.04
@export var water_color := Color(0.31, 0.54, 0.87, 0.39)

@export_group("Debaixo d'água")
## Cor da neblina dentro da água.
@export var fog_color := Color(0.0, 0.043, 0.157)
## Até que distância da câmera a neblina some (para não tampar tudo).
@export_range(0.0, 250.0) var fog_fade_dist := 5.0
## Tinta da tela quando a câmera está submersa (alfa = força).
@export var underwater_tint := Color(0.05, 0.2, 0.35, 0.35)
## Força da ondulação da tela.
@export_range(0.0, 0.1, 0.001) var ripple_strength := 0.02

@export_group("Sons")
@export var enter_sound: AudioStream
@export var exit_sound: AudioStream
@export var sound_volume_db := 0.0
## Só toca para corpos do grupo "Player" (desligado = qualquer corpo que entrar).
@export var only_player_sounds := true

@export_group("Física")
## Camadas que a água detecta (a do player precisa estar marcada).
@export_flags_3d_physics var detect_mask: int = 1:
	set(value):
		detect_mask = value
		if is_node_ready():
			%SwimmableArea3D.collision_mask = value

static var _last_frame_drew_underwater: int = -999


func _ready() -> void:
	process_priority = 999   # roda depois da câmera se mexer
	%SwimmableArea3D.collision_mask = detect_mask
	if not Engine.is_editor_hint():
		%SwimmableArea3D.body_entered.connect(_on_body.bind(true))
		%SwimmableArea3D.body_exited.connect(_on_body.bind(false))


func _on_body(body: Node3D, entered: bool) -> void:
	if only_player_sounds and not body.is_in_group(&"Player"):
		return
	var stream := enter_sound if entered else exit_sound
	if stream == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = sound_volume_db
	add_child(p)
	p.global_position = body.global_position
	p.finished.connect(p.queue_free)
	p.play()


func _is_camera_underwater() -> bool:
	var camera := get_viewport().get_camera_3d() if get_viewport() else null
	if camera == null:
		return false
	var aabb := global_transform * get_aabb().grow(0.025)
	if not aabb.has_point(camera.global_position):
		return false
	if _last_frame_drew_underwater == Engine.get_process_frames():
		return false   # duas águas sobrepostas: desenha só uma vez
	var cast: ShapeCast3D = %CameraPosShapeCast3D
	cast.global_position = camera.global_position
	cast.force_shapecast_update()
	for i in cast.get_collision_count():
		if cast.get_collider(i) == %SwimmableArea3D:
			return true
	return false


func _process(delta: float) -> void:
	if %CollisionShape3D.shape.size != size:
		%CollisionShape3D.shape.size = size
	if material is StandardMaterial3D:
		if not Engine.is_editor_hint():
			material.uv1_offset += water_texture_move_speed * delta
		material.uv1_scale = Vector3.ONE * water_texture_uv_scale
		material.albedo_color = water_color
	var fog: FogVolume = %FogVolume
	fog.material.set_shader_parameter("albedo", fog_color)
	fog.material.set_shader_parameter("emission", fog_color)
	fog.size = size
	fog.fade_distance = fog_fade_dist
	if Engine.is_editor_hint():
		return
	var overlay: CanvasItem = %WaterRippleOverlay
	if _is_camera_underwater():
		overlay.visible = true
		overlay.material.set_shader_parameter("tint", underwater_tint)
		overlay.material.set_shader_parameter("ripple_strength", ripple_strength)
		fog.material.set_shader_parameter("edge_fade", 0.1)
		_last_frame_drew_underwater = Engine.get_process_frames()
	else:
		overlay.visible = false
		fog.material.set_shader_parameter("edge_fade", 1.1)
