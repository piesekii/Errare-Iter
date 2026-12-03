@tool
class_name HurtboxMirror
extends Node
## Espelha as HurtboxParts de um lado do esqueleto para o outro (ex.: meio_perna_L -> meio_perna_R).
## Faça UM lado à mão (BoneAttachment3D > HurtboxPart > CollisionShape3D) e aperte "Espelhar".
## Rodar de novo ATUALIZA as cópias (as antigas, marcadas com meta, são removidas e recriadas).
##
## Exige "Editable Children" na instância do modelo, senão os nodes não são salvos na cena.
## Não faz nada em jogo: pode ficar na cena ou ser apagado depois.

const META_MIRRORED := &"mirrored_hurtbox"
const SIDE_SWAP := {"L": "R", "R": "L", "l": "r", "r": "l"}
const WORD_PAIRS := [
	["Left", "Right"], ["left", "right"], ["LEFT", "RIGHT"],
	["Esquerda", "Direita"], ["esquerda", "direita"],
	["Esquerdo", "Direito"], ["esquerdo", "direito"],
]

enum Axis { X, Y, Z }
enum Direction { LEFT_TO_RIGHT, RIGHT_TO_LEFT }

@export var skeleton: Skeleton3D
## Eixo perpendicular ao plano de simetria, no espaço do Skeleton3D (quase sempre X).
@export var mirror_axis: Axis = Axis.X
@export var direction: Direction = Direction.LEFT_TO_RIGHT
## Osso do centro (ex.: "root", "spine_01.x"). Vazio = o plano passa pela origem do Skeleton3D.
@export var center_bone: String = ""
## true: a cópia usa o MESMO Shape3D do original (mudar o tamanho de um lado muda o outro).
@export var share_shapes: bool = true
## true: substitui HurtboxParts feitas à mão no lado de destino que tenham o mesmo nome.
@export var overwrite_manual: bool = false
## Avisa se o osso de destino estiver mais longe que isso (metros) de onde o espelho diz que deveria
## estar: rig assimétrico, eixo errado ou center_bone errado.
@export var symmetry_tolerance: float = 0.02

@export_group("Editor")
@export_tool_button("Espelhar hurtboxes", "Duplicate") var _btn_mirror = mirror
@export_tool_button("Remover espelhadas", "Remove") var _btn_clear = clear_mirrored

var _re_suffix: RegEx
var _re_prefix: RegEx
var _re_middle: RegEx


# ---------------------------------------------------------------- botões

func mirror() -> void:
	if skeleton == null:
		push_warning("HurtboxMirror: defina 'skeleton'.")
		return
	clear_mirrored()

	var flip := _flip_basis()
	var mirror_xf := _mirror_transform(flip)
	var flip_xf := Transform3D(flip, Vector3.ZERO)
	var scale := _skeleton_scale()
	var src_side := "L" if direction == Direction.LEFT_TO_RIGHT else "R"
	var created := 0
	var skipped := PackedStringArray()

	for node in skeleton.get_children():   # get_children() devolve cópia: pode adicionar filhos no loop
		var src_att := node as BoneAttachment3D
		if src_att == null or src_att.has_meta(META_MIRRORED):
			continue
		var src_bone := String(src_att.bone_name)
		var parsed := _parse_side(src_bone)
		if parsed.is_empty() or parsed[0] != src_side:
			continue
		var dst_bone: String = parsed[1]
		var src_idx := skeleton.find_bone(src_bone)
		var dst_idx := skeleton.find_bone(dst_bone)
		if src_idx < 0 or dst_idx < 0:
			skipped.append("%s -> %s (osso não existe)" % [src_bone, dst_bone])
			continue

		var src_rest := skeleton.get_bone_global_rest(src_idx)
		var dst_rest := skeleton.get_bone_global_rest(dst_idx)
		var expected := mirror_xf * src_rest.origin
		if expected.distance_to(dst_rest.origin) * scale > symmetry_tolerance:
			push_warning("HurtboxMirror: '%s' não é simétrico a '%s' no eixo escolhido (%.3f m). Confira mirror_axis/center_bone." % [dst_bone, src_bone, expected.distance_to(dst_rest.origin) * scale])

		var dst_att: BoneAttachment3D = null
		for child in src_att.get_children():
			var part := child as HurtboxPart
			if part == null:
				continue
			if dst_att == null:
				dst_att = _get_or_create_attachment(dst_bone)

			var part_parsed := _parse_side(String(part.name))
			var new_name: String = part_parsed[1] if not part_parsed.is_empty() else String(part.name) + "_mirror"
			var existing := dst_att.get_node_or_null(NodePath(new_name))
			if existing:
				if existing.has_meta(META_MIRRORED) or overwrite_manual:
					dst_att.remove_child(existing)
					existing.queue_free()
				else:
					skipped.append("%s (já existe uma feita à mão; ligue overwrite_manual)" % new_name)
					continue

			var copy := part.duplicate() as HurtboxPart
			copy.name = new_name
			copy.bone_name = StringName(dst_bone)
			copy.set_meta(META_MIRRORED, String(part.name))
			# Parte no espaço do esqueleto -> espelha -> relativa ao osso de destino.
			# O "* flip_xf" final mantém a rotação válida (sem escala negativa).
			copy.transform = dst_rest.affine_inverse() * mirror_xf * (src_rest * part.transform) * flip_xf
			_mirror_children(copy, flip_xf)
			dst_att.add_child(copy)
			_set_owner_recursive(copy)
			created += 1

	print("HurtboxMirror: %d hurtbox(es) espelhada(s)." % created)
	if not skipped.is_empty():
		push_warning("HurtboxMirror: ignorado(s): %s" % ", ".join(skipped))


