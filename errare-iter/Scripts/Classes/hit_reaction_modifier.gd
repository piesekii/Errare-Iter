@tool
class_name HitReactionModifier
extends SkeletonModifier3D
## Reação procedural ao hit (Plano B): o osso atingido recebe um "tranco" que volta como uma mola
## (com overshoot), e uma onda atrasada e atenuada passa pelos ossos vizinhos (coluna, pescoço, cabeça...).
##
## Precisa ser filho do Skeleton3D. O HurtboxGenerator cria sozinho em jogo; se você já colocou este nó
## na cena (para usar o Debug no editor), o gerador reaproveita ele.
##
## DEBUG (editor): escolha osso, direção e força no grupo "Debug" e clique em "Golpear".
## Funciona com a cena aberta, sem rodar o jogo. Ajuste o HitReactionProfile e golpeie de novo
## (ou ligue "Repetir") para ver a mudança na hora.
## Godot 4.3+. Se a AnimationPlayer do inimigo roda em Physics, ajuste também o
## `modifier_callback_mode_process` do Skeleton3D para Physics (evita tremida).

@export var hit_receiver: HitReceiver:
	set(v):
		if hit_receiver != null and hit_receiver.hit_received.is_connected(_on_hit_received):
			hit_receiver.hit_received.disconnect(_on_hit_received)
		hit_receiver = v
		if v != null and is_inside_tree() and not Engine.is_editor_hint():
			v.hit_received.connect(_on_hit_received)
@export var profile: HitReactionProfile

enum DebugDir { FRENTE, TRAS, ESQUERDA, DIREITA, CIMA, BAIXO, PERSONALIZADO }

@export_group("Debug (editor)")
## Osso atingido no teste.
@export var debug_bone: StringName = &"spine_02.x"
## De onde vem o golpe, em relação à frente do inimigo (-Z da raiz da cena).
## FRENTE = atacante na frente, empurra o corpo para trás.
@export var debug_direction: DebugDir = DebugDir.FRENTE:
	set(v):
		debug_direction = v
		notify_property_list_changed()
## Direção do empurrão no espaço da raiz da cena (só em PERSONALIZADO). Ex.: (0, 0, 1) = para trás.
@export var debug_custom_direction: Vector3 = Vector3(0, 0, 1)
## Força do golpe (= tamanho do knockback). O perfil usa reference_force como golpe "normal".
@export_range(0.0, 30.0, 0.1, "or_greater") var debug_force: float = 6.0
## Golpeia de novo a cada debug_loop_interval segundos (para ajustar o perfil vendo o resultado).
@export var debug_loop: bool = false
@export_range(0.2, 5.0, 0.05) var debug_loop_interval: float = 1.2
## Mostra o ponto do impacto e uma seta na direção do empurrão.
@export var debug_show_marker: bool = true:
	set(v):
		debug_show_marker = v
		if _marker:
			_marker.visible = v
@export_tool_button("Golpear", "Play") var _btn_hit = debug_hit
@export_tool_button("Golpe aleatório", "RandomNumberGenerator") var _btn_random = debug_random_hit
@export_tool_button("Parar / zerar", "Stop") var _btn_reset = debug_reset

var _r: Dictionary = {}        # idx -> Vector3  deslocamento angular (vetor eixo*ângulo, espaço do esqueleto)
var _v: Dictionary = {}        # idx -> Vector3  velocidade angular
var _pending: Array = []       # impulsos atrasados: {time, idx, vec}
var _order: Array = []         # [{idx, leaders: PackedInt32Array}] na ordem de processamento
var _applied: Dictionary = {}  # idx -> [base_pos, base_rot, applied_pos, applied_rot]
var _default_profile: HitReactionProfile
var _loop_t := 0.0
var _marker: MeshInstance3D


func _ready() -> void:
	if not Engine.is_editor_hint() and profile == null:
		profile = HitReactionProfile.new()
	var skel := get_skeleton()
	if skel == null:
		push_warning("HitReactionModifier precisa ser filho de um Skeleton3D.")
		return
	_build_order(skel)
	if hit_receiver and not Engine.is_editor_hint() and not hit_receiver.hit_received.is_connected(_on_hit_received):
		hit_receiver.hit_received.connect(_on_hit_received)


## Perfil em uso. No editor, sem perfil, usa um padrão sem gravar na cena.
func _prof() -> HitReactionProfile:
	if profile != null:
		return profile
	if _default_profile == null:
		_default_profile = HitReactionProfile.new()
	return _default_profile


