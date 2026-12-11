@tool
class_name WeaponData extends Resource

## Como algo é SEGURADO e USADO na mão: arma, tocha, vela, escudo... (ou o punho vazio: scene = null).
## A MÃO anima tudo (golpes, idle, sacar, guardar); a `scene` é só o modelo que gruda na mão.
## A identidade de inventário (nome, ícone, tamanho, ID) fica no HandItemData que aponta para cá;
## por isso aqui não tem ID: o mesmo WeaponData pode servir a vários itens (e aos punhos).

enum HandUse {
	MAIN_HAND,  ## Só mão direita.
	OFF_HAND,   ## Só mão esquerda (vela, escudo, adaga curta).
	EITHER,     ## Qualquer mão.
}

## Manejo: largura das barras de direção da mira (veja bar_width_deg()).
enum Handling { EASY, MEDIUM, HARD, CUSTOM }
const HANDLING_BAR_DEG := {Handling.EASY: 85.0, Handling.MEDIUM: 60.0, Handling.HARD: 35.0}

@export var scene: PackedScene                 # modelo da arma; null = mão vazia
## Tipo da arma (lista em WeaponAnimCatalog.WEAPON_TYPES). Filtra as animações dos campos abaixo
## e as dos golpes (AttackData). "(todas)" = sem filtro.
@export var weapon_type: String = WeaponAnimCatalog.ALL:
	set(value):
		weapon_type = value
		_sync_attacks()
		notify_property_list_changed()
@export var idle_animation: StringName = &"idle"
@export var light_chain: Array[AttackData] = []:
	set(value):
		light_chain = value
		_sync_attacks()

@export_group("Manejo (mira direcional)")
## Dificuldade da arma: largura das barras de direção em volta da mira. Fácil = barras largas (quase
## emendadas); Difícil = barras estreitas com buracos. Clicar num buraco solta um golpe desajeitado.
@export var handling: Handling = Handling.MEDIUM:
	set(value):
		handling = value
		notify_property_list_changed()
## Largura de cada barra (graus) quando o manejo é Personalizado. 90 = sem buracos.
@export_range(10.0, 90.0, 1.0, "suffix:°") var custom_bar_width_deg: float = 60.0

@export_group("Mão")
## Em que mão pode ir.
@export var hand_use: HandUse = HandUse.MAIN_HAND
## Ocupa as duas mãos: fica na direita e bloqueia a esquerda.
@export var two_handed: bool = false
## Pode ser usado enquanto a OUTRA mão está agindo (atacando, carregando, levantando a tocha...).
## Vale para as duas mãos. Desligado = uma mão por vez (estilo Dark Souls).
@export var usable_while_other_busy: bool = false
## O que o botão da mão esquerda faz com isto (vazio = os golpes de `light_chain`, ex.: adaga).
## Só vale na mão esquerda. Ex.: OffHandLightAction para tocha/vela.
@export var offhand_action: OffHandAction:
	set(value):
		offhand_action = value
		_sync_attacks()

@export_group("Sons da arma")
## Regra de prioridade de cada lista: o golpe (AttackData) > a arma (WeaponData) > o padrão do MeleeFeedback.
## Lista vazia = passa para o próximo nível. Um som é sorteado por vez (sem repetir o anterior) com pitch variando.
## Quando o golpe ACERTA.
@export var hit_sounds: Array[AudioStream] = []
## Quando um golpe CARREGADO acerta (power alto). Vazio = usa os de cima, mais graves e altos.
@export var heavy_hit_sounds: Array[AudioStream] = []
## Quando o golpe COMEÇA (o "vush" no ar), acertando ou não.
@export var swing_sounds: Array[AudioStream] = []
## Enquanto SEGURA a carga (em loop; o pitch sobe com a carga).
@export var charge_sounds: Array[AudioStream] = []
## Quando o golpe carregado é SOLTO.
@export var release_sounds: Array[AudioStream] = []

@export_group("Multiplicadores globais da arma")
@export var damage_multiplier: float = 1.0
@export var knockback_multiplier: float = 1.0
@export var attack_speed: float = 1.0

