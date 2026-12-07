extends Node
## Autoload "GlobalDialogue": controla as conversas do jogo (por cima do Dialogue Manager).
##
## - Começar: DialogueComponent.start() -> GlobalDialogue.start(component).
## - Durante a conversa o jogo continua; o jogador fica parado, a câmera trava (mouse livre para
##   clicar nas respostas) e, se `focus_camera`, vira para o objeto. Levar dano encerra a conversa.
## - Este autoload e o DialogueComponent atual entram como "estado" do .dialogue, então os métodos
##   abaixo podem ser chamados direto no arquivo:
##       if flag("body_searched")         do set_flag("body_searched")      do add_flag("visitas")
##       if times_talked() > 1            if has_item("Torch")               if count_item("Shuriken") >= 3
##       do give_item("Shuriken", 2)      do take_item("RustyKey")           do anim("Twitch")
## - Flags valem entre conversas (ficam em `flags`); salvar o jogo = salvar esse Dictionary.

signal dialogue_started(component: DialogueComponent)
signal dialogue_finished(component: DialogueComponent)

## Caixa de diálogo padrão (o DialogueComponent pode trocar).
const DEFAULT_BALLOON := "res://Assets/Dialogue/dialogue_balloon.tscn"
## Itens para give_item/has_item: procura um .tres com o nome pedido em todo o projeto
## ("Shuriken" acha itemData_Shuriken.tres / Shuriken.tres). Pastas ignoradas:
const ITEM_SEARCH_SKIP := ["res://addons", "res://.godot"]

## Textos do histórico de ações (%s = nome).
var text_talked: String = "Conversou com %s"
var text_received: String = "Recebeu %s"
var text_gave: String = "Entregou %s"
## Tempo (s) da câmera virando para o objeto.
var focus_time: float = 0.35
## Depois de terminar, a mesma tecla não reabre a conversa por este tempo (s).
var reopen_cooldown: float = 0.3

var is_in_dialogue: bool = false
var current: DialogueComponent
## Flags/variáveis das conversas (persistem entre conversas).
var flags: Dictionary = {}

var _balloon: Node
var _health: Node
var _focus_tween: Tween
var _blocked_until_ms: int = 0
var _item_index: Dictionary = {}   # nome normalizado -> [caminhos de .tres] (o primeiro ItemData vale)
var _item_index_built: bool = false


# ================================================================ conversa

func start(component: DialogueComponent, title: String = "") -> void:
	if is_in_dialogue or component == null or Time.get_ticks_msec() < _blocked_until_ms:
		return
	if component.dialogue == null:
		push_warning("DialogueComponent em '%s' sem arquivo .dialogue." % component.get_path())
		return
	var packed: PackedScene = component.balloon_scene
	if packed == null:
		packed = load(DEFAULT_BALLOON) as PackedScene
	if packed == null:
		push_warning("GlobalDialogue: caixa de diálogo não encontrada (%s)." % DEFAULT_BALLOON)
		return

	is_in_dialogue = true
	current = component
	component.talk_count += 1
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_watch_damage(true)
	if component.focus_camera:
		_focus_on(component.get_focus_position())
	#if component.log_in_history:
	#	_log(text_talked % component.get_speaker_name(), &"talked")

	_balloon = packed.instantiate()
	get_tree().root.add_child(_balloon)
	var cue := title if not title.is_empty() else component.start_title
	if _balloon.has_method(&"start_conversation"):
		_balloon.start_conversation(component, cue, [self, component])
	else:
		_balloon.start(component.dialogue, cue, [self, component])   # balloon do plugin
		DialogueManager.dialogue_ended.connect(_on_plugin_dialogue_ended, CONNECT_ONE_SHOT)
	dialogue_started.emit(component)


## Encerra a conversa (fim do texto, dano, cutscene...).
func end() -> void:
	if not is_in_dialogue:
		return
	var finished := current
	is_in_dialogue = false
	current = null
	_blocked_until_ms = Time.get_ticks_msec() + int(reopen_cooldown * 1000.0)
	_watch_damage(false)
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	if is_instance_valid(_balloon):
		_balloon.queue_free()
	_balloon = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	dialogue_finished.emit(finished)


# ================================================================ funções do .dialogue

func flag(flag_name: String) -> Variant:
	return flags.get(flag_name, false)


func set_flag(flag_name: String, value: Variant = true) -> void:
	flags[flag_name] = value


## Soma em um contador (cria com 0). Devolve o valor novo.
func add_flag(flag_name: String, amount: int = 1) -> int:
	flags[flag_name] = int(flags.get(flag_name, 0)) + amount
	return flags[flag_name]


## Quantas vezes esta conversa já foi aberta (1 na primeira).
func times_talked() -> int:
	return current.talk_count if current != null else 0


func has_item(item_name: String, amount: int = 1) -> bool:
	return count_item(item_name) >= amount


func count_item(item_name: String) -> int:
	var data := find_item(item_name)
	var inv := _inventory()
	return inv.count_item(data) if data != null and inv != null else 0


