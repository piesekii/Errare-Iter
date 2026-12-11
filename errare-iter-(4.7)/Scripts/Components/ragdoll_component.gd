@tool
class_name RagdollComponent
extends Node
## Transforma o inimigo em ragdoll quando ele morre (marque `enabled`).
## Inspirado em "Improving ragdolls forever" (Lincoln Margison):
##  - limite suave: longe da pose neutra a junta endurece e freia aos poucos (não "bate" no limite);
##  - tensão leve: cada junta é puxada para uma pose neutra relaxada, o que dá peso ao corpo.
## Filho do Enemy. Os ossos físicos são criados pelo botão "Criar a partir das hurtboxes".

const META_GENERATED := &"ragdoll_generated"

## Virar ragdoll ao morrer. Desligado = o inimigo usa a animação de morte de sempre.
@export var enabled := true
## Vazio = primeiro Skeleton3D dentro do inimigo.
@export var skeleton: Skeleton3D
## Segundos que o corpo fica no mundo depois de virar ragdoll. <= 0 = fica para sempre.
@export var corpse_time := 10.0

@export_group("Impacto")
## Velocidade (m/s) somada ao osso atingido, na direção do golpe final.
@export var hit_impulse := 3.0
## Quanto do knockback do golpe final vira velocidade no osso atingido.
@export var knockback_multiplier := 1.0
## O corpo continua o movimento que a animação/corrida tinha no momento da morte.
@export var inherit_velocity := true

@export_group("Músculos")
## Pose neutra (relaxada) que as juntas buscam. Vazio = a pose do momento da morte.
@export var neutral_animation: StringName = &"neutral_animation"
## Momento da animação usado como pose neutra (segundos).
@export var neutral_time := 0.0
## Força da tensão que puxa cada junta para a pose neutra (baixa: a gravidade ainda manda).
@export var stiffness := 4.0
## Amortecimento das juntas (tira o "balanço de boneco de pano").
@export var damping := 0.6
## A partir deste ângulo de distância da pose neutra a junta endurece e freia: o "limite suave".
@export_range(1.0, 180.0) var soft_limit_deg := 35.0
@export var soft_limit_stiffness := 25.0
@export var soft_limit_damping := 4.0
## Quanto da força volta no osso pai (0 = só o filho; 1 = ação e reação iguais).
@export_range(0.0, 1.0) var reaction := 0.3
## Com todos os ossos mais lentos que isso (m/s) por settle_time, os músculos desligam e o corpo dorme.
@export var settle_speed := 0.08
@export var settle_time := 0.8

@export_group("Rig sem hierarquia (Auto-Rig Pro etc.)")
## Pai "de verdade" de cada osso físico, quando o GLB exporta os ossos soltos (sem hierarquia).
## "{s}" = lado (l/r). Onde o pai do esqueleto não é este, a junta é criada aqui em jogo.
## Vazio = usa só a hierarquia do esqueleto.
@export var logical_parents: Dictionary = {
	"spine_02.x": "spine_01.x", "spine_03.x": "spine_02.x", "neck.x": "spine_03.x", "head.x": "neck.x",
	"arm_stretch.{s}": "spine_03.x", "forearm_stretch.{s}": "arm_stretch.{s}", "hand.{s}": "forearm_stretch.{s}",
	"thigh_stretch.{s}": "spine_01.x", "leg_stretch.{s}": "thigh_stretch.{s}", "foot.{s}": "leg_stretch.{s}",
}
## Ossos que deformam a malha mas não têm osso físico: durante o ragdoll, seguem rígidos o osso indicado.
## "{s}" = lado (l/r). Ex.: quadril (root.x) segue a spine_01; o twist do braço segue o arm_stretch.
@export var followers: Dictionary = {
	"root.x": "spine_01.x", "shoulder.{s}": "spine_03.x",
	"c_arm_twist_offset.{s}": "arm_stretch.{s}", "thigh_twist.{s}": "thigh_stretch.{s}",
}

