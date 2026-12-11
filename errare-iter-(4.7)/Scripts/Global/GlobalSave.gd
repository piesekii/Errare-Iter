extends Node
## Autoload "GlobalSave": fogueiras, almas, estado do mundo e save em disco (estilo Dark Souls).
##
## • Descansar / morrer / viajar RECARREGA a fase: os inimigos voltam sozinhos. O que deve continuar
##   feito (portas, alavancas, pontes, itens pegos, bosses) é guardado aqui e reaplicado no _ready
##   de cada objeto (get_state / set_state).
## • Almas: inimigos dão almas ao morrer (HealthComponent.souls). Morrer deixa as almas no chão
##   (mancha); pegue de volta antes de morrer de novo, senão somem.
## • Save em disco: user://save.txt, gravado ao descansar. Carregado ao abrir o jogo.

signal souls_changed(amount: int)

## Liga a opção "Viajar" no menu da fogueira (entre fogueiras já acesas).
var fast_travel_enabled := false
## Carrega o save do disco quando o jogo abre (continuar de onde parou).
var load_on_start := true
const SAVE_PATH := "user://save.txt"
const FADE_TIME := 0.6

var souls := 0
## Almas deixadas na morte: {level, pos, souls}. Vazio = nada no chão.
var lost_souls: Dictionary = {}
## Fogueira de respawn: {id, level}. Vazio = ainda não descansou (renasce no início da fase).
var respawn: Dictionary = {}
## Fogueiras acesas: id -> {level, name}.
var lit_bonfires: Dictionary = {}
## Estado persistente: "fase|caminho/do/nó" -> valor.
var world: Dictionary = {}
## Itens guardáveis largados no chão por fase: level -> [{data, xf}].
var dropped: Dictionary = {}
## Inventário (fica igual entre recarregamentos e no save). Vazio = jogo novo.
var inventory: Dictionary = {}

## Menu da fogueira aberto: o player fica parado.
var menu_open := false

var _spawn_pending := false   # próximo player nasce na fogueira de respawn
var _travel_target := ""      # id da fogueira de destino (viagem rápida)
var _layer: CanvasLayer
var _fade: ColorRect
var _souls_label: Label
var _banner: Label
var _menu: Control
var _menu_box: VBoxContainer
var _menu_bonfire: Node
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	if load_on_start:
		load_game()
		_spawn_pending = not respawn.is_empty()


# ================================================================ estado do mundo

## Id estável do nó: cena da fase + caminho dentro dela.
func id_of(node: Node) -> String:
	var level := _level_of(node)
	if level == null:
		return ""
	return "%s|%s" % [level.scene_file_path, level.get_path_to(node)]


func get_state(node: Node, default: Variant = null) -> Variant:
	return world.get(id_of(node), default)


func set_state(node: Node, value: Variant) -> void:
	var id := id_of(node)
	if id != "":
		world[id] = value


