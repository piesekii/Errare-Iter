@tool
class_name HurtboxHumanoidGenerator
extends Node
## Gera HurtboxParts (Area3D + cápsula/esfera) para cada segmento do corpo, usando os NOMES dos
## ossos do esqueleto padrão (Auto-Rig Pro / Dummy.glb). Cada parte fica presa ao osso por um
## BoneAttachment3D, então segue animação e a reação procedural.
##
## Uso: ponha este node no inimigo, aponte `skeleton` e `hit_receiver`.
##  - Em jogo: gera sozinho no _ready (generate_on_ready).
##  - No editor: botão "Gerar hurtboxes" (para ver/ajustar os shapes; exige "Editable Children"
##    na instância do modelo, senão os nodes não são salvos na cena).
##
## Tamanhos em METROS (o script compensa a escala do Skeleton3D).

const META_GENERATED := &"generated_hurtbox"
const META_HAS_HURTBOXES := &"has_hurtboxes"  # lido pelo MeleeController para ignorar o cilindro antigo

## "{s}" vira "l" e "r". a/b = ossos (ou [osso, osso] = ponto médio) que definem o eixo do segmento.
## bone = osso ao qual a hurtbox fica presa (é o que chega em HitData.hit_bone).
const SEGMENTS := [
	{id = "pelvis", bone = "spine_01.x", a = ["thigh_stretch.l", "thigh_stretch.r"], b = "spine_01.x", radius = 0.14, region = "torso"},
	{id = "abdomen", bone = "spine_01.x", a = "spine_01.x", b = "spine_02.x", radius = 0.16, region = "torso"},
	{id = "chest", bone = "spine_02.x", a = "spine_02.x", b = "spine_03.x", radius = 0.18, region = "torso"},
	{id = "upper_chest", bone = "spine_03.x", a = "spine_03.x", b = "neck.x", radius = 0.18, region = "torso"},
	{id = "neck", bone = "neck.x", a = "neck.x", b = "head.x", radius = 0.06, region = "head"},
	# cabeça: esfera que sai de head.x na direção neck -> head
	{id = "head", bone = "head.x", a = "head.x", tip_from = "neck.x", tip_length = 0.24, radius = 0.13, region = "head", shape = "sphere"},
	{id = "upper_arm_{s}", bone = "arm_stretch.{s}", a = "arm_stretch.{s}", b = "forearm_stretch.{s}", radius = 0.06, region = "arm"},
	{id = "forearm_{s}", bone = "forearm_stretch.{s}", a = "forearm_stretch.{s}", b = "hand.{s}", radius = 0.05, region = "arm"},
	{id = "hand_{s}", bone = "hand.{s}", a = "hand.{s}", b = "middle1.{s}", radius = 0.055, region = "arm"},
	{id = "thigh_{s}", bone = "thigh_stretch.{s}", a = "thigh_stretch.{s}", b = "leg_stretch.{s}", radius = 0.09, region = "leg"},
	{id = "shin_{s}", bone = "leg_stretch.{s}", a = "leg_stretch.{s}", b = "foot.{s}", radius = 0.07, region = "leg"},
	{id = "foot_{s}", bone = "foot.{s}", a = "foot.{s}", b = "toes_01.{s}", radius = 0.06, region = "leg"},
]

## Multiplicadores aplicados em cada HurtboxPart (ajuste à vontade).
const REGION_RULES := {
	"head": {damage = 1.5, stagger = 1.3},
	"torso": {damage = 1.0, stagger = 1.0},
	"arm": {damage = 0.7, stagger = 0.6},
	"leg": {damage = 0.8, stagger = 0.8},
}

@export var skeleton: Skeleton3D
@export var hit_receiver: HitReceiver
## Camada física das hurtboxes. Inclua-a na `hit_mask` do MeleeControler (padrão: camada 4 = 8).
@export_flags_3d_physics var hurtbox_layer: int = 8
@export var generate_on_ready: bool = true

@export_group("Reação procedural")
## Cria o HitReactionModifier no esqueleto ao iniciar o jogo.
@export var add_reaction_modifier: bool = true
@export var reaction_profile: HitReactionProfile

@export_group("Editor")
@export_tool_button("Gerar hurtboxes", "Add") var _btn_generate = generate
@export_tool_button("Limpar hurtboxes", "Remove") var _btn_clear = clear


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_runtime_setup.call_deferred()


func _runtime_setup() -> void:
	if skeleton == null or hit_receiver == null:
		push_warning("HurtboxGenerator: defina 'skeleton' e 'hit_receiver'.")
		return
	if _has_generated():
		hit_receiver.set_meta(META_HAS_HURTBOXES, true)
	elif generate_on_ready:
		generate()
	if add_reaction_modifier:
		_ensure_modifier()


# ---------------------------------------------------------------- geração