@export_group("Montagem (editor)")
## Camada dos ossos físicos. Fora da própria máscara = os ossos não colidem entre si.
@export_flags_3d_physics var ragdoll_layer := 16
## Com o que o ragdoll colide (cenário).
@export_flags_3d_physics var ragdoll_mask := 1
## kg/m³: massa de cada osso = volume das formas × densidade.
@export var density := 300.0
## Limites da junta cone criada para cada osso (ajuste por osso depois, no PhysicalBone3D).
@export var default_swing_deg := 30.0
@export var default_twist_deg := 10.0
@export_tool_button("Criar a partir das hurtboxes", "Add") var _btn_build = build_from_hurtboxes
@export_tool_button("Remover ossos físicos", "Remove") var _btn_clear = clear_physical_bones

var _sim: PhysicalBoneSimulator3D
var _bones: Array[PhysicalBone3D] = []
var _bone_idx: Dictionary = {}   # PhysicalBone3D -> índice do osso
var _parent_pb: Dictionary = {}  # PhysicalBone3D -> PhysicalBone3D pai
var _neutral: Dictionary = {}    # PhysicalBone3D -> Quaternion (rotação relativa ao pai, pose neutra)
var _prev_pos: Dictionary = {}   # PhysicalBone3D -> Vector3 (mundo)
var _velocity: Dictionary = {}   # PhysicalBone3D -> Vector3
var _ragdolling := false
var _muscles := false
var _settle_t := 0.0
var _custom_joint: Array[PhysicalBone3D] = []   # ossos que ganham junta criada aqui (pai lógico)
var _joints: Array[Joint3D] = []
var _follow: Array = []          # [{bone, leader, offset: Transform3D}] na ordem raiz -> ponta
var _follow_mod: SkeletonModifier3D


## Roda depois do PhysicalBoneSimulator3D: faz os seguidores acompanharem os ossos físicos.
class _FollowModifier extends SkeletonModifier3D:
	var comp
	func _process_modification() -> void:
		if comp != null:
			comp._apply_followers()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_autofill()
	_cache_bones()


func is_ragdolling() -> bool:
	return _ragdolling


# ---------------------------------------------------------------- em jogo

## Chamado pelo Enemy ao morrer. Retorna false se não há ossos físicos (o Enemy usa a animação de morte).
func start(hit: HitData = null) -> bool:
	if _ragdolling:
		return true
	if _sim == null or _bones.is_empty():
		push_warning("RagdollComponent: sem PhysicalBone3D; use 'Criar a partir das hurtboxes' no editor.")
		return false

	var enemy := get_parent() as Enemy
	var anim: AnimationPlayer = enemy.animation_player if enemy else null
	_build_neutral(anim)   # antes de pausar: a pose de agora pode ser a neutra

	# Ninguém mais mexe no esqueleto: animação congela, IK/reação desligam.
	if anim:
		anim.pause()
	for c in skeleton.get_children():
		if c is SkeletonModifier3D and c != _sim:
			(c as SkeletonModifier3D).active = false

	_capture_followers()
	_sim.active = true
	_sim.influence = 1.0
	_sim.physical_bones_start_simulation()
	_make_custom_joints()
	if inherit_velocity:
		for pb in _bones:
			pb.linear_velocity = _velocity.get(pb, Vector3.ZERO)
	_apply_hit(hit)

	_ragdolling = true
	_muscles = true
	_settle_t = 0.0
	return true


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not enabled or _bones.is_empty():
		return
	if not _ragdolling:
		if inherit_velocity:
			_track_velocity(delta)
		return
	if _muscles:
		_apply_muscles(delta)
		_check_settled(delta)


func _track_velocity(delta: float) -> void:
	var xf := skeleton.global_transform
	for pb in _bones:
		var pos: Vector3 = xf * skeleton.get_bone_global_pose(_bone_idx[pb]).origin
		if _prev_pos.has(pb) and delta > 0.0:
			_velocity[pb] = (pos - (_prev_pos[pb] as Vector3)) / delta
		_prev_pos[pb] = pos