func _level_of(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	var n := node
	while n.get_parent() != null and n.get_parent() != node.get_tree().root:
		n = n.get_parent()
	return n


func _current_level_path() -> String:
	var scene := get_tree().current_scene
	return scene.scene_file_path if scene else ""


# ================================================================ itens no mundo

## PickableBody chama no _ready. Só itens guardáveis (com ItemData) são lembrados: somem se já foram
## pegos e ficam onde foram deixados. Objetos só carregáveis (sem ItemData) voltam ao lugar original
## a cada recarregamento da fase.
func register_pickable(body: Node3D) -> void:
	if body.get("id_item") == null:
		return
	body.add_to_group(&"gs_pickable")
	if body.owner == null:
		body.set_meta(&"gs_dynamic", true)   # criado em jogo (largado do inventário)
		return
	var s = get_state(body)
	if s is String and s == "taken":
		body.queue_free()
	elif s is Transform3D:
		body.global_transform = s


## Item guardado no inventário: não volta mais.
func mark_taken(body: Node) -> void:
	if not body.has_meta(&"gs_dynamic"):
		set_state(body, "taken")


func _snapshot_pickables() -> void:
	var level := _current_level_path()
	var list: Array = []
	for body in get_tree().get_nodes_in_group(&"gs_pickable"):
		if body.is_queued_for_deletion() or not (body is Node3D):
			continue
		if body.has_meta(&"gs_dynamic"):
			var data = body.get("id_item")
			if data is ItemData:
				list.append({"data": data, "xf": body.global_transform})
		else:
			set_state(body, body.global_transform)
	dropped[level] = list


func _spawn_dropped() -> void:
	var root := get_tree().current_scene
	for entry in dropped.get(_current_level_path(), []):
		var data: ItemData = entry.data
		var scene := data.get_world_scene() if data else null
		if scene == null:
			continue
		var node := scene.instantiate() as Node3D
		root.add_child(node)
		node.global_transform = entry.xf


# ================================================================ almas

func add_souls(amount: int) -> void:
	if amount == 0:
		return
	souls = maxi(souls + amount, 0)
	souls_changed.emit(souls)
	_update_souls_label()


func recover_lost_souls() -> void:
	if lost_souls.is_empty():
		return
	var amount: int = lost_souls.souls
	lost_souls = {}
	add_souls(amount)
	show_banner("ALMAS RECUPERADAS")


func _spawn_soul_stain() -> void:
	if lost_souls.is_empty() or lost_souls.level != _current_level_path():
		return
	var stain := SoulStain.new()
	stain.amount = lost_souls.souls
	get_tree().current_scene.add_child(stain)
	stain.global_position = lost_souls.pos


# ================================================================ player, morte, fogueiras

## O Player chama no _ready.
func player_ready(player: Player) -> void:
	_update_souls_label()
	# espera a fase inteira ficar pronta (fogueiras, chão) antes de posicionar
	await get_tree().process_frame
	if not is_instance_valid(player):
		return
	if _spawn_pending:
		_spawn_pending = false
		var target := _travel_target if _travel_target != "" else str(respawn.get("id", ""))
		_travel_target = ""
		var fire := find_bonfire(target)
		if fire:
			fire.place_player(player)
	_spawn_dropped()
	_spawn_soul_stain()
	_fade_in()


func find_bonfire(id: String) -> Node:
	for fire in get_tree().get_nodes_in_group(&"bonfire"):
		if fire.get_bonfire_id() == id:
			return fire
	return null


## O Player chama ao morrer.
func player_died(player: Player, death_pos: Vector3) -> void:
	if _busy:
		return
	_busy = true
	lost_souls = {"level": _current_level_path(), "pos": death_pos, "souls": souls} if souls > 0 else {}
	souls = 0
	_update_souls_label()
	_snapshot(player)
	show_banner("VOCÊ MORREU", Color(0.6, 0.05, 0.05))
	await get_tree().create_timer(1.5).timeout
	await _reload_at(str(respawn.get("level", "")))


func light_bonfire(fire: Node) -> void:
	lit_bonfires[fire.get_bonfire_id()] = {"level": _current_level_path(), "name": fire.display_name}
	show_banner("FOGUEIRA ACESA", Color(1.0, 0.65, 0.25))


func rest(fire: Node, player: Player) -> void:
	if _busy:
		return
	_busy = true
	close_menu()
	respawn = {"id": fire.get_bonfire_id(), "level": _current_level_path()}
	_refill_charges(player)
	_snapshot(player)
	save_game()
	await _reload_at(_current_level_path())


func travel(to_id: String, player: Player) -> void:
	if _busy or not lit_bonfires.has(to_id):
		return
	_busy = true
	close_menu()
	_snapshot(player)
	_travel_target = to_id
	await _reload_at(str(lit_bonfires[to_id].level))


func _refill_charges(player: Player) -> void:
	var inv: PlayerInventory = player.get_node_or_null("PlayerInventory")
	if inv:
		inv.refill_charges()


## Guarda tudo o que precisa sobreviver ao recarregamento.
func _snapshot(player: Player) -> void:
	var carried := GlobalPlayerVariables.item_being_carried as PickableBody
	if carried:
		carried.drop()
	_snapshot_pickables()
	var inv: PlayerInventory = player.get_node_or_null("PlayerInventory") if player else null
	if inv:
		inventory = inv.get_snapshot()


func _reload_at(level: String) -> void:
	await _fade_out()
	_spawn_pending = true
	menu_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if level != "" and level != _current_level_path() and ResourceLoader.exists(level):
		get_tree().change_scene_to_file(level)
	else:
		get_tree().reload_current_scene()
	_busy = false


# ================================================================ save em disco

func save_game() -> void:
	var data := {
		"version": 1,
		"souls": souls,
		"lost_souls": lost_souls,
		"respawn": respawn,
		"lit_bonfires": lit_bonfires,
		"world": world,
		"inventory": _inventory_to_disk(inventory),
		"dropped": _dropped_to_disk(),
		"flags": GlobalDialogue.flags,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("GlobalSave: não deu para gravar %s." % SAVE_PATH)
		return
	f.store_string(var_to_str(data))


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data = str_to_var(FileAccess.get_file_as_string(SAVE_PATH))
	if not (data is Dictionary):
		push_warning("GlobalSave: save inválido, ignorado.")
		return false
	souls = int(data.get("souls", 0))
	lost_souls = data.get("lost_souls", {})
	respawn = data.get("respawn", {})
	lit_bonfires = data.get("lit_bonfires", {})
	world = data.get("world", {})
	inventory = _inventory_from_disk(data.get("inventory", {}))
	dropped = _dropped_from_disk(data.get("dropped", {}))
	GlobalDialogue.flags = data.get("flags", {})
	return true


## Apaga o save e zera tudo (jogo novo).
func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	souls = 0
	lost_souls = {}
	respawn = {}
	lit_bonfires = {}
	world = {}
	dropped = {}
	inventory = {}
	GlobalDialogue.flags = {}
	_update_souls_label()


# ItemData vira caminho do .tres no disco (itens sem .tres não são salvos em disco).
func _item_to_disk(e: Dictionary) -> Dictionary:
	var out := e.duplicate()
	var data: ItemData = e.get("data")
	out.data = data.resource_path if data else ""
	return out


func _item_from_disk(e: Dictionary) -> Dictionary:
	var out := e.duplicate()
	var path: String = e.get("data", "")
	out.data = load(path) if path != "" and ResourceLoader.exists(path) else null
	return out


func _inventory_to_disk(inv: Dictionary) -> Dictionary:
	if inv.is_empty():
		return {}
	var out := inv.duplicate(true)
	out.grid = inv.grid.filter(func(e): return e.data and e.data.resource_path != "").map(_item_to_disk)
	var eq := {}
	for slot in inv.equip:
		if inv.equip[slot].data and inv.equip[slot].data.resource_path != "":
			eq[slot] = _item_to_disk(inv.equip[slot])
	out.equip = eq
	out.belt = inv.belt.map(func(d): return d.resource_path if d else "")
	return out


func _inventory_from_disk(inv: Dictionary) -> Dictionary:
	if inv.is_empty():
		return {}
	var out := inv.duplicate(true)
	out.grid = inv.grid.map(_item_from_disk).filter(func(e): return e.data != null)
	var eq := {}
	for slot in inv.equip:
		var e := _item_from_disk(inv.equip[slot])
		if e.data != null:
			eq[int(slot)] = e
	out.equip = eq
	out.belt = inv.belt.map(func(p): return load(p) if p != "" and ResourceLoader.exists(p) else null)
	return out


func _dropped_to_disk() -> Dictionary:
	var out := {}
	for level in dropped:
		out[level] = dropped[level].filter(func(e): return e.data and e.data.world_scene_path != "").map(_item_to_disk)
	return out


func _dropped_from_disk(d: Dictionary) -> Dictionary:
	var out := {}
	for level in d:
		out[level] = d[level].map(_item_from_disk).filter(func(e): return e.data != null)
	return out


# ================================================================ UI (fade, almas, avisos, menu)

## Cena do HUD (almas, aviso central, menu da fogueira, fade). Edite o visual nela.
## Precisa dos nós: SoulsLabel (Label), Banner (Label), Menu (Control) > Box (VBoxContainer), Fade (ColorRect).
const HUD_SCENE := "res://Assets/UI/HUD/save_hud.tscn"


func _build_ui() -> void:
	var scene := load(HUD_SCENE) as PackedScene
	if scene == null:
		push_error("GlobalSave: HUD não encontrado em %s." % HUD_SCENE)
		return
	_layer = scene.instantiate() as CanvasLayer
	add_child(_layer)
	_souls_label = _layer.get_node("SoulsLabel")
	_banner = _layer.get_node("Banner")
	_menu = _layer.get_node("Menu")
	_menu_box = _layer.get_node("Menu/Box")
	_fade = _layer.get_node("Fade")
	_banner.modulate.a = 0.0
	_fade.modulate.a = 0.0
	_menu.visible = false
	_update_souls_label()


func _update_souls_label() -> void:
	if _souls_label:
		_souls_label.text = "Almas: %d" % souls


func show_banner(text: String, color := Color(0.93, 0.86, 0.7)) -> void:
	_banner.text = text
	_banner.add_theme_color_override(&"font_color", color)
	var tw := create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.4)
	tw.tween_interval(1.6)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.8)