func generate() -> void:
	if skeleton == null or hit_receiver == null:
		push_warning("HurtboxGenerator: defina 'skeleton' e 'hit_receiver'.")
		return
	clear()

	var scale := _skeleton_scale()
	var attachments: Dictionary = {}  # nome do osso -> BoneAttachment3D
	var created := 0
	var missing := PackedStringArray()

	for seg: Dictionary in SEGMENTS:
		var sides: Array = ["l", "r"] if str(seg).contains("{s}") else [""]
		for side: String in sides:
			if _build_segment(seg, side, scale, attachments):
				created += 1
			else:
				missing.append(String(seg.id).replace("{s}", side))

	hit_receiver.set_meta(META_HAS_HURTBOXES, true)
	print("HurtboxGenerator: %d hurtboxes criadas." % created)
	if not missing.is_empty():
		push_warning("HurtboxGenerator: segmentos sem os ossos necessários: %s" % ", ".join(missing))


func clear() -> void:
	if skeleton == null:
		return
	for c in skeleton.get_children():
		if c.has_meta(META_GENERATED):
			skeleton.remove_child(c)
			c.queue_free()


func _build_segment(seg: Dictionary, side: String, scale: float, attachments: Dictionary) -> bool:
	var bone_name := String(seg.bone).replace("{s}", side)
	var bone_idx := skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return false

	# Eixo do segmento no espaço do esqueleto (pose de descanso).
	var a = _resolve(seg.a, side)
	var b = null
	if seg.has("tip_from"):
		var from = _resolve(seg.tip_from, side)
		if a != null and from != null:
			b = a + (a - from).normalized() * (float(seg.tip_length) / scale)
	else:
		b = _resolve(seg.b, side)
	if a == null or b == null:
		return false

	var radius := float(seg.radius) / scale
	var axis: Vector3 = b - a
	var center: Vector3 = (a + b) * 0.5
	var basis := Basis()
	var shape: Shape3D

	if seg.get("shape", "capsule") == "sphere":
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		shape = sphere
	else:
		var capsule := CapsuleShape3D.new()
		capsule.radius = radius
		capsule.height = axis.length() + radius * 2.0  # height inclui as duas tampas
		shape = capsule
		if axis.length() > 0.0001:
			basis = Basis(Quaternion(Vector3.UP, axis.normalized()))

	# BoneAttachment3D (um por osso).
	var att: BoneAttachment3D = attachments.get(bone_name)
	if att == null:
		att = BoneAttachment3D.new()
		att.name = "BA_" + bone_name.replace(".", "_")
		att.bone_name = bone_name
		att.set_meta(META_GENERATED, true)
		skeleton.add_child(att)
		_set_owner(att)
		attachments[bone_name] = att

	var rule: Dictionary = REGION_RULES.get(seg.region, {})
	var part := HurtboxPart.new()
	part.name = "HB_" + String(seg.id).replace("{s}", side)
	part.hit_receiver = hit_receiver
	part.bone_name = StringName(bone_name)
	part.damage_multiplier = rule.get("damage", 1.0)
	part.stagger_multiplier = rule.get("stagger", 1.0)
	part.collision_layer = hurtbox_layer
	part.collision_mask = 0
	part.monitoring = false
	att.add_child(part)
	_set_owner(part)

	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = shape
	# Posição do shape relativa ao osso, calculada na pose de descanso.
	cs.transform = skeleton.get_bone_global_rest(bone_idx).affine_inverse() * Transform3D(basis, center)
	part.add_child(cs)
	_set_owner(cs)
	return true


## spec: nome do osso ou [osso, osso] (ponto médio). Retorna Vector3 (espaço do esqueleto) ou null.
func _resolve(spec: Variant, side: String) -> Variant:
	if spec is Array:
		var sum := Vector3.ZERO
		for n in spec:
			var p = _rest_origin(String(n).replace("{s}", side))
			if p == null:
				return null
			sum += p
		return sum / spec.size()
	return _rest_origin(String(spec).replace("{s}", side))


func _rest_origin(bone_name: String) -> Variant:
	var idx := skeleton.find_bone(bone_name)
	if idx < 0:
		return null
	return skeleton.get_bone_global_rest(idx).origin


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


func _has_generated() -> bool:
	for c in skeleton.get_children():
		if c.has_meta(META_GENERATED):
			return true
	return false


func _ensure_modifier() -> void:
	for c in skeleton.get_children():
		if c is HitReactionModifier:
			# Já colocado na cena (ex.: para o debug no editor): só completa o que falta.
			if c.hit_receiver == null:
				c.hit_receiver = hit_receiver
			if c.profile == null:
				c.profile = reaction_profile
			return
	var m := HitReactionModifier.new()
	m.name = "HitReactionModifier"
	m.hit_receiver = hit_receiver
	m.profile = reaction_profile
	skeleton.add_child(m)