## Tensão + limite suave: puxa cada junta para a pose neutra, mais forte quanto mais longe dela.
func _apply_muscles(delta: float) -> void:
	var skel_rot := skeleton.global_basis.get_rotation_quaternion()
	var soft := deg_to_rad(soft_limit_deg)
	for pb in _bones:
		if not _neutral.has(pb):
			continue
		var parent: PhysicalBone3D = _parent_pb[pb]
		var p_rot := _pose_rot(_bone_idx[parent])
		var rel := p_rot.inverse() * _pose_rot(_bone_idx[pb])
		var q := ((_neutral[pb] as Quaternion) * rel.inverse()).normalized()
		if q.w < 0.0:
			q = -q   # caminho mais curto
		var angle := q.get_angle()
		var axis := Vector3.ZERO
		if angle > 0.0001:
			axis = (skel_rot * p_rot) * q.get_axis()   # eixo no mundo

		var k := stiffness
		var d := damping
		if angle > soft:
			var over := (angle - soft) / soft
			k += soft_limit_stiffness * over
			d += soft_limit_damping * over

		var w_rel := pb.angular_velocity - parent.angular_velocity
		var acc := axis * (angle * k) - w_rel * d
		pb.angular_velocity += acc * delta
		parent.angular_velocity -= acc * (delta * reaction)


func _check_settled(delta: float) -> void:
	for pb in _bones:
		if pb.linear_velocity.length() > settle_speed or pb.angular_velocity.length() > settle_speed * 4.0:
			_settle_t = 0.0
			return
	_settle_t += delta
	if _settle_t >= settle_time:
		_muscles = false   # para de mexer na velocidade: os corpos podem dormir


func _apply_hit(hit: HitData) -> void:
	if hit == null:
		return
	var target: PhysicalBone3D = null
	for pb in _bones:
		if pb.bone_name == String(hit.hit_bone):
			target = pb
			break
	if target == null and hit.point != Vector3.ZERO:
		var best := INF
		for pb in _bones:
			var dist := pb.global_position.distance_to(hit.point)
			if dist < best:
				best = dist
				target = pb
	if target == null:
		target = _bones[0]
	var dv := hit.direction.normalized() * hit_impulse + hit.knockback * knockback_multiplier
	var offset := hit.point - target.global_position if hit.point != Vector3.ZERO else Vector3.ZERO
	target.apply_impulse(dv * target.mass, offset)


# ---------------------------------------------------------------- pose neutra

func _build_neutral(anim: AnimationPlayer) -> void:
	_neutral.clear()
	var a: Animation = null
	if anim != null and neutral_animation != &"":
		if anim.has_animation(neutral_animation):
			a = anim.get_animation(neutral_animation)
		else:
			push_warning("RagdollComponent: animação '%s' não existe; usando a pose da morte." % neutral_animation)
	var local := {}   # osso -> Quaternion (rotação local na animação neutra)
	if a != null:
		for i in a.get_track_count():
			if a.track_get_type(i) != Animation.TYPE_ROTATION_3D:
				continue
			var b := skeleton.find_bone(String(a.track_get_path(i).get_concatenated_subnames()))
			if b >= 0:
				local[b] = a.rotation_track_interpolate(i, neutral_time)
	var cache := {}
	for pb in _bones:
		if not _parent_pb.has(pb):
			continue
		var b: int = _bone_idx[pb]
		var pbp: int = _bone_idx[_parent_pb[pb]]
		var rel: Quaternion
		if a != null:
			rel = _neutral_global(pbp, local, cache).inverse() * _neutral_global(b, local, cache)
		else:
			rel = _pose_rot(pbp).inverse() * _pose_rot(b)
		_neutral[pb] = rel.normalized()


## Rotação do osso no espaço do esqueleto na pose neutra (ossos fora da animação: pose atual).
func _neutral_global(b: int, local: Dictionary, cache: Dictionary) -> Quaternion:
	if cache.has(b):
		return cache[b]
	var q: Quaternion = local.get(b, skeleton.get_bone_pose_rotation(b))
	var p := skeleton.get_bone_parent(b)
	var g := q if p < 0 else _neutral_global(p, local, cache) * q
	cache[b] = g
	return g


func _pose_rot(b: int) -> Quaternion:
	return skeleton.get_bone_global_pose(b).basis.get_rotation_quaternion()


# ---------------------------------------------------------------- montagem (editor)