## Dá o item ao jogador. Devolve false se não achou o item ou não coube tudo.
func give_item(item_name: String, amount: int = 1) -> bool:
	var data := find_item(item_name)
	var inv := _inventory()
	if data == null or inv == null:
		return false
	var left: int = inv.add_item(data, amount)
	var given := amount - left
	if given > 0:
		_log(text_received % _item_label(data, given), &"picked")
	return left == 0


## Tira o item do jogador. Devolve false (e não tira nada) se ele não tiver o suficiente.
func take_item(item_name: String, amount: int = 1) -> bool:
	var data := find_item(item_name)
	var inv := _inventory()
	if data == null or inv == null or not inv.remove_item(data, amount):
		return false
	_log(text_gave % _item_label(data, amount), &"dropped")
	return true


## Toca uma animação no retrato e no objeto do mundo (o mesmo que a tag [#anim=Nome]).
func anim(anim_name: String) -> void:
	if is_instance_valid(_balloon) and _balloon.has_method(&"play_animation"):
		_balloon.play_animation(anim_name)
	else:
		play_world_animation(anim_name)


## Animação no objeto do mapa com quem se está conversando.
func play_world_animation(anim_name: String) -> void:
	if current == null:
		return
	play_on(current.get_world_animation_player(), anim_name)


## Toca `anim_name` num AnimationPlayer (aceita "Nome" ou "library/Nome"). Devolve se achou.
static func play_on(player: AnimationPlayer, anim_name: String) -> bool:
	if player == null or anim_name.is_empty():
		return false
	var full := anim_name
	if not player.has_animation(full):
		full = ""
		for a in player.get_animation_list():
			if String(a).get_file() == anim_name or String(a).ends_with("/" + anim_name):
				full = a
				break
	if full.is_empty():
		return false
	player.play(full, 0.15)
	return true


## ItemData pelo nome do arquivo (sem maiúsculas/espaços/_ e sem o prefixo "itemData").
func find_item(item_name: String) -> ItemData:
	if not _item_index_built:
		_item_index_built = true
		_index_items("res://")
	var data: ItemData = null
	for path in _item_index.get(_item_key(item_name), []):
		data = load(path) as ItemData
		if data != null:
			break
	if data == null:
		push_warning("GlobalDialogue: item '%s' não encontrado (procure um .tres com esse nome)." % item_name)
	return data


# ================================================================ interno

func _on_plugin_dialogue_ended(_resource: DialogueResource) -> void:
	end()


func _player() -> Node3D:
	return GlobalPlayerVariables.player as Node3D if GlobalPlayerVariables.get(&"player") != null else null


func _inventory() -> Object:
	return GlobalInventory.get(&"inventory")


func _log(text: String, category: StringName) -> void:
	var inv := _inventory()
	if inv != null and inv.has_method(&"notify"):
		inv.notify(text, "", 0.0, category)


func _item_label(data: ItemData, amount: int) -> String:
	return data.display_name + (" x%d" % amount if amount > 1 else "")


## Levar dano encerra a conversa.
func _watch_damage(on: bool) -> void:
	if _health != null and is_instance_valid(_health) and _health.is_connected(&"damaged", _on_player_damaged):
		_health.disconnect(&"damaged", _on_player_damaged)
	_health = null
	if not on:
		return
	var p := _player()
	_health = p.get_node_or_null("HealthComponent") if p != null else null
	if _health != null and _health.has_signal(&"damaged"):
		_health.connect(&"damaged", _on_player_damaged)


func _on_player_damaged(_amount: float, _hit: Variant) -> void:
	end()


## Vira o corpo (yaw) e a cabeça (pitch) do jogador para `target`.
func _focus_on(target: Vector3) -> void:
	var p := _player()
	var head := p.get(&"head") as Node3D if p != null else null
	if p == null or head == null:
		return
	var dir := target - head.global_position
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	var yaw := atan2(-dir.x, -dir.z)
	var pitch := clampf(asin(dir.y), deg_to_rad(-89.0), deg_to_rad(89.0))
	var from_yaw := p.rotation.y
	var from_pitch := head.rotation.x
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	_focus_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_focus_tween.tween_method(func(t: float) -> void:
		if is_instance_valid(p) and is_instance_valid(head):
			p.rotation.y = lerp_angle(from_yaw, yaw, t)
			head.rotation.x = lerpf(from_pitch, pitch, t), 0.0, 1.0, focus_time)


func _index_items(dir_path: String) -> void:
	if dir_path in ITEM_SEARCH_SKIP:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f in dir.get_files():
		var file := f.trim_suffix(".remap")
		if file.get_extension() == "tres":
			var key := _item_key(file.get_basename())
			if not _item_index.has(key):
				_item_index[key] = []
			_item_index[key].append(dir_path.path_join(file))
	for d in dir.get_directories():
		if not d.begins_with("."):
			_index_items(dir_path.path_join(d))


## "itemData_Rusty Key" / "RustyKey" -> "rustykey".
func _item_key(n: String) -> String:
	var out := ""
	for c in n.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
	return out.trim_prefix("itemdata")
