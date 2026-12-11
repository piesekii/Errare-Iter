@tool
class_name DetectionComponent
extends Node3D
## Visão + audição + barra de awareness.
## Este nó É o "olho": posicione-o na altura da cabeça do inimigo.
## A frente é -Z (rotaciona junto com o pai).
##
## @tool: só o desenho de debug roda no editor; a detecção em si só roda no jogo.
## Debug: amarelo = visão em pé | laranja = visão com o player agachado | ciano = audição.

signal spotted
signal lost

const _DEBUG_SEGMENTS := 48
const _COLOR_VISION := Color(1.0, 0.85, 0.1)
const _COLOR_CROUCH := Color(1.0, 0.45, 0.1)
const _COLOR_HEARING := Color(0.2, 0.8, 1.0)

@export var enabled: bool = true
@export var can_see: bool = true:
	set(v):
		can_see = v
		_redraw()
@export var can_hear: bool = true:
	set(v):
		can_hear = v
		_redraw()

@export_group("Ranges")
## Distância máxima de visão (player em pé).
@export var vision_range: float = 12.0:
	set(v):
		vision_range = v
		_redraw()
## Ângulo total do cone de visão, em graus.
@export_range(10.0, 360.0) var vision_angle: float = 90.0:
	set(v):
		vision_angle = v
		_redraw()
## Agachado, o alcance de visão é multiplicado por isso.
@export_range(0.1, 1.0) var crouch_range_multiplier: float = 0.5:
	set(v):
		crouch_range_multiplier = v
		_redraw()
## Distância em que ele "ouve" o player se movendo.
@export var hearing_range: float = 4.0:
	set(v):
		hearing_range = v
		_redraw()

@export_group("Timing")
## Segundos (aprox.) para detectar o player à vista.
@export var detection_time: float = 0.6
## Segundos sem perceber o player até desistir da perseguição.
@export var lose_player_time: float = 4.0
## Quão rápido o tempo "sem ver" corre depois que ele já detectou (2 = o dobro).
@export var lose_decay_speed: float = 2.0
## Quão rápido a barra desce quando ele ainda não detectou e parou de perceber.
@export var awareness_decay: float = 0.5

@export_group("Fill Multipliers")
## Quão rápido a barra enche com o player agachado na visão.
@export var vision_crouched_multiplier: float = 0.65
## Quão rápido a barra enche com o player em pé na visão.
@export var vision_standing_multiplier: float = 1.0
## Quão rápido a barra enche com o player agachado na audição.
@export var hearing_crouched_multiplier: float = 0.25
## Quão rápido a barra enche com o player em pé na audição.
@export var hearing_standing_multiplier: float = 0.65
## true: stealth maior = detecção mais lenta (divide). false: stealth maior = detecção mais rápida (multiplica).
@export var higher_stealth_is_better: bool = true
## Velocidade mínima do player para fazer barulho.
@export var min_noise_speed: float = 0.5

@export_group("Targeting")
## Altura do "alvo" no player (em pé / agachado).
@export var player_target_height: float = 1.0
@export var player_crouch_target_height: float = 0.5
## Camadas que bloqueiam a visão (paredes, cenário). NÃO inclua a camada do player.
@export_flags_3d_physics var vision_block_mask: int = 1

@export_group("Debug")
## Desenha os alcances (no editor e no jogo). Atravessa paredes para ficar sempre visível.
@export var show_debug_ranges: bool = false:
	set(v):
		show_debug_ranges = v
		_redraw()
@export_tool_button("Mostrar/Esconder ranges", "Search") var toggle_debug_ranges: Callable = _toggle_debug_ranges

## Definido pelo dono (Enemy).
var target: Player
var awareness: float = 0.0          # 0.0 = não notou | 1.0 = detectou
var detected: bool = false
var time_since_seen: float = 0.0

var _debug_mesh: MeshInstance3D


func _ready() -> void:
	_redraw()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not enabled or target == null:
		return

	var crouching: bool = target.is_crouching
	var dist := global_position.distance_to(target.global_position)
	var sees := can_see and _can_see_target(crouching)
	var hears := can_hear and _can_hear_target(dist)

	if sees or hears:
		time_since_seen = 0.0
		if detected:
			awareness = 1.0   # renovou a detecção
		else:
			# Quanto mais perto, mais rápido enche
			var closeness := 1.0 - clampf(dist / vision_range, 0.0, 1.0)
			var rate := 1.0 + closeness * 2.0

			if sees:
				rate *= vision_crouched_multiplier / maxf(target.stealth, 0.1) if crouching else vision_standing_multiplier
			else:
				rate *=  maxf(hearing_crouched_multiplier / target.stealth, 0.1) if crouching else hearing_standing_multiplier / maxf(target.stealth, 0.1)
			rate *= _stealth_factor()
			awareness = minf(awareness + (delta / detection_time) * rate, 1.0)
	else:
		if detected:
			# Já detectou: a barra desce junto com o tempo de "desistir"
			time_since_seen += delta * lose_decay_speed
			awareness = clampf(1.0 - time_since_seen / lose_player_time, 0.0, 1.0)
		else:
			awareness = maxf(awareness - (delta / detection_time) * awareness_decay, 0.0)

	if not detected and awareness >= 1.0:
		_set_detected(true)
	elif detected and time_since_seen >= lose_player_time:
		_set_detected(false)