func build_from_hurtboxes() -> void:
	_autofill()
	if skeleton == null:
		push_warning("RagdollComponent: nenhum Skeleton3D encontrado; defina 'skeleton'.")
		return
	clear_physical_bones()

	var sim := PhysicalBoneSimulator3D.new()
	sim.name = "PhysicalBoneSimulator3D"
	sim.set_meta(META_GENERATED, true)
	skeleton.add_child(sim)
	_set_owner(sim)

	# Corpos físicos não aceitam escala (o PhysicalBone3D fica sempre com escala 1):
	# a escala do esqueleto vai embutida nas formas e nas posições.
	var k := _skeleton_scale()
	sim.set_meta(&"built_scale", k)
	var made: Dictionary = {}     # índice do osso -> PhysicalBone3D
	var volume: Dictionary = {}   # PhysicalBone3D -> m³

	for node in skeleton.get_children():
		var att := node as BoneAttachment3D
		if att == null:
			continue
		var b := skeleton.find_bone(att.bone_name)
		if b < 0:
			continue
		var inv := att.global_transform.affine_inverse()
		for part in att.get_children():
			if not (part is HurtboxPart):
				continue
			var pb: PhysicalBone3D = made.get(b)
			if pb == null:
				pb = _make_bone(sim, b)
				made[b] = pb
				volume[pb] = 0.0
			for n in (part as Node).find_children("*", "CollisionShape3D", true, false):
				var src := n as CollisionShape3D
				if src.shape == null:
					continue
				var c := CollisionShape3D.new()
				c.name = "Shape"
				c.shape = _scaled_shape(src.shape, k)
				var local := inv * src.global_transform   # relativo ao osso (unidades do esqueleto)
				local.origin *= k                         # -> metros
				c.transform = local
				pb.add_child(c)
				_set_owner(c)
				volume[pb] += _shape_volume(c.shape)

	# Juntas e massa (depois de criar todos, para saber quem tem pai).
	for b: int in made:
		var pb: PhysicalBone3D = made[b]
		var p := skeleton.get_bone_parent(b)
		while p >= 0 and not made.has(p):
			p = skeleton.get_bone_parent(p)
		if p < 0:
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		else:
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			pb.set("joint_constraints/swing_span", default_swing_deg)
			pb.set("joint_constraints/twist_span", default_twist_deg)
		pb.mass = clampf(float(volume[pb]) * density, 0.1, 100.0)

	print("RagdollComponent: %d osso(s) físico(s) criado(s) a partir das hurtboxes." % made.size())
	if made.is_empty():
		push_warning("RagdollComponent: nenhuma HurtboxPart encontrada nos BoneAttachment3D do esqueleto.")

func _rescale_bones(ratio: float) -> void:
	for node in _sim.get_children():
		var pb := node as PhysicalBone3D
		if pb == null:
			continue
		for c in pb.get_children():
			var cs := c as CollisionShape3D
			if cs == null or cs.shape == null:
				continue
			cs.shape = _scaled_shape(cs.shape, ratio)
			cs.position *= ratio
		pb.mass *= ratio * ratio * ratio


## Cópia da forma multiplicada por k (cápsula/esfera/cilindro/caixa/convexa).
func _scaled_shape(shape: Shape3D, k: float) -> Shape3D:
	if absf(k - 1.0) < 0.0001:
		return shape.duplicate()
	if shape is SphereShape3D:
		var sp := shape.duplicate() as SphereShape3D
		sp.radius *= k
		return sp
	if shape is CapsuleShape3D:
		var cap := shape.duplicate() as CapsuleShape3D
		cap.radius *= k
		cap.height *= k
		return cap
	if shape is CylinderShape3D:
		var cyl := shape.duplicate() as CylinderShape3D
		cyl.radius *= k
		cyl.height *= k
		return cyl
	if shape is BoxShape3D:
		var box := shape.duplicate() as BoxShape3D
		box.size *= k
		return box
	if shape is ConvexPolygonShape3D:
		var cvx := shape.duplicate() as ConvexPolygonShape3D
		var pts := cvx.points
		for i in pts.size():
			pts[i] *= k
		cvx.points = pts
		return cvx
	push_warning("RagdollComponent: forma do tipo %s não suporta escala." % shape.get_class())
	return shape.duplicate()

