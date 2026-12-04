@tool
class_name WeaponAnimCatalog extends RefCounted
## CATÁLOGO DE ANIMAÇÕES DA MÃO. Lê as animações do AnimationPlayer da mão e alimenta os
## dropdowns do WeaponData (tipo da arma, idle, draw, holster) e do AttackData (animação do golpe).
##
## COMO USAR
##   1. Nomeie as animações no Blender como  <Prefixo>_<Nome>:  Sword_Slash01, Sword_UpperCut01...
##   2. Registre o tipo em WEAPON_TYPES abaixo (nome do tipo -> prefixos).
##   3. No WeaponData escolha o "Tipo da arma"; nos golpes (AttackData) só aparecem as animações dele.
##
## A lista é relida sozinha quando o arquivo da mão muda (reimportou o .glb? selecione o recurso de novo).
##
## ESTE SCRIPT NÃO É "EXECUTADO": o inspetor o consulta sozinho. Você só edita as constantes abaixo.
## Para conferir se está tudo certo, rode  weapon_anim_catalog_check.gd  (abra no editor de scripts
## e use  Arquivo > Executar, ou Ctrl+Shift+X).

## Cenas/arquivos das mãos com os AnimationPlayers. EDITE se mudar o caminho.
## As animações das duas mãos aparecem juntas nos dropdowns (as da esquerda começam com "LH_").
const HAND_SCENE_PATH := "res://Player/Hand/RightHand/GLB/RightHand.glb"
const LEFT_HAND_SCENE_PATH := "res://Player/Hand/LeftHand/GLB/LeftHand.glb"
const HAND_SCENE_PATHS: Array[String] = [HAND_SCENE_PATH, LEFT_HAND_SCENE_PATH]

## Opção que mostra TODAS as animações (sem filtro).
const ALL := "(todas)"

## EDITE AQUI: tipo de arma -> prefixos das animações dele.
## Cada item casa um prefixo ("Sword" casa "Sword_Slash01") OU um nome exato ("Idle-loop").
## Um mesmo prefixo/nome pode aparecer em vários tipos (ex.: animações compartilhadas).
const WEAPON_TYPES := {
	"Unarmed": ["Punch", "Idle-loop", "DownHand", "Interact"],
	"Sword": ["Sword"],
	"Mace": ["Mace"],
	# Mão esquerda: tudo que começa com "LH_" (crie tipos mais específicos, ex.: "Torch": ["LH_Torch"]).
	"LeftHand": ["LH"],
}

## Só para testes: permite montar os dropdowns fora do editor.
static var enabled_outside_editor: bool = false

static var _names := PackedStringArray()
static var _loaded_mtime: int = -2
static var _warned: bool = false


## Os dropdowns só são montados no editor (fora dele nada disso roda).
static func active() -> bool:
	return Engine.is_editor_hint() or enabled_outside_editor


## ALL + os tipos de WEAPON_TYPES.
static func types() -> PackedStringArray:
	var t := PackedStringArray([ALL])
	for key in WEAPON_TYPES:
		t.append(String(key))
	return t


## O nome da animação pertence ao tipo? (ALL ou tipo desconhecido: sempre sim)
static func belongs(anim: StringName, type: String) -> bool:
	if type == ALL or not WEAPON_TYPES.has(type):
		return true
	return _matches(_short(String(anim)), WEAPON_TYPES[type])


## Todas as animações da mão (ordenadas, sem "RESET").
static func hand_animations() -> PackedStringArray:
	var mtime := 0
	for path in HAND_SCENE_PATHS:
		if FileAccess.file_exists(path):
			mtime += FileAccess.get_modified_time(path)
	if mtime != _loaded_mtime:
		_loaded_mtime = mtime
		_names = _read_names()
	return _names


## Animações que casam EXATAMENTE com o tipo (sem o "plano B" de animations_for).
static func matching(type: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not WEAPON_TYPES.has(type):
		return out
	for n in hand_animations():
		if _matches(_short(n), WEAPON_TYPES[type]):
			out.append(n)
	return out


## Animações do tipo. Se o tipo não casar com nenhuma, devolve todas (para o dropdown não ficar vazio).
static func animations_for(type: String) -> PackedStringArray:
	if type == ALL or not WEAPON_TYPES.has(type):
		return hand_animations()
	var out := matching(type)
	return out if not out.is_empty() else hand_animations()


## Força reler a cena da mão na próxima consulta.
static func refresh() -> void:
	_loaded_mtime = -2
	_warned = false


## Transforma uma propriedade de animação (StringName) em dropdown filtrado pelo tipo.
## Usado dentro de _validate_property. O valor atual continua na lista mesmo se for antigo/inexistente.
static func apply_enum(property: Dictionary, type: String, current: StringName, allow_empty: bool = false) -> void:
	var names := animations_for(type)
	if names.is_empty():
		return   # sem animações lidas: o campo continua texto livre
	var list := Array(names)
	var cur := String(current)
	if cur != "" and not list.has(cur):
		list.push_front(cur)
	if allow_empty:
		list.push_front("")
	property.hint = PROPERTY_HINT_ENUM
	property.hint_string = ",".join(PackedStringArray(list))


## Transforma a propriedade `weapon_type` em dropdown com os tipos.
static func apply_type_enum(property: Dictionary, current: String) -> void:
	var list := Array(types())
	if current != "" and not list.has(current):
		list.push_back(current)
	property.hint = PROPERTY_HINT_ENUM
	property.hint_string = ",".join(PackedStringArray(list))


# ------------------------------------------------------------------ interno

static func _matches(short_name: String, entries: Array) -> bool:
	for e in entries:
		var s := str(e)
		if short_name == s or short_name.begins_with(s + "_"):
			return true
	return false


## "lib/Sword_Slash01" -> "Sword_Slash01" (animações de library nomeada).
static func _short(anim: String) -> String:
	var i := anim.rfind("/")
	return anim.substr(i + 1) if i >= 0 else anim


static func _read_names() -> PackedStringArray:
	var out := PackedStringArray()
	for path in HAND_SCENE_PATHS:
		_read_scene(path, out)
	if out.is_empty():
		_warn("WeaponAnimCatalog: nenhuma animação encontrada em %s." % str(HAND_SCENE_PATHS))
	out.sort()
	return out


static func _read_scene(path: String, out: PackedStringArray) -> void:
	if not ResourceLoader.exists(path):
		_warn("WeaponAnimCatalog: cena da mão não encontrada em '%s' (ajuste HAND_SCENE_PATHS)." % path)
		return
	var scene := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		_warn("WeaponAnimCatalog: '%s' não é uma cena." % path)
		return
	var inst := scene.instantiate()
	var players := inst.find_children("*", "AnimationPlayer", true, false)
	if inst is AnimationPlayer:
		players.append(inst)
	for ap in players:
		for n in (ap as AnimationPlayer).get_animation_list():
			var s := String(n)
			if s != "RESET" and not out.has(s):
				out.append(s)
	inst.free()


static func _warn(msg: String) -> void:
	if not _warned:
		_warned = true
		push_warning(msg)