## Força a detecção (ex.: ao tomar dano).
func alert() -> void:
	time_since_seen = 0.0
	awareness = 1.0
	if not detected:
		_set_detected(true)


func _set_detected(value: bool) -> void:
	detected = value
	time_since_seen = 0.0
	awareness = 1.0 if value else 0.0
	if value:
		spotted.emit()
	else:
		lost.emit()


func _stealth_factor() -> float:
	var s := maxf(target.stealth, 0.1)
	return 1.0 / s if higher_stealth_is_better else s


func _can_see_target(crouching: bool) -> bool:
	var range_now := vision_range
	if crouching:
		range_now *= crouch_range_multiplier

	var eye := global_position
	var target_h := player_crouch_target_height if crouching else player_target_height
	var aim := target.global_position + Vector3.UP * target_h

	# 1) Alcance
	if eye.distance_to(aim) > range_now:
		return false

	# 2) Cone de visão (ignora altura)
	var forward := -global_basis.z
	forward.y = 0.0
	var to_target := aim - eye
	to_target.y = 0.0
	if to_target.length_squared() > 0.0001 and forward.length_squared() > 0.0001:
		var cos_half := cos(deg_to_rad(vision_angle * 0.5))
		if forward.normalized().dot(to_target.normalized()) < cos_half:
			return false

	# 3) Linha de visão (paredes bloqueiam)
	var exclude: Array[RID] = []
	var owner_body := get_parent()
	if owner_body is CollisionObject3D:
		exclude.append(owner_body.get_rid())
	var query := PhysicsRayQueryParameters3D.create(eye, aim, vision_block_mask, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider == target


func _can_hear_target(dist: float) -> bool:
	var flat_speed := Vector2(target.velocity.x, target.velocity.z).length()
	if flat_speed < min_noise_speed:
		return false   # parado não faz barulho
	return dist <= hearing_range


# ---------------------------------------------------------------- debug

func _toggle_debug_ranges() -> void:
	show_debug_ranges = not show_debug_ranges


## Redesenha os alcances. Chamado sempre que um valor de range muda.
func _redraw() -> void:
	if not is_inside_tree():
		return
	if not show_debug_ranges or not (can_see or can_hear):
		if _debug_mesh != null:
			_debug_mesh.visible = false
		return
	_ensure_debug_mesh()
	var im := _debug_mesh.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	if can_see:
		_draw_fan(im, vision_range, _COLOR_VISION)
		_draw_fan(im, vision_range * crouch_range_multiplier, _COLOR_CROUCH)
	if can_hear:
		_draw_circle(im, hearing_range, _COLOR_HEARING)
	im.surface_end()
	_debug_mesh.visible = true


## Malha interna (não aparece na árvore e não é salva na cena).
func _ensure_debug_mesh() -> void:
	if _debug_mesh != null and is_instance_valid(_debug_mesh):
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	_debug_mesh = MeshInstance3D.new()
	_debug_mesh.mesh = ImmediateMesh.new()
	_debug_mesh.material_override = mat
	_debug_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_debug_mesh, false, Node.INTERNAL_MODE_BACK)


## Cone de visão achatado (a detecção também ignora a altura no ângulo).
func _draw_fan(im: ImmediateMesh, radius: float, color: Color) -> void:
	if vision_angle >= 359.9:
		_draw_circle(im, radius, color)
		return
	var half := deg_to_rad(vision_angle * 0.5)
	var segments := maxi(4, int(_DEBUG_SEGMENTS * vision_angle / 360.0))
	var prev := _dir(-half) * radius
	_line(im, Vector3.ZERO, prev, color)
	for i in range(1, segments + 1):
		var p := _dir(lerpf(-half, half, float(i) / segments)) * radius
		_line(im, prev, p, color)
		prev = p
	_line(im, prev, Vector3.ZERO, color)


func _draw_circle(im: ImmediateMesh, radius: float, color: Color) -> void:
	var prev := _dir(0.0) * radius
	for i in range(1, _DEBUG_SEGMENTS + 1):
		var p := _dir(TAU * float(i) / _DEBUG_SEGMENTS) * radius
		_line(im, prev, p, color)
		prev = p


## Direção local girada em torno de Y a partir da frente (-Z).
func _dir(angle: float) -> Vector3:
	return Vector3(-sin(angle), 0.0, -cos(angle))


func _line(im: ImmediateMesh, a: Vector3, b: Vector3, color: Color) -> void:
	im.surface_set_color(color)
	im.surface_add_vertex(a)
	im.surface_set_color(color)
	im.surface_add_vertex(b)
