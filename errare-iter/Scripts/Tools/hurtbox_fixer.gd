@tool
class_name HurtboxFixer
extends Node
## Padroniza hurtboxes feitas à mão no esqueleto (inimigos não-humanoides):
##  - BoneAttachment3D com HurtboxPart -> "BA_<osso>"
##  - HurtboxPart -> "HB_<osso>" ("_2", "_3"... se houver mais de uma no mesmo osso)
##  - bone_name da HurtboxPart = osso do attachment
##  - camada = hurtbox_layer, máscara 0, monitoring desligado (só é detectada, não detecta)
##  - hit_receiver vazio -> preenchido
##  - marca o HitReceiver com "has_hurtboxes" (golpe no corpo deixa de contar)
## Não faz nada em jogo. Exige "Editable Children" na instância do modelo.
## Depois de usar, salve a cena (Ctrl+S).

const META_HAS_HURTBOXES := &"has_hurtboxes"

## Vazio = procura o primeiro Skeleton3D dentro do pai deste node.
@export var skeleton: Skeleton3D
## Vazio = procura um HitReceiver entre os filhos do pai deste node.
@export var hit_receiver: HitReceiver
## Camada física das hurtboxes (padrão: camada 4 = 8, a mesma do HurtboxHumanoidGenerator).
@export_flags_3d_physics var hurtbox_layer: int = 8
## Desligue se quiser manter os nomes atuais e só consertar as configurações.
@export var rename_nodes: bool = true

@export_group("Editor")
@export_tool_button("Consertar hurtboxes", "Tools") var _btn_fix = fix


func fix() -> void:
	_autofill()
	if skeleton == null:
		push_warning("HurtboxFixer: nenhum Skeleton3D encontrado; defina 'skeleton'.")
		return
	if hit_receiver == null:
		push_warning("HurtboxFixer: nenhum HitReceiver encontrado; hurtboxes sem hit_receiver não vão causar dano.")

	var fixed := 0
	var renamed := 0
	var empty := PackedStringArray()

	for node in skeleton.get_children():
		var att := node as BoneAttachment3D
		if att == null:
			continue
		if att.get_child_count() == 0:
			empty.append(String(att.name))
			continue
		var parts: Array[HurtboxPart] = []
		for c in att.get_children():
			if c is HurtboxPart:
				parts.append(c)
		if parts.is_empty():
			continue   # ex.: attachment só com o WeaponHitbox

		var bone := String(att.bone_name)
		if rename_nodes and _rename(att, "BA_" + _safe(bone)):
			renamed += 1

		for i in parts.size():
			var p := parts[i]
			p.bone_name = StringName(bone)
			p.collision_layer = hurtbox_layer
			p.collision_mask = 0
			p.monitoring = false
			p.monitorable = true
			if p.hit_receiver == null:
				p.hit_receiver = hit_receiver
			if rename_nodes and _rename(p, "HB_" + _safe(bone) + ("" if i == 0 else "_%d" % (i + 1))):
				renamed += 1
			fixed += 1

	if hit_receiver != null:
		hit_receiver.set_meta(META_HAS_HURTBOXES, true)

	print("HurtboxFixer: %d hurtbox(es) consertada(s), %d node(s) renomeado(s)." % [fixed, renamed])
	if not empty.is_empty():
		push_warning("HurtboxFixer: BoneAttachment3D vazio(s), sem hurtbox (talvez tenha se perdido): %s" % ", ".join(empty))


func _autofill() -> void:
	var p := get_parent()
	if p == null:
		return
	if skeleton == null:
		var found := p.find_children("*", "Skeleton3D", true, false)
		if not found.is_empty():
			skeleton = found[0]
	if hit_receiver == null:
		for c in p.get_children():
			if c is HitReceiver:
				hit_receiver = c
				break


## Renomeia se o nome estiver livre entre os irmãos. Retorna true se mudou.
func _rename(n: Node, new_name: String) -> bool:
	if String(n.name) == new_name:
		return false
	var sibling := n.get_parent().get_node_or_null(NodePath(new_name))
	if sibling != null and sibling != n:
		push_warning("HurtboxFixer: '%s' já existe; '%s' não foi renomeado." % [new_name, n.name])
		return false
	n.name = new_name
	return true


## Tira caracteres proibidos em nomes de node.
func _safe(s: String) -> String:
	for ch in [".", ":", "@", "/", "\"", "%"]:
		s = s.replace(ch, "_")
	return s
