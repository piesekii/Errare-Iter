class_name HitReactionModifier
extends SkeletonModifier3D
## Reação procedural ao hit (Plano B): o osso atingido recebe um "tranco" que volta como uma mola
## (com overshoot), e uma onda atrasada e atenuada passa pelos ossos vizinhos (coluna, pescoço, cabeça...).
##
## Precisa ser filho do Skeleton3D (o HurtboxGenerator cria sozinho em jogo).
## Godot 4.3+. Se a AnimationPlayer do inimigo roda em Physics, ajuste também o
## `modifier_callback_mode_process` do Skeleton3D para Physics (evita tremida).

@export var hit_receiver: HitReceiver
@export var profile: HitReactionProfile

var _r: Dictionary = {}        # idx -> Vector3  deslocamento angular (vetor eixo*ângulo, espaço do esqueleto)
var _v: Dictionary = {}        # idx -> Vector3  velocidade angular
var _pending: Array = []       # impulsos atrasados: {time, idx, vec}
var _order: Array = []         # [{idx, leaders: PackedInt32Array}] na ordem de processamento
var _applied: Dictionary = {}  # idx -> [base_pos, base_rot, applied_pos, applied_rot]


func _ready() -> void:
	if profile == null:
		profile = HitReactionProfile.new()
	var skel := get_skeleton()
	if skel == null:
		push_warning("HitReactionModifier precisa ser filho de um Skeleton3D.")
		return
	_build_order(skel)
	if hit_receiver:
		hit_receiver.hit_received.connect(_on_hit_received)


func _build_order(skel: Skeleton3D) -> void:
	_order.clear()
	for base: String in HitReactionProfile.ORDER:
		var sides: Array = ["l", "r"] if base.contains("{s}") else [""]
		for side: String in sides:
			var bone_name := base.replace("{s}", side)
			var idx := skel.find_bone(bone_name)
			if idx < 0:
				continue
			var leaders := PackedInt32Array()
			for leader_name in profile.get_leaders(bone_name):
				var li := skel.find_bone(leader_name)
				if li >= 0:
					leaders.append(li)
			_order.append({"idx": idx, "leaders": leaders})


# ---------------------------------------------------------------- entrada do hit

func _on_hit_received(hit: HitData) -> void:
	var skel := get_skeleton()
	if skel == null or profile == null:
		return

	# Tudo no espaço do esqueleto.
	var inv := skel.global_transform.affine_inverse()
	var p := inv * hit.point
	var d := (inv.basis * hit.direction).normalized()

	var bone := String(hit.hit_bone)
	if bone.is_empty() or skel.find_bone(bone) < 0:
		bone = _nearest_hit_bone(skel, p)  # alvo sem hurtbox por osso: usa o osso mais próximo
	if bone.is_empty():
		return

	var chain := profile.get_chain(bone)
	if chain.is_empty():
		return

	var strength := clampf(hit.knockback.length() / maxf(profile.reference_force, 0.01),
			profile.min_strength, profile.max_strength)
	var peak := deg_to_rad(profile.base_angle_deg) * strength \
			* profile.region_intensity(profile.get_region(bone))

	for i in chain.size():
		var e: Array = chain[i]
		var idx := skel.find_bone(e[0])
		if idx < 0:
			continue
		var weight: float = e[1] * (profile.propagation_strength if i > 0 else 1.0)
		var delay: float = e[2] * profile.propagation_delay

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
	# Pose "estalada" no instante do impacto (aparece congelada durante o hitstop) e depois volta na mola.
	var r: Vector3 = _r.get(idx, Vector3.ZERO) + vec
	var max_r := deg_to_rad(profile.max_angle_deg)
	if r.length() > max_r:
		r = r.normalized() * max_r
	_r[idx] = r
	if not _v.has(idx):
		_v[idx] = Vector3.ZERO


func _nearest_hit_bone(skel: Skeleton3D, p: Vector3) -> String:
	var best := ""
	var best_d := INF
	for base: String in HitReactionProfile.CHAINS.keys():
		var sides: Array = ["l", "r"] if base.contains("{s}") else [""]
		for side: String in sides:
			var bone_name := base.replace("{s}", side)
			var idx := skel.find_bone(bone_name)
			if idx < 0:
				continue
			var dist := skel.get_bone_global_pose(idx).origin.distance_squared_to(p)
			if dist < best_d:
				best_d = dist
				best = bone_name
	return best


# ---------------------------------------------------------------- simulação (tempo do jogo, respeita hitstop)

func _process(delta: float) -> void:
	if profile == null:
		return
	_tick_pending(delta)
	if _r.is_empty():
		return

	var w := TAU * profile.frequency_hz
	var k := w * w
	var c := 2.0 * profile.damping_ratio * w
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