func clear_physical_bones() -> void:
	if skeleton == null:
		_autofill()
	if skeleton == null:
		return
	for c in skeleton.get_children():
		if c is PhysicalBoneSimulator3D and c.has_meta(META_GENERATED):
			skeleton.remove_child(c)
			c.queue_free()


func _make_bone(sim: PhysicalBoneSimulator3D, b: int) -> PhysicalBone3D:
	var bone_name := skeleton.get_bone_name(b)
	var pb := PhysicalBone3D.new()
	pb.name = "PB_" + _safe(bone_name)
	pb.bone_name = bone_name
	pb.collision_layer = ragdoll_layer
	pb.collision_mask = ragdoll_mask
	sim.add_child(pb)
	pb.transform = skeleton.get_bone_global_pose(b)
	_set_owner(pb)
	return pb


func _shape_volume(shape: Shape3D) -> float:
	if shape is SphereShape3D:
		var r := (shape as SphereShape3D).radius
		return 4.0 / 3.0 * PI * r * r * r
	if shape is CapsuleShape3D:
		var cap := shape as CapsuleShape3D
		return PI * cap.radius * cap.radius * maxf(cap.height - 2.0 * cap.radius, 0.0) + 4.0 / 3.0 * PI * pow(cap.radius, 3.0)
	if shape is CylinderShape3D:
		var cyl := shape as CylinderShape3D
		return PI * cyl.radius * cyl.radius * cyl.height
	if shape is BoxShape3D:
		var s := (shape as BoxShape3D).size
		return s.x * s.y * s.z
	return 0.001


# ---------------------------------------------------------------- utilidades

func _autofill() -> void:
	if skeleton == null and get_parent() != null:
		var found := get_parent().find_children("*", "Skeleton3D", true, false)
		if not found.is_empty():
			skeleton = found[0]


func _cache_bones() -> void:
	_bones.clear()
	_bone_idx.clear()
	_parent_pb.clear()
	_sim = null
	if skeleton == null:
		return
	for c in skeleton.get_children():
		if c is PhysicalBoneSimulator3D:
			_sim = c
			break
	if _sim == null:
		return

	# Inimigo com escala diferente da usada na criação: ajusta formas, posições e massa.
	var built: float = _sim.get_meta(&"built_scale", 0.0)
	var now := _skeleton_scale()
	if built > 0.0 and absf(now / built - 1.0) > 0.01:
		_rescale_bones(now / built)

	var by_bone := {}
	for c in _sim.get_children():
		var pb := c as PhysicalBone3D
		if pb == null:
			continue
		var b := skeleton.find_bone(pb.bone_name)
		if b < 0:
			continue
		_bones.append(pb)
		_bone_idx[pb] = b
		by_bone[b] = pb
	_custom_joint.clear()
	for pb in _bones:
		var native: PhysicalBone3D = null
		var p := skeleton.get_bone_parent(_bone_idx[pb])
		while p >= 0 and not by_bone.has(p):
			p = skeleton.get_bone_parent(p)
		if p >= 0:
			native = by_bone[p]
		var logical := _logical_parent_pb(pb.bone_name, by_bone)
		var parent_pb: PhysicalBone3D = logical if logical != null else native
		if parent_pb != null:
			_parent_pb[pb] = parent_pb
		if logical != null and logical != native:
			# O Godot ligaria este osso no pai errado (ou em nenhum): a junta é feita por _make_custom_joints.
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
			_custom_joint.append(pb)

func _skeleton_scale() -> float:
	if not skeleton.is_inside_tree():
		return 1.0
	var s := skeleton.global_transform.basis.get_scale()
	var avg := (s.x + s.y + s.z) / 3.0
	return avg if avg > 0.0001 else 1.0


func _set_owner(n: Node) -> void:
	if Engine.is_editor_hint() and is_inside_tree():
		var root := get_tree().edited_scene_root
		if root:
			n.owner = root


func _safe(s: String) -> String:
	for ch in [".", ":", "@", "/", "\"", "%"]:
		s = s.replace(ch, "_")
	return s


# ---------------------------------------------------------------- rig sem hierarquia

static func _side_key(bone: String) -> Array:
	if bone.ends_with(".l"):
		return [bone.trim_suffix(".l") + ".{s}", "l"]
	if bone.ends_with(".r"):
		return [bone.trim_suffix(".r") + ".{s}", "r"]
	return [bone, ""]