func _fade_out() -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", 1.0, FADE_TIME)
	await tw.finished


func _fade_in() -> void:
	if _fade.modulate.a <= 0.0:
		return
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", 0.0, FADE_TIME)


## Menu da fogueira: Descansar / Viajar / Sair.
func open_menu(fire: Node, player: Player) -> void:
	if menu_open or _busy:
		return
	menu_open = true
	_menu_bonfire = fire
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fill_menu(fire, player, false)
	_menu.visible = true


func close_menu() -> void:
	if not menu_open:
		return
	menu_open = false
	_menu.visible = false
	_menu_bonfire = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _fill_menu(fire: Node, player: Player, travel_list: bool) -> void:
	for c in _menu_box.get_children():
		c.queue_free()
	var title := Label.new()
	title.text = fire.display_name if not travel_list else "Viajar para"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override(&"font_color", Color(1.0, 0.7, 0.35))
	_menu_box.add_child(title)
	if travel_list:
		for id in lit_bonfires:
			if id == fire.get_bonfire_id():
				continue
			_add_button(str(lit_bonfires[id].name), travel.bind(id, player))
		_add_button("Voltar", _fill_menu.bind(fire, player, false))
	else:
		_add_button("Descansar", rest.bind(fire, player))
		if fast_travel_enabled and lit_bonfires.size() > 1:
			_add_button("Viajar", _fill_menu.bind(fire, player, true))
		_add_button("Sair", close_menu)
	var first := _menu_box.get_child(1) as Button if _menu_box.get_child_count() > 1 else null
	if first:
		first.call_deferred(&"grab_focus")


func _add_button(text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	_menu_box.add_child(b)


func _unhandled_input(event: InputEvent) -> void:
	if menu_open and event.is_action_pressed(&"ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()