func _build_order(skel: Skeleton3D) -> void:
	var prof := _prof()
	_order.clear()
	for base: String in HitReactionProfile.ORDER:
		var sides: Array = ["l", "r"] if base.contains("{s}") else [""]
		for side: String in sides:
			var bone_name := base.replace("{s}", side)
			var idx := skel.find_bone(bone_name)
			if idx < 0:
				continue
			var leaders := PackedInt32Array()
			for leader_name in prof.get_leaders(bone_name):
				var li := skel.find_bone(leader_name)
				if li >= 0:
					leaders.append(li)
			_order.append({"idx": idx, "leaders": leaders})


# ---------------------------------------------------------------- entrada do hit

func _on_hit_received(hit: HitData) -> void:
	apply_hit(hit.point, hit.direction, hit.knockback.length(), hit.hit_bone)


## Aplica uma reação: ponto e direção em coordenadas globais, força = tamanho do knockback.
## `bone_name` vazio = osso mais próximo do ponto.
func apply_hit(point: Vector3, direction: Vector3, force: float, bone_name: StringName = &"") -> void:
	var skel := get_skeleton()
	var prof := _prof()
	if skel == null:
		return
	if _order.is_empty():
		_build_order(skel)

	# Tudo no espaço do esqueleto.
	var inv := skel.global_transform.affine_inverse()
	var p := inv * point
	var d := (inv.basis * direction).normalized()

	var bone := String(bone_name)
	if bone.is_empty() or skel.find_bone(bone) < 0:
		bone = _nearest_hit_bone(skel, p)  # alvo sem hurtbox por osso: usa o osso mais próximo
	if bone.is_empty():
		return

	var chain := prof.get_chain(bone)
	if chain.is_empty():
		return

	var strength := clampf(force / maxf(prof.reference_force, 0.01),
			prof.min_strength, prof.max_strength)
	var peak := deg_to_rad(prof.base_angle_deg) * strength \
			* prof.region_intensity(prof.get_region(bone))

	for i in chain.size():
		var e: Array = chain[i]
		var idx := skel.find_bone(e[0])
		if idx < 0:
			continue
		var weight: float = e[1] * (prof.propagation_strength if i > 0 else 1.0)
		var delay: float = e[2] * prof.propagation_delay

		# Eixo = alavanca (junta -> ponto de impacto) x direção do golpe:
		# gira a junta de forma que o ponto atingido seja empurrado na direção do golpe.
		var lever := p - skel.get_bone_global_pose(idx).origin
		var axis := lever.cross(d)
		if axis.length_squared() < 0.000001:
			axis = Vector3.UP.cross(d)
			if axis.length_squared() < 0.000001:
				axis = Vector3.RIGHT
		var vec := axis.normalized() * peak * weight

		if delay <= 0.0:
			_apply_impulse(idx, vec)
		else:
			_pending.append({"time": delay, "idx": idx, "vec": vec})


func _apply_impulse(idx: int, vec: Vector3) -> void:
	var prof := _prof()
	# Pose "estalada" no instante do impacto (aparece congelada durante o hitstop) e depois volta na mola.
	var r: Vector3 = _r.get(idx, Vector3.ZERO) + vec
	var max_r := deg_to_rad(prof.max_angle_deg)
	if r.length() > max_r:
		r = r.normalized() * max_r
	_r[idx] = r
	if not _v.has(idx):
		_v[idx] = Vector3.ZERO


func _nearest_hit_bone(skel: Skeleton3D, p: Vector3) -> String:
	return _closest_of(skel, p, hittable_bones(skel))


## Ossos atingíveis (tabela CHAINS) que existem neste esqueleto.
func hittable_bones(skel: Skeleton3D) -> PackedStringArray:
	var out := PackedStringArray()
	if skel == null:
		return out
	for base: String in HitReactionProfile.CHAINS.keys():
		var sides: Array = ["l", "r"] if base.contains("{s}") else [""]
		for side: String in sides:
			var bone_name := base.replace("{s}", side)
			if skel.find_bone(bone_name) >= 0:
				out.append(bone_name)
	return out


func _closest_of(skel: Skeleton3D, p: Vector3, bones: PackedStringArray) -> String:
	var best := ""
	var best_d := INF
	for bone_name in bones:
		var dist := skel.get_bone_global_pose(skel.find_bone(bone_name)).origin.distance_squared_to(p)
		if dist < best_d:
			best_d = dist
			best = bone_name
	return best


# ---------------------------------------------------------------- simulação (tempo do jogo, respeita hitstop)