## Valor da tabela para este osso ("{s}" trocado pelo lado). "" se não houver.
func _lookup(table: Dictionary, bone: String) -> String:
	if table.has(bone):
		return String(table[bone])
	var sk := _side_key(bone)
	if table.has(sk[0]):
		return String(table[sk[0]]).replace("{s}", sk[1])
	return ""


## Sobe pela tabela de pais lógicos até achar um osso com PhysicalBone3D.
func _logical_parent_pb(bone: String, by_bone: Dictionary) -> PhysicalBone3D:
	var cur := _lookup(logical_parents, bone)
	var guard := 0
	while cur != "" and guard < 16:
		var b := skeleton.find_bone(cur)
		if b >= 0 and by_bone.has(b):
			return by_bone[b]
		cur = _lookup(logical_parents, cur)
		guard += 1
	return null


## Juntas cone entre ossos que o esqueleto não liga (pai lógico). Criadas em jogo, não ficam na cena.
func _make_custom_joints() -> void:
	for pb in _custom_joint:
		var parent: PhysicalBone3D = _parent_pb.get(pb)
		if parent == null:
			continue
		var bone_g := skeleton.global_transform * skeleton.get_bone_global_pose(_bone_idx[pb])
		var j := ConeTwistJoint3D.new()
		j.name = "Joint_" + pb.name
		_sim.add_child(j)
		# Eixo X da junta (twist) = direção do osso (Y do osso).
		var y := bone_g.basis.y.normalized()
		var z := bone_g.basis.z.normalized()
		var x := y
		var yy := z.cross(x).normalized()
		var zz := x.cross(yy).normalized()
		j.global_transform = Transform3D(Basis(x, yy, zz), bone_g.origin)
		var swing := default_swing_deg
		var twist := default_twist_deg
		var sv = pb.get("joint_constraints/swing_span")
		var tv = pb.get("joint_constraints/twist_span")
		if sv != null and float(sv) > 0.0:
			swing = float(sv)
		if tv != null and float(tv) > 0.0:
			twist = float(tv)
		j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing))
		j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist))
		j.exclude_nodes_from_collision = true
		j.node_a = j.get_path_to(parent)
		j.node_b = j.get_path_to(pb)
		_joints.append(j)


## Guarda, na pose da morte, onde cada seguidor está em relação ao seu osso físico.
func _capture_followers() -> void:
	_follow.clear()
	if followers.is_empty():
		return
	var list := []
	for b in skeleton.get_bone_count():
		var bname := skeleton.get_bone_name(b)
		var leader_name := _lookup(followers, bname)
		if leader_name == "":
			continue
		var l := skeleton.find_bone(leader_name)
		if l < 0 or l == b:
			continue
		var depth := 0
		var p := skeleton.get_bone_parent(b)
		while p >= 0:
			depth += 1
			p = skeleton.get_bone_parent(p)
		var offset := skeleton.get_bone_global_pose(l).affine_inverse() * skeleton.get_bone_global_pose(b)
		list.append({bone = b, leader = l, offset = offset, depth = depth})
	list.sort_custom(func(a, c): return a.depth < c.depth)
	_follow = list
	if _follow.is_empty():
		return
	if _follow_mod == null:
		_follow_mod = _FollowModifier.new()
		_follow_mod.name = "RagdollFollowers"
		_follow_mod.comp = self
		skeleton.add_child(_follow_mod)   # depois do simulador: roda por último
	_follow_mod.active = true


## Seguidor vai junto com o líder; os filhos diretos dele mantêm a posição (ossos físicos não pulam).
func _apply_followers() -> void:
	if not _ragdolling:
		return
	for f: Dictionary in _follow:
		var b: int = f.bone
		var kids := skeleton.get_bone_children(b)
		var keep := []
		for k in kids:
			keep.append(skeleton.get_bone_global_pose(k))
		skeleton.set_bone_global_pose(b, skeleton.get_bone_global_pose(f.leader) * (f.offset as Transform3D))
		for i in kids.size():
			skeleton.set_bone_global_pose(kids[i], keep[i])