func clear_mirrored() -> void:
	if skeleton == null:
		return
	for node in skeleton.get_children():
		var att := node as BoneAttachment3D
		if att == null:
			continue
		for c in att.get_children():
			if c.has_meta(META_MIRRORED):
				att.remove_child(c)
				c.queue_free()
		# Attachment criado por esta ferramenta e que ficou vazio também sai.
		if att.has_meta(META_MIRRORED) and att.get_child_count() == 0:
			skeleton.remove_child(att)
			att.queue_free()


# ---------------------------------------------------------------- espelho

func _flip_basis() -> Basis:
	match mirror_axis:
		Axis.Y:
			return Basis.from_scale(Vector3(1, -1, 1))
		Axis.Z:
			return Basis.from_scale(Vector3(1, 1, -1))
	return Basis.from_scale(Vector3(-1, 1, 1))


## Reflexão no espaço do esqueleto; o plano passa pelo center_bone (ou pela origem).
func _mirror_transform(flip: Basis) -> Transform3D:
	var c := Vector3.ZERO
	if center_bone != "":
		var idx := skeleton.find_bone(center_bone)
		if idx >= 0:
			c = skeleton.get_bone_global_rest(idx).origin
		else:
			push_warning("HurtboxMirror: center_bone '%s' não existe; usando a origem." % center_bone)
	return Transform3D(Basis(), c) * Transform3D(flip, Vector3.ZERO) * Transform3D(Basis(), -c)


## Filhos (CollisionShape3D etc.): mesma reflexão no espaço local.
func _mirror_children(n: Node, flip_xf: Transform3D) -> void:
	for c in n.get_children():
		if c is Node3D:
			c.transform = flip_xf * c.transform * flip_xf
		if c is CollisionShape3D and c.shape != null:
			c.shape = _mirror_shape(c.shape, flip_xf.basis)
		_mirror_children(c, flip_xf)


## Cápsula/esfera/caixa/cilindro são simétricas: basta o transform. Convex/trimesh precisam dos pontos espelhados.
func _mirror_shape(shape: Shape3D, flip: Basis) -> Shape3D:
	if shape is ConvexPolygonShape3D:
		var convex := shape.duplicate() as ConvexPolygonShape3D
		var pts := convex.points
		for i in pts.size():
			pts[i] = flip * pts[i]
		convex.points = pts
		return convex
	if shape is ConcavePolygonShape3D:
		var concave := shape.duplicate() as ConcavePolygonShape3D
		var faces := concave.get_faces()
		for i in faces.size():
			faces[i] = flip * faces[i]
		# Espelhar inverte a ordem dos vértices (normal para dentro): troca 2 vértices por triângulo.
		for i in range(0, faces.size() - 2, 3):
			var tmp := faces[i + 1]
			faces[i + 1] = faces[i + 2]
			faces[i + 2] = tmp
		concave.set_faces(faces)
		return concave
	return shape if share_shapes else shape.duplicate()


# ---------------------------------------------------------------- nomes

## Retorna [lado ("L"/"R"), nome espelhado] ou [] se o nome não tem lado.
func _parse_side(n: String) -> Array:
	_ensure_regex()
	var m := _re_suffix.search(n)            # perna_L, perna.l, perna-R
	if m:
		var s := m.get_string(2)
		return [s.to_upper(), m.get_string(1) + SIDE_SWAP[s]]
	m = _re_prefix.search(n)                 # L_perna
	if m:
		var s := m.get_string(1)
		return [s.to_upper(), SIDE_SWAP[s] + m.get_string(2)]
	m = _re_middle.search(n)                 # perna_L_01
	if m:
		var s := m.get_string(2)
		return [s.to_upper(), m.get_string(1) + SIDE_SWAP[s] + m.get_string(3)]
	for pair in WORD_PAIRS:                  # Left/Right, Esquerda/Direita...
		if n.contains(pair[0]):
			return ["L", n.replace(pair[0], pair[1])]
		if n.contains(pair[1]):
			return ["R", n.replace(pair[1], pair[0])]
	return []


func _ensure_regex() -> void:
	if _re_suffix != null:
		return
	_re_suffix = RegEx.create_from_string("^(.*[._\\- ])([LlRr])$")
	_re_prefix = RegEx.create_from_string("^([LlRr])([._\\- ].*)$")
	_re_middle = RegEx.create_from_string("^(.*?[._\\- ])([LlRr])([._\\- ].*)$")


# ---------------------------------------------------------------- utilidades

func _get_or_create_attachment(bone_name: String) -> BoneAttachment3D:
	for node in skeleton.get_children():
		if node is BoneAttachment3D and String(node.bone_name) == bone_name:
			return node
	var att := BoneAttachment3D.new()
	att.name = "BA_" + bone_name.replace(".", "_")
	att.bone_name = bone_name
	att.set_meta(META_MIRRORED, true)
	skeleton.add_child(att)
	_set_owner_recursive(att)
	return att


func _skeleton_scale() -> float:
	if not skeleton.is_inside_tree():
		return 1.0
	var s := skeleton.global_transform.basis.get_scale()
	var avg := (s.x + s.y + s.z) / 3.0
	return avg if avg > 0.0001 else 1.0


func _set_owner_recursive(n: Node) -> void:
	if not (Engine.is_editor_hint() and is_inside_tree()):
		return
	var root := get_tree().edited_scene_root
	if root == null:
		return
	n.owner = root
	for c in n.get_children():
		_set_owner_recursive(c)