@export_group("Animações da mão")
## Library com TODAS as animações desta arma (idle, draw, holster e as de cada golpe).
## O controller registra a library no AnimationPlayer ao equipar, com o nome do arquivo deste recurso.
## Dentro do recurso e nos campos abaixo, os nomes são escritos SEM prefixo.
## Vazio = as animações já estão na library padrão ("") do AnimationPlayer (ex.: o punho).
@export var animations: AnimationLibrary:
	set(value):
		animations = value
		_anim_cache.clear()
## Animação de sacar / guardar. Vazio = troca instantânea nessa fase.
@export var draw_animation: StringName = &""
@export var holster_animation: StringName = &""

@export_group("Encaixe na mão")
## AJUSTE FINO em cima da pegada. Com um WeaponGrip na cena da arma, deixe tudo zerado:
## a posição já vem do marker. Sem WeaponGrip, estes valores posicionam o modelo
## relativos ao WeaponSocket (já em escala real): metros, graus, escala 1 = tamanho do modelo.
@export var grip_position: Vector3 = Vector3.ZERO
@export var grip_rotation_deg: Vector3 = Vector3.ZERO
@export var grip_scale: float = 1.0

var _anim_cache: Dictionary = {}


## Nome da library desta arma no AnimationPlayer: o nome do arquivo (.tres), sem caracteres
## proibidos em nomes de library. Recurso sem arquivo (embutido numa cena) usa um nome único.
func library_name() -> StringName:
	var base := resource_path.get_file().get_basename() if resource_path.get_file() != "" else ""
	if base == "" or resource_path.contains("::"):
		base = "weapon_%d" % get_instance_id()
	return StringName(base.replace("/", "_").replace(":", "_").replace(",", "_").replace("[", "_").replace(".", "_"))


## Nome para mensagens de aviso (o arquivo, ou "arma sem arquivo").
func debug_name() -> String:
	return resource_path.get_file() if resource_path != "" else "arma sem arquivo"


func fits_main_hand() -> bool:
	return hand_use != HandUse.OFF_HAND


func fits_off_hand() -> bool:
	return not two_handed and hand_use != HandUse.MAIN_HAND


## "slash" -> "sword/slash" (se a arma tem library própria). Sem library, devolve o nome como está.
func anim_name(short_name: StringName) -> StringName:
	if short_name == &"" or animations == null:
		return short_name
	if not _anim_cache.has(short_name):
		_anim_cache[short_name] = StringName("%s/%s" % [library_name(), short_name])
	return _anim_cache[short_name]


## Confere o recurso contra o AnimationPlayer (chame DEPOIS de registrar a library).
## Devolve uma lista de problemas legíveis; vazia = tudo certo.
func validate(player: AnimationPlayer) -> PackedStringArray:
	_sync_attacks()
	var issues := PackedStringArray()
	if weapon_type != WeaponAnimCatalog.ALL and not WeaponAnimCatalog.WEAPON_TYPES.has(weapon_type):
		issues.append("'weapon_type' ('%s') não existe em WeaponAnimCatalog.WEAPON_TYPES." % weapon_type)
	if light_chain.is_empty() and offhand_action == null:
		issues.append("'light_chain' vazio: a arma não ataca.")

	_check_anim(player, idle_animation, "idle_animation", true, issues)
	_check_anim(player, draw_animation, "draw_animation", false, issues)
	_check_anim(player, holster_animation, "holster_animation", false, issues)

	for i in light_chain.size():
		_check_attack(player, light_chain[i], "golpe %d" % i, issues)
	return issues


