@tool
class_name EnemyAnimList
extends RefCounted
## Utilitário de EDITOR: lê os nomes de animação e os grupos de WeaponHitbox de uma cena de inimigo,
## para os campos de animação aparecerem como dropdown no Inspetor (EnemyData, EnemyAttackData, EnemyGuard).
## Não roda no jogo.

## Última lista lida por um EnemyData (fallback para golpes salvos em arquivo separado).
static var last_anims := PackedStringArray()
static var last_groups := PackedStringArray()

static var _cache := {}   # caminho -> {mtime, anims, groups}


## {anims, groups} da cena (.tscn/.glb). Cacheado até o arquivo mudar.
static func read_scene(scene: PackedScene) -> Dictionary:
	var empty := {anims = PackedStringArray(), groups = PackedStringArray()}
	if scene == null:
		return empty
	var path := scene.resource_path
	var mtime := FileAccess.get_modified_time(path) if path != "" else 0
	if path != "" and _cache.has(path) and _cache[path].mtime == mtime:
		return _cache[path]
	var root := scene.instantiate()
	if root == null:
		return empty
	var out := {mtime = mtime, anims = PackedStringArray(), groups = PackedStringArray()}
	var nodes: Array[Node] = [root]
	nodes.append_array(root.find_children("*", "", true, false))
	for n in nodes:
		if n is AnimationPlayer:
			for a in (n as AnimationPlayer).get_animation_list():
				if not out.anims.has(a) and a != "RESET":
					out.anims.append(a)
		elif n is Area3D and _is_weapon_hitbox(n):
			var g := String(n.get("group")) if n.get("group") != null else ""
			if g != "" and not out.groups.has(g):
				out.groups.append(g)
	root.free()
	out.anims.sort()
	out.groups.sort()
	if path != "":
		_cache[path] = out
	return out


static func anims_of_player(ap: AnimationPlayer) -> PackedStringArray:
	var out := PackedStringArray()
	if ap != null:
		for a in ap.get_animation_list():
			if a != "RESET":
				out.append(a)
		out.sort()
	return out


static func _is_weapon_hitbox(n: Node) -> bool:
	var s: Script = n.get_script()
	if s != null and s.get_global_name() == &"WeaponHitbox":
		return true
	return String(n.name).begins_with("weapon_hitbox")


## Transforma um campo StringName em dropdown. Primeira opção vazia (= nenhuma);
## o valor atual entra na lista mesmo se a animação não existir mais (não some ao abrir).
static func make_dropdown(property: Dictionary, names: PackedStringArray, current: Variant) -> void:
	if names.is_empty():
		return
	var list := PackedStringArray([""])
	list.append_array(names)
	var cur := String(current) if current != null else ""
	if cur != "" and not list.has(cur):
		list.append(cur)
	property.hint = PROPERTY_HINT_ENUM
	property.hint_string = ",".join(list)


## Dropdown em cada item de um Array[StringName].
static func make_array_dropdown(property: Dictionary, names: PackedStringArray) -> void:
	if names.is_empty():
		return
	property.hint = PROPERTY_HINT_TYPE_STRING
	property.hint_string = "%d/%d:%s" % [TYPE_STRING_NAME, PROPERTY_HINT_ENUM, ",".join(names)]