func _process(delta: float) -> void:
	var prof := _prof()
	if Engine.is_editor_hint() and debug_loop:
		_loop_t -= delta
		if _loop_t <= 0.0:
			_loop_t = debug_loop_interval
			debug_hit()
	_tick_pending(delta)
	if _r.is_empty():
		return

	var w := TAU * prof.frequency_hz
	var k := w * w
	var c := 2.0 * prof.damping_ratio * w
	var steps := clampi(ceili(delta * 120.0), 1, 8)
	var h := delta / steps

	for idx in _r.keys():
		var r: Vector3 = _r[idx]
		var v: Vector3 = _v[idx]
		for s in steps:
			v += (-k * r - c * v) * h
			r += v * h
		if r.length() < 0.0008 and v.length() < 0.02:
			_r.erase(idx)
			_v.erase(idx)
		else:
			_r[idx] = r
			_v[idx] = v


func _tick_pending(delta: float) -> void:
	for i in range(_pending.size() - 1, -1, -1):
		var item: Dictionary = _pending[i]
		item.time -= delta
		if item.time <= 0.0:
			_apply_impulse(item.idx, item.vec)
			_pending.remove_at(i)


# ---------------------------------------------------------------- aplicação na pose

func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	_restore_bases(skel)
	if _r.is_empty():
		return

	for e: Dictionary in _order:
		var idx: int = e.idx
		var leaders: PackedInt32Array = e.leaders
		var own: Vector3 = _r.get(idx, Vector3.ZERO)
		var moved := not own.is_zero_approx()
		if not moved:
			for l in leaders:
				if _r.has(l):
					moved = true
					break
		if not moved:
			continue

		var g := skel.get_bone_global_pose(idx)
		# 1) Segue os "líderes" (hierarquia que o GLB não exporta): gira em torno da junta de cada um.
		for l in leaders:
			if _r.has(l):
				g = _rotate_about(g, skel.get_bone_global_pose(l).origin, _r[l])
		# 2) Mola própria, em torno da própria junta.
		if not own.is_zero_approx():
			g = _rotate_about(g, g.origin, own)
		_write_pose(skel, idx, g)


## Gira a transform `g` por `rv` (vetor eixo*ângulo) em torno do ponto `pivot`.
func _rotate_about(g: Transform3D, pivot: Vector3, rv: Vector3) -> Transform3D:
	var angle := rv.length()
	if angle < 0.000001:
		return g
	var rot := Basis(rv / angle, angle)
	return Transform3D(rot * g.basis, pivot + rot * (g.origin - pivot))


## No Godot 4 a pose do osso é local ao pai (global = pai_global * pose).
func _write_pose(skel: Skeleton3D, idx: int, g: Transform3D) -> void:
	var parent := skel.get_bone_parent(idx)
	var parent_global := skel.get_bone_global_pose(parent) if parent >= 0 else Transform3D.IDENTITY
	var local := parent_global.affine_inverse() * g
	var rot := local.basis.orthonormalized().get_rotation_quaternion()
	_applied[idx] = [skel.get_bone_pose_position(idx), skel.get_bone_pose_rotation(idx), local.origin, rot]
	skel.set_bone_pose_position(idx, local.origin)
	skel.set_bone_pose_rotation(idx, rot)


## Ossos sem track na animação não são resetados pelo AnimationPlayer: devolve a pose original
## se ela ainda é exatamente a que nós escrevemos no frame anterior.
func _restore_bases(skel: Skeleton3D) -> void:
	for idx in _applied:
		var a: Array = _applied[idx]
		if skel.get_bone_pose_position(idx).is_equal_approx(a[2]) \
				and skel.get_bone_pose_rotation(idx).is_equal_approx(a[3]):
			skel.set_bone_pose_position(idx, a[0])
			skel.set_bone_pose_rotation(idx, a[1])
	_applied.clear()


# ---------------------------------------------------------------- debug (editor)

func _validate_property(property: Dictionary) -> void:
	if property.name == &"debug_custom_direction" and debug_direction != DebugDir.PERSONALIZADO:
		property.usage = PROPERTY_USAGE_STORAGE
	elif property.name == &"debug_bone" and Engine.is_editor_hint():
		var bones := hittable_bones(get_skeleton())
		if not bones.is_empty():
			if not bones.has(String(debug_bone)):
				bones.append(String(debug_bone))
			property.hint = PROPERTY_HINT_ENUM
			property.hint_string = ",".join(bones)


## Golpe de teste com os valores do grupo Debug.
func debug_hit() -> void:
	var skel := get_skeleton()
	if skel == null:
		push_warning("HitReactionModifier: precisa ser filho de um Skeleton3D.")
		return
	var idx := skel.find_bone(String(debug_bone))
	if idx < 0:
		push_warning("HitReactionModifier: osso '%s' não existe no esqueleto." % debug_bone)
		return
	var dir := _debug_world_direction()
	var point := _bone_mid_global(skel, idx) - dir * 0.05   # superfície do lado do atacante
	apply_hit(point, dir, debug_force, debug_bone)
	_draw_marker(point, dir)