## Confere um golpe (animação, tipo e tempos).
func _check_attack(player: AnimationPlayer, atk: AttackData, name_: String, issues: PackedStringArray) -> void:
	if atk == null:
		issues.append("%s está vazio." % name_)
		return
	var label := "%s ('%s')" % [name_, atk.animation]
	var anim := _get_anim(player, atk.animation)
	if anim == null:
		issues.append("%s: animação '%s' não encontrada." % [label, anim_name(atk.animation)])
		return
	_check_type(atk.animation, label, issues)
	if atk.hit_start >= atk.hit_end:
		issues.append("%s: hit_start (%.2f) deve ser menor que hit_end (%.2f)." % [label, atk.hit_start, atk.hit_end])
	if atk.hit_end > anim.length:
		issues.append("%s: hit_end (%.2f) passa do fim da animação (%.2f s)." % [label, atk.hit_end, anim.length])
	# A mistura corre em segundos reais; o hit_start é tempo da animação (encurta com speed).
	var hit_start_real := atk.hit_start / maxf(atk.speed * attack_speed, 0.01)
	if atk.blend_in > hit_start_real:
		issues.append("%s: blend_in (%.2f s) maior que o tempo até o hit_start (%.2f s): o golpe acerta antes da pose chegar." % [label, atk.blend_in, hit_start_real])
	if atk.chain_open > atk.chain_close:
		issues.append("%s: chain_open (%.2f) maior que chain_close (%.2f)." % [label, atk.chain_open, atk.chain_close])
	if atk.charge_time <= 0.0:
		issues.append("%s: charge_time deve ser maior que 0." % label)


## Copia o tipo da arma para os golpes e para a ação da mão esquerda (filtram o dropdown de animação).
func _sync_attacks() -> void:
	for atk in light_chain:
		if atk != null and atk.weapon_type != weapon_type:
			atk.weapon_type = weapon_type
	if offhand_action != null and offhand_action.weapon_type != weapon_type:
		offhand_action.weapon_type = weapon_type


func _check_anim(player: AnimationPlayer, short_name: StringName, field: String, required: bool, issues: PackedStringArray) -> void:
	if short_name == &"":
		if required:
			issues.append("'%s' vazio." % field)
		return
	if _get_anim(player, short_name) == null:
		issues.append("'%s': animação '%s' não encontrada." % [field, anim_name(short_name)])
		return
	_check_type(short_name, "'%s'" % field, issues)


## Avisa se a animação não é do tipo da arma (ex.: "Punch_Jeb" numa espada).
func _check_type(short_name: StringName, label: String, issues: PackedStringArray) -> void:
	if not WeaponAnimCatalog.belongs(short_name, weapon_type):
		issues.append("%s: '%s' não pertence ao tipo '%s' (esperado: %s)." % [
				label, short_name, weapon_type, ", ".join(PackedStringArray(WeaponAnimCatalog.WEAPON_TYPES[weapon_type]))])


func _get_anim(player: AnimationPlayer, short_name: StringName) -> Animation:
	var full := anim_name(short_name)
	if player != null and player.has_animation(full):
		return player.get_animation(full)
	if animations != null and animations.has_animation(short_name):
		return animations.get_animation(short_name)
	return null


func _validate_property(property: Dictionary) -> void:
	var pname := String(property.name)
	if pname == "custom_bar_width_deg" and handling != Handling.CUSTOM:
		property.usage = PROPERTY_USAGE_NO_EDITOR | PROPERTY_USAGE_STORAGE
		return
	if pname == "weapon_type":
		WeaponAnimCatalog.apply_type_enum(property, weapon_type)
	elif pname == "idle_animation" or pname == "draw_animation" or pname == "holster_animation":
		if WeaponAnimCatalog.active():
			WeaponAnimCatalog.apply_enum(property, weapon_type, get(pname), pname != "idle_animation")
	elif (pname == "light_chain" or pname == "offhand_action") and WeaponAnimCatalog.active():
		_sync_attacks()   # cobre golpes/ações criados direto no inspetor


# --- Migração de .tres antigos (pode apagar depois de abrir e salvar cada arma) ---
func _set(property: StringName, value: Variant) -> bool:
	match property:
		&"animation_library_resource":   # nome antigo do campo `animations`
			animations = value
			return true
		&"animation_library":            # nome antigo (texto): a library usa o nome do arquivo
			return true
		&"id":                           # removido: o ID fica só no item (HandItemData)
			return true
	return false


## Largura das barras de direção da mira (graus), pelo manejo.
func bar_width_deg() -> float:
	return custom_bar_width_deg if handling == Handling.CUSTOM else float(HANDLING_BAR_DEG[handling])