## Sorteia osso, direção (fora PERSONALIZADO) e força, e golpeia.
func debug_random_hit() -> void:
	var bones := hittable_bones(get_skeleton())
	if bones.is_empty():
		return
	debug_bone = StringName(bones[randi() % bones.size()])
	debug_direction = (randi() % DebugDir.PERSONALIZADO) as DebugDir
	debug_force = snappedf(_prof().reference_force * randf_range(0.5, 2.0), 0.1)
	notify_property_list_changed()
	debug_hit()


## Para a reação e devolve a pose original.
func debug_reset() -> void:
	debug_loop = false
	_pending.clear()
	_r.clear()
	_v.clear()
	if _marker:
		_marker.visible = false
	notify_property_list_changed()


## Raiz da cena (o inimigo): a frente dele é -Z. Sem raiz 3D, usa o esqueleto.
func _debug_frame() -> Basis:
	var root: Node = owner
	if Engine.is_editor_hint() and is_inside_tree() and get_tree().edited_scene_root:
		root = get_tree().edited_scene_root
	if root is Node3D:
		return (root as Node3D).global_basis.orthonormalized()
	var skel := get_skeleton()
	return skel.global_basis.orthonormalized() if skel else Basis.IDENTITY


## Direção do EMPURRÃO em coordenadas globais.
func _debug_world_direction() -> Vector3:
	var local := Vector3.BACK
	match debug_direction:
		DebugDir.FRENTE: local = Vector3(0, 0, 1)     # vem da frente (-Z), empurra para trás
		DebugDir.TRAS: local = Vector3(0, 0, -1)
		DebugDir.ESQUERDA: local = Vector3(1, 0, 0)   # vem da esquerda dele (-X), empurra para +X
		DebugDir.DIREITA: local = Vector3(-1, 0, 0)
		DebugDir.CIMA: local = Vector3(0, -1, 0)
		DebugDir.BAIXO: local = Vector3(0, 1, 0)
		DebugDir.PERSONALIZADO:
			local = debug_custom_direction if not debug_custom_direction.is_zero_approx() else Vector3.BACK
	return (_debug_frame() * local).normalized()


## Meio do osso (entre a junta e o primeiro filho); sem filho, um pouco acima da junta.
func _bone_mid_global(skel: Skeleton3D, idx: int) -> Vector3:
	var g := skel.get_bone_global_pose(idx)
	var tip := g.origin + g.basis.y.normalized() * 0.1
	var kids := skel.get_bone_children(idx)
	if not kids.is_empty():
		tip = skel.get_bone_global_pose(kids[0]).origin
	return skel.global_transform * g.origin.lerp(tip, 0.5)


func _draw_marker(point: Vector3, dir: Vector3) -> void:
	if not debug_show_marker:
		return
	if _marker == null or not is_instance_valid(_marker):
		_marker = MeshInstance3D.new()
		_marker.name = "_DebugMarker"
		_marker.top_level = true
		_marker.mesh = ImmediateMesh.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		mat.vertex_color_use_as_albedo = true
		mat.render_priority = 10
		_marker.material_override = mat
		add_child(_marker, false, Node.INTERNAL_MODE_BACK)   # interno e sem owner: não é salvo na cena
	_marker.visible = true
	_marker.global_transform = Transform3D.IDENTITY
	var im := _marker.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var col := Color(1, 0.2, 0.1)
	var r := 0.06
	for axis in [[Vector3.RIGHT, Vector3.UP], [Vector3.UP, Vector3.BACK], [Vector3.RIGHT, Vector3.BACK]]:
		for i in 16:
			var a0 := TAU * i / 16.0
			var a1 := TAU * (i + 1) / 16.0
			im.surface_set_color(col)
			im.surface_add_vertex(point + (axis[0] * cos(a0) + axis[1] * sin(a0)) * r)
			im.surface_set_color(col)
			im.surface_add_vertex(point + (axis[0] * cos(a1) + axis[1] * sin(a1)) * r)
	# seta: do lado do atacante até o ponto, continuando na direção do empurrão
	var acol := Color(1, 0.85, 0.1)
	var start := point - dir * 0.5
	var tip := point + dir * 0.25
	im.surface_set_color(acol); im.surface_add_vertex(start)
	im.surface_set_color(acol); im.surface_add_vertex(tip)
	var side := dir.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized() * 0.07
	for s in [side, -side]:
		im.surface_set_color(acol); im.surface_add_vertex(tip)
		im.surface_set_color(acol); im.surface_add_vertex(tip - dir * 0.1 + s)
	im.surface_end()
