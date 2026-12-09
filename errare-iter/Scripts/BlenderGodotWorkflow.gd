@tool
extends EditorScenePostImport

const BUTTON_DEFAULT_PRESS_DEPTH := 0.015  # quanto o botão afunda (em metros)
const BUTTON_DEFAULT_DURATION := 0.22      # duração total (ida e volta) em segundos
# Scripts por UID (não quebram se o arquivo for renomeado/movido no Godot).
const INTERACTABLE_SCRIPT := "uid://cskapoa1o852u"   # InteractableComponent
const PICKABLE_SCRIPT := "uid://dkcp53becr3ti"       # PickableBody
const DOOR_SCRIPT := "uid://dq1tdq5pdlgka"           # DoorComponent
const LIGHT_SWITCH_SCRIPT := "uid://bpnsh2hnrvxqp"   # LightSwitch
const BUTTON_SCRIPT := "uid://cbeq6jxbj5lie"         # InteractiveButton
const PREFIX := "I_PK"
# --- Itens (I_PK): "I_PK_CanGiantLobster_01" procura "CanGiantLobster.tres" em ITEMS_DATA_DIR
# (subpastas incluídas, maiúsculas/minúsculas tanto faz) e liga no PickableBody. A cena do item é
# salva em ITEM_SCENES_DIR e o caminho vai sozinho para o world_scene_path do .tres.
const ITEMS_DATA_DIR := "res://ItemsData"
const ITEM_SCENES_DIR := "res://ItemsData/Scenes"
const DOOR_PREFIX := "I_Door"
const LAMP_PREFIX := "Lamp_"   # meshes de lâmpada: Lamp_AP_Kitchen_01, Lamp_Corridor_01...
const LIGHT_PREFIX := "I_L_"
const INVISIBLE_SUFFIX := "-invis"   # deixa a mesh invisível (combinável com -col/-coll/-box/-convex)
const BUTTON_PREFIX := "I_Button"
const LEVER_PREFIX := "I_Lever"
## Objeto animado acionável (ponte que cai, portão...): toca a action do Blender quando uma alavanca/botão
## aponta para ele (Custom Property "target" na alavanca).
const ANIMATED_PREFIX := "A_"
const ANIMATED_SCRIPT := "res://Scripts/Components/TriggeredAnimation.gd"
## Zona de gatilho (TR_DescerPonte): vira uma Area3D invisível do tamanho da mesh que aciona os alvos
## da property "target" quando o player e/ou outros corpos entram.
const TRIGGER_ZONE_PREFIX := "TR_"
const TRIGGER_ZONE_SCRIPT := "res://Scripts/Components/TriggerZone.gd"

# --- Shaders automáticos por tag no nome: "_ShaderPSX_", "-ShaderPSX", "ShaderPSX_"... em qualquer posição,
# separada por - _ ou espaço (maiúsculas/minúsculas tanto faz). Combinável com -col/-box/-invis/I_PK...
const SHADER_TAGS := {
	"ShaderPainting": "res://Assets/Shaders/Painting.gdshader",
	"ShaderPSX": "res://Assets/Shaders/PSXVertexSnapping.gdshader",
}
# Parâmetros copiados do StandardMaterial3D do Blender: propriedade -> nomes possíveis no shader.
const SHADER_PARAM_MAP := {
	"albedo_color": ["albedo_color", "albedo"],
	"albedo_texture": ["albedo_texture", "texture_albedo"],
	"uv1_scale": ["uv1_scale"],
	"uv1_offset": ["uv1_offset"],
	"uv2_scale": ["uv2_scale"],
	"uv2_offset": ["uv2_offset"],
	"roughness": ["roughness"],
	"metallic": ["metallic"],
	"metallic_specular": ["specular"],
}

# --- Botões (I_Button) ---
const BUTTON_ANIM_SUFFIX := "Pressed"
const BUTTON_COLLISION_PADDING := 0.02   # folga (m) na caixa de colisão, facilita mirar
const LEVER_ANIM_SUFFIX := "Pulled"   # action da alavanca: I_LeverPonte -> "I_LeverPontePulled"

# --- Custom Properties (Blender: Object Properties > Custom Properties; exportar com "Custom Properties")
# Alavanca/botão: target = "A_Ponte" (vários: "A_Ponte, I_Door_Cela"), one_shot, toggle
# Porta: need_item = "RustyKey" (.tres em ITEMS_DATA_DIR), consume_key, open_side = "front"/"back",
#        locked = true (só abre por alavanca/botão), angle, duration
# A_ animado: animation = "nome da action" (opcional: sem ela usa a 1ª action que mexe no objeto),
#        one_shot (padrão true), toggle, collision (padrão true),
#        interactable (padrão false: true = o player também ativa direto, ganha InteractableComponent)
# Zona TR_: target, one_shot (padrão true), toggle, toggle_on_exit (com toggle: sair aciona de novo;
#        sem: cada entrada alterna), triggered_by_player (padrão true), triggered_by_npc (padrão false)

# --- AreaLight3D das lâmpadas ---
const LAMP_ENERGY := 2.0
const LAMP_INDIRECT_ENERGY := 1.0
const LAMP_RANGE := 8.0
const LAMP_ATTENUATION := 1.0
const LAMP_SHADOW_BIAS := 0.0
const LAMP_SIZE := Vector2(1.436, 0.228)  # tamanho fixo (largura x altura)
const LAMP_AUTO_SIZE := false             # true = usa a pegada X/Z da mesh em vez de LAMP_SIZE
const LAMP_SHADOWS := true
const LAMP_ROTATION_X := -90.0            # -90 = emite para baixo (lâmpada de teto). 0 = emite para -Z
const LAMP_Y_OFFSET := 0.01               # afasta a luz da base da mesh (evita z-fighting/sombra)

# --- AudioStreamPlayer3D automáticos (portas e interruptores) ---
const AUDIO_ROOT := "res://Audio/"
const AUDIO_EXTENSIONS := ["ogg", "wav", "mp3"]
const AUDIO_UNIT_SIZE := 10.0
const AUDIO_MAX_DISTANCE := 20.0
const AUDIO_BUS := &"Master"              # troque pelo bus de SFX quando existir

const DOOR_SOUNDS := {
	"SoundOpen":   ["sound_open",   "Door/open"],
	"SoundClose":  ["sound_close",  "Door/close"],
	"SoundLocked": ["sound_locked", "Door/locked"],
	"SoundUnlock": ["sound_unlock", "Door/unlock"],
}
const SWITCH_SOUNDS := {
	"Click": ["som", "Switch/click"],
}

# --- Sufixos de colisão para estáticos ---
const COL_SUFFIX := "-col"         # trimesh (padrão Blender/Godot)
const STATIC_SUFFIX := "-coll"     # trimesh (preciso, bom p/ cenário)
const BOX_SUFFIX := "-box"         # 1 caixa (AABB da mesh): a mais barata
const CONVEX_SUFFIX := "-convex"   # convex hull
const STATIC_USE_CONVEX := false   # só afeta o -col/-coll: false = trimesh; true = convex hull

# --- Física ---
const DENSITY := 250.0          # kg/m³ (o "fill" já compensa o volume vazio)
const FILL_FACTOR := 0.6        # mesh raramente preenche 100% do AABB
const MIN_MASS := 0.2
const MAX_MASS := 80.0

# Meshes com AABB menor que isso usam convex hull; maiores usam caixa (mais barato)
const CONVEX_MAX_LONGEST_SIDE := 1.5

# false = a mesh original é movida para dentro do novo corpo (recomendado)
# true  = a original fica escondida no lugar e o corpo recebe uma cópia
const KEEP_ORIGINAL_HIDDEN := false

# Custom property do Blender que guarda o nome da collection de cada objeto
const COLLECTION_PROP := "collection"

# --- Grama: mesh com nome começando em "Grass" (ex.: "Grass_Yellow.001") ou na collection "Grass".
# Recebe o Grass.gdshader e cópias da MESMA mesh viram um MultiMesh por pedaço do mapa (bem mais leve).
# Dica: duplique no Blender com Alt+D (cópia ligada): todas as cópias usam a mesma mesh -> 1 MultiMesh.
const GRASS_PREFIX := "Grass"
const GRASS_COLLECTION := "Grass"
const GRASS_SHADER := "res://Assets/Shaders/Grass.gdshader"
## Material base da grama: cada tipo de grama recebe uma CÓPIA dele, trocando só a textura (do Blender)
## e a altura (blade_height). Vento, cores, SSS, pisoteio etc. vêm daqui: edite o .tres e reimporte.
## Sem o arquivo, cai no GRASS_SHADER com os valores padrão.
const GRASS_MATERIAL := "res://Assets/Shaders/Materials/Grass.tres"
const GRASS_SCRIPT := "uid://3wotnn4ai1qu"           # GrassField
## Lado (m) de cada pedaço: pedaços longe da câmera nem são desenhados.
const GRASS_CHUNK_SIZE := 16.0
## Distância em que um pedaço some (maior que o fade_end do shader + meio pedaço).
const GRASS_VISIBILITY_RANGE := 50.0

# --- Replacers: objeto com "_Replace" no fim do nome é trocado por uma cena pronta de REPLACERS_DIR.
# "SM-GlowingMushroom_Replace" (ou "_Replace.001", "_Replace_002"...) -> sm_glowing_mushroom.tscn.
# A busca ignora maiúsculas, "-", "_" e espaços (SM-GlowingMushroom = sm_glowing_mushroom) e olha subpastas.
# A cena entra com a mesma posição/rotação/escala e o objeto do Blender (com os filhos) some.
# Sem cena com esse nome: o objeto fica como está e aparece um aviso.
const REPLACERS_DIR := "res://Levels/Assets/Replacers"
const REPLACE_SUFFIX := "_Replace"

var _sounds_created := 0
var _sounds_loaded := 0

var _tag_regex := {}         # tag -> RegEx
var _shader_cache := {}      # caminho -> Shader
var _uniform_cache := {}     # caminho -> {nome_do_uniform: true}
var _material_cache := {}    # "caminho|id do material original" -> ShaderMaterial
var _shaded_count := 0
var _item_index := {}          # nome do .tres em minúsculas -> caminho (montado 1x por import)
var _item_scenes_saved := {}   # caminho da cena -> true (cada item gera a cena 1x por import)
var _items_linked := 0
var _grass_meshes := {}        # id da mesh original -> cópia com o material de grama
var _grass_base: ShaderMaterial  # GRASS_MATERIAL carregado (null = só o shader)
var _replacer_index := {}      # nome normalizado -> caminho da cena (montado 1x por import)
var _replace_regex: RegEx

func _post_import(scene: Node) -> Object:
	_sounds_created = 0
	_sounds_loaded = 0
	_item_index.clear()
	_item_scenes_saved.clear()
	_items_linked = 0

	var anim_player := _find_animation_player(scene)
	if !anim_player:
		push_error("Não foi encontrado um animation player na cena.")
	_organize(scene)
	_replace_with_scenes(scene)
	_build_grass(scene)
	var created_zones := _build_trigger_zones(scene)

	var pickables: Array[MeshInstance3D] = []
	var statics: Array[MeshInstance3D] = []
	var doors: Array[MeshInstance3D] = []
	var lamps: Array[MeshInstance3D] = []
	var switches: Array[MeshInstance3D] = []
	var invisibles: Array[MeshInstance3D] = []
	var buttons: Array[MeshInstance3D] = []
	var levers: Array[MeshInstance3D] = []
	var animateds: Array[Node3D] = []
	_collect(scene, pickables, statics, doors, lamps, switches, invisibles, buttons, levers, animateds)

	for mesh_node in lamps:
		_add_lamp_light(scene, mesh_node)
	for mesh_node in switches:
		_replace_with_light_switch(scene, mesh_node)

	var created_buttons: Array[Node3D] = []
	created_buttons.append_array(created_zones)
	for mesh_node in buttons:
		var btn := _replace_with_button(scene, mesh_node, anim_player)
		if btn:
			created_buttons.append(btn)
	for mesh_node in levers:
		var lever := _replace_with_button(scene, mesh_node, anim_player, LEVER_ANIM_SUFFIX)
		if lever:
			created_buttons.append(lever)

	for mesh_node in pickables:
		_replace_with_pickable(scene, mesh_node)
	for mesh_node in doors:
		_replace_with_door(scene, mesh_node)
	for mesh_node in statics:
		_replace_with_static(scene, mesh_node)
	for mesh_node in invisibles:
		_replace_with_invisibles(scene, mesh_node)
	# Por último: o objeto animado leva junto os filhos já processados.
	for mesh_node in animateds:
		_replace_with_animated(scene, mesh_node, anim_player)

	for btn in created_buttons:
		_link_prop_targets(scene, btn)
		
	_shader_cache.clear()
	_uniform_cache.clear()
	_material_cache.clear()
	_shaded_count = 0
	
	print("[PostImport] %d mesh(es) com shader por tag, %d material(is) criado(s)." % [_shaded_count, _material_cache.size()])
	print("[PostImport] %d item(ns) ligado(s) a um .tres de %s." % [_items_linked, ITEMS_DATA_DIR])
	print("[PostImport] %d I_PK, %d porta(s), %d interruptor(es), %d botão(ões), %d alavanca(s), %d animado(s), %d lâmpada(s), %d estático(s) e %d invisível(is) processado(s)." % [pickables.size(), doors.size(), switches.size(), buttons.size(), levers.size(), animateds.size(), lamps.size(), statics.size(), invisibles.size()])
	print("[PostImport] %d AudioStreamPlayer3D criado(s), %d com som carregado, %d vazio(s)." % [_sounds_created, _sounds_loaded, _sounds_created - _sounds_loaded])
	return scene


func _has_invisible_tag(n: String) -> bool:
	return n.contains(INVISIBLE_SUFFIX)


func _strip_invisible_tag(n: String) -> String:
	return n.replace(INVISIBLE_SUFFIX, "").strip_edges()


func _is_static_name(n: String) -> bool:
	var clean := _strip_invisible_tag(n)
	return (
		clean.ends_with(COL_SUFFIX)
		or clean.ends_with(STATIC_SUFFIX)
		or clean.ends_with(BOX_SUFFIX)
		or clean.ends_with(CONVEX_SUFFIX)
	)


func _strip_static_suffix(n: String) -> String:
	var s := _strip_invisible_tag(n)
	for suffix in [STATIC_SUFFIX, COL_SUFFIX, BOX_SUFFIX, CONVEX_SUFFIX]:
		s = s.trim_suffix(suffix)
	return s.strip_edges()


func _collect(node: Node, pickables: Array[MeshInstance3D], statics: Array[MeshInstance3D], doors: Array[MeshInstance3D], lamps: Array[MeshInstance3D], switches: Array[MeshInstance3D], invisibles: Array[MeshInstance3D], buttons: Array[MeshInstance3D], levers: Array[MeshInstance3D], animateds: Array[Node3D]) -> void:
	# A_ (mesh ou Empty): vira objeto animado; os filhos continuam sendo processados normalmente.
	if node is Node3D and String(node.name).begins_with(ANIMATED_PREFIX):
		if node is MeshInstance3D:
			_apply_shader_tag(node)
		animateds.append(node)
		for child in node.get_children():
			_collect(child, pickables, statics, doors, lamps, switches, invisibles, buttons, levers, animateds)
		return
	if node is MeshInstance3D:
		# Tag de shader primeiro: aplica o material e tira a tag do nome antes das outras regras.
		_apply_shader_tag(node)
		var node_name := String(node.name)
		var is_invis := _has_invisible_tag(node_name)

		# Se tem -invis, já marca para ficar invisível (mas continua avaliando se também tem -col/-box/etc.)
		if is_invis:
			invisibles.append(node)

		# Lâmpada não dá return: a mesh ainda pode ser pickable/estática/porta
		if node_name.begins_with(LAMP_PREFIX):
			lamps.append(node)
		# Porta é checada primeiro (o nome dela também pode terminar com -coll/-col)
		if node_name.begins_with(DOOR_PREFIX):
			doors.append(node)
			return
		if node_name.begins_with(BUTTON_PREFIX):
			buttons.append(node)
			return
		if node_name.begins_with(LEVER_PREFIX):
			levers.append(node)
			return
		if node_name.begins_with(LIGHT_PREFIX):
			switches.append(node)
			return
		if _has_prefix(node_name):
			pickables.append(node)
			return
		if _is_static_name(node_name):
			statics.append(node)
			return
		if is_invis:
			# Só tinha -invis sem colisão: limpa o sufixo do nome do nó
			node.name = _strip_invisible_tag(node_name)
			return

	for child in node.get_children():
		_collect(child, pickables, statics, doors, lamps, switches, invisibles, buttons, levers, animateds)


# =====================================================================
# COLLECTIONS DO BLENDER -> NÓS + GROUPS
# =====================================================================
func _get_collection(n: Node) -> String:
	if n.has_meta("extras"):
		var ex = n.get_meta("extras")
		if ex is Dictionary and ex.has(COLLECTION_PROP):
			return str(ex[COLLECTION_PROP]).strip_edges()
	if n.has_meta(COLLECTION_PROP):
		return str(n.get_meta(COLLECTION_PROP)).strip_edges()
	return ""


func _organize(scene: Node) -> void:
	var containers := {}
	for child in scene.get_children():
		var cname := _get_collection(child)
		if cname == "":
			continue

		var container: Node3D
		if containers.has(cname):
			container = containers[cname]
		else:
			container = Node3D.new()
			container.name = cname
			scene.add_child(container)
			container.owner = scene
			containers[cname] = container

		scene.remove_child(child)
		container.add_child(child)
		_set_owner_recursive(child, scene)
		child.add_to_group(cname, true)

	if containers.is_empty():
		push_warning("[PostImport] Nenhum objeto com a propriedade '%s'. Rode o script Python no Blender." % COLLECTION_PROP)


func _has_prefix(n: String) -> bool:
	return n.begins_with(PREFIX)


func _clean_name(n: String) -> String:
	var s := _strip_invisible_tag(n)
	if s.begins_with(PREFIX):
		s = s.substr(PREFIX.length())
	return s.lstrip("_- ")


# =====================================================================
# ÁUDIO (AudioStreamPlayer3D)
# =====================================================================
func _find_audio(path_base: String) -> AudioStream:
	for ext in AUDIO_EXTENSIONS:
		var path: String = "%s%s.%s" % [AUDIO_ROOT, path_base, ext]
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is AudioStream:
				return res
	return null


func _add_sound(scene: Node, body: Node, node_name: String, export_name: String, path_base: String) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = node_name
	player.unit_size = AUDIO_UNIT_SIZE
	player.max_distance = AUDIO_MAX_DISTANCE
	player.bus = AUDIO_BUS
	player.stream = _find_audio(path_base)

	body.add_child(player)
	player.owner = scene

	body.set(export_name, player)

	_sounds_created += 1
	if player.stream != null:
		_sounds_loaded += 1
	return player


func _add_sounds(scene: Node, body: Node, table: Dictionary) -> void:
	for node_name in table:
		var info: Array = table[node_name]
		_add_sound(scene, body, node_name, info[0], info[1])


# =====================================================================
# LÂMPADA (AreaLight3D)
# =====================================================================
func _add_lamp_light(scene: Node, mesh_node: MeshInstance3D) -> AreaLight3D:
	if mesh_node.mesh == null:
		return null

	var obj_scale := mesh_node.transform.basis.get_scale().abs()
	var safe_scale := Vector3(maxf(obj_scale.x, 0.0001), maxf(obj_scale.y, 0.0001), maxf(obj_scale.z, 0.0001))
	var aabb := mesh_node.mesh.get_aabb()

	var center := aabb.position + aabb.size * 0.5
	var local_pos := Vector3(center.x, aabb.position.y - LAMP_Y_OFFSET / safe_scale.y, center.z)

	var light := AreaLight3D.new()
	var lamp_name := _strip_static_suffix(String(mesh_node.name)).trim_prefix(LAMP_PREFIX)
	light.name = "Light_" + lamp_name
	light.area_range = LAMP_RANGE
	light.area_attenuation = LAMP_ATTENUATION
	light.area_normalize_energy = true
	if LAMP_AUTO_SIZE:
		light.area_size = Vector2(aabb.size.x * obj_scale.x, aabb.size.z * obj_scale.z)
	else:
		light.area_size = LAMP_SIZE
	light.light_energy = LAMP_ENERGY
	light.shadow_bias = LAMP_SHADOW_BIAS
	light.light_indirect_energy = LAMP_INDIRECT_ENERGY
	light.light_bake_mode = Light3D.BAKE_STATIC
	light.shadow_enabled = LAMP_SHADOWS

	var rot := Basis(Vector3.RIGHT, deg_to_rad(LAMP_ROTATION_X))
	light.transform = Transform3D(Basis.from_scale(Vector3.ONE / safe_scale) * rot, local_pos)

	mesh_node.add_child(light)
	light.owner = scene
	return light


# =====================================================================
# INTERRUPTOR DE LUZ
# =====================================================================
func _replace_with_light_switch(scene: Node, mesh_node: MeshInstance3D) -> void:
	if mesh_node.mesh == null:
		push_warning("[PostImport] %s sem mesh, ignorado." % mesh_node.name)
		return

	var parent := mesh_node.get_parent()
	var index := mesh_node.get_index()
	var xf := mesh_node.transform
	var obj_scale := xf.basis.get_scale().abs()

	var sw_name := _strip_static_suffix(String(mesh_node.name))
	if sw_name == "":
		sw_name = "LightSwitch"

	parent.remove_child(mesh_node)

	var body := StaticBody3D.new()
	body.set_script(load(LIGHT_SWITCH_SCRIPT))
	body.name = sw_name
	body.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	parent.add_child(body)
	parent.move_child(body, index)
	body.owner = scene

	body.add_child(mesh_node)
	mesh_node.name = "Mesh"
	mesh_node.transform = Transform3D(Basis.from_scale(obj_scale), Vector3.ZERO)
	_set_owner_recursive(mesh_node, scene)

	var interactable := Node.new()
	interactable.set_script(load(INTERACTABLE_SCRIPT))
	interactable.name = "InteractableComponent"
	body.add_child(interactable)
	interactable.owner = scene

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = _make_static_shape(mesh_node.mesh, obj_scale)
	body.add_child(col)
	col.owner = scene

	_add_sounds(scene, body, SWITCH_SOUNDS)


# =====================================================================
# BOTÃO (I_Button) — InteractableComponent + colisão + animação do .blend
# =====================================================================
func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found:
			return found
	return null


func _find_animation_key(player: AnimationPlayer, anim_name: String) -> StringName:
	if player.has_animation(anim_name):
		return StringName(anim_name)
	for key in player.get_animation_list():
		if String(key).ends_with("/" + anim_name):
			return key
	return &""


func _remove_animation(player: AnimationPlayer, key: StringName) -> void:
	var s := String(key)
	var lib_name := StringName(s.get_slice("/", 0)) if s.contains("/") else &""
	var anim_key := StringName(s.get_slice("/", 1)) if s.contains("/") else key
	if player.has_animation_library(lib_name):
		player.get_animation_library(lib_name).remove_animation(anim_key)


func _replace_with_button(scene: Node, mesh_node: MeshInstance3D, anim_player: AnimationPlayer, anim_suffix: String = BUTTON_ANIM_SUFFIX) -> StaticBody3D:
	if mesh_node.mesh == null:
		push_warning("[PostImport] %s sem mesh, ignorado." % mesh_node.name)
		return null

	var parent := mesh_node.get_parent()
	var index := mesh_node.get_index()
	var xf := mesh_node.transform
	var obj_scale := xf.basis.get_scale().abs()
	var aabb := mesh_node.mesh.get_aabb()

	var raw_name := String(mesh_node.name)
	var btn_name := _strip_static_suffix(raw_name)
	if btn_name == "":
		btn_name = "Button"
	var anim_name := btn_name + anim_suffix

	parent.remove_child(mesh_node)

	var body_xf := Transform3D(xf.basis.orthonormalized(), xf.origin)
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false   # com true a AnimationPlayer não move o corpo quando gira e move junto
	body.set_script(load(BUTTON_SCRIPT))
	body.name = btn_name
	body.transform = body_xf
	parent.add_child(body)
	parent.move_child(body, index)
	body.owner = scene

	body.add_child(mesh_node)
	mesh_node.name = "Mesh"
	mesh_node.transform = Transform3D(Basis.from_scale(obj_scale), Vector3.ZERO)
	_set_owner_recursive(mesh_node, scene)

	var interactable := Node.new()
	interactable.set_script(load(INTERACTABLE_SCRIPT))
	interactable.name = "InteractableComponent"
	body.add_child(interactable)
	interactable.owner = scene

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var box := BoxShape3D.new()
	box.size = aabb.size * obj_scale + Vector3.ONE * BUTTON_COLLISION_PADDING
	col.shape = box
	col.position = (aabb.position + aabb.size * 0.5) * obj_scale
	body.add_child(col)
	col.owner = scene

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	body.add_child(player)
	player.owner = scene

	var src_key := _find_animation_key(anim_player, anim_name) if anim_player else &""
	if src_key == &"":
		push_warning("[PostImport] %s: animação '%s' não encontrada no AnimationPlayer do .blend (a action foi exportada?)." % [btn_name, anim_name])
	else:
		var src := anim_player.get_animation(src_key)
		# O corpo inteiro anima (a colisão termina no lugar certo); escala vai para a Mesh.
		var anim := _build_animated_animation(src, raw_name)
		if anim.get_track_count() == 0:
			push_warning("[PostImport] %s: '%s' não tem tracks para o objeto '%s'." % [btn_name, anim_name, raw_name])
		else:
			var lib := AnimationLibrary.new()
			lib.add_animation(anim_name, anim)
			player.add_animation_library(&"", lib)
			if anim.get_track_count() == src.get_track_count():
				_remove_animation(anim_player, src_key)

	body.set("animation_player", player)
	body.set("animation_name", StringName(anim_name))
	body.set("one_shot", _to_bool(_get_prop(mesh_node, "one_shot", false)))
	body.set("toggle", _to_bool(_get_prop(mesh_node, "toggle", false)))
	var targets := str(_get_prop(mesh_node, "target", "")).strip_edges()
	if targets != "":
		body.set_meta(&"_pi_targets", targets)   # resolvido em _link_prop_targets e apagado
	return body


# =====================================================================
# PORTA
# =====================================================================
func _replace_with_door(scene: Node, mesh_node: MeshInstance3D) -> void:
	var body := _build_door(scene, mesh_node)
	if body:
		_apply_door_props(body, mesh_node)


func _build_door(scene: Node, mesh_node: MeshInstance3D) -> AnimatableBody3D:
	if mesh_node.mesh == null:
		push_warning("[PostImport] %s sem mesh, ignorado." % mesh_node.name)
		return null

	var parent := mesh_node.get_parent()
	var index := mesh_node.get_index()
	var xf := mesh_node.transform
	var obj_scale := xf.basis.get_scale().abs()

	var door_name := _strip_static_suffix(String(mesh_node.name))
	if door_name == "":
		door_name = "Door"

	parent.remove_child(mesh_node)

	var body := AnimatableBody3D.new()
	body.set_script(load(DOOR_SCRIPT))
	body.name = door_name
	body.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	parent.add_child(body)
	parent.move_child(body, index)
	body.owner = scene

	body.add_child(mesh_node)
	mesh_node.name = "Mesh"
	mesh_node.transform = Transform3D(Basis.from_scale(obj_scale), Vector3.ZERO)
	_set_owner_recursive(mesh_node, scene)

	var interactable := InteractableComponent.new()
	if door_name.contains("NIBP"):
		interactable.playerCanInteract = false
	interactable.name = "InteractableComponent"
	body.add_child(interactable)
	interactable.owner = scene

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = _make_static_shape(mesh_node.mesh, obj_scale)
	body.add_child(col)
	col.owner = scene

	_add_sounds(scene, body, DOOR_SOUNDS)
	return body


func _apply_door_props(body: AnimatableBody3D, mesh_node: MeshInstance3D) -> void:
	var item_name := str(_get_prop(mesh_node, "need_item", "")).strip_edges()
	if item_name != "":
		var path := _find_item_path(item_name)
		var data: Resource = load(path) if path != "" else null
		if data is ItemData:
			body.set("need_item", data)
			body.set("requires_key", true)
		else:
			push_warning("[PostImport] %s: need_item '%s' não encontrado em %s." % [body.name, item_name, ITEMS_DATA_DIR])
	body.set("consume_key", _to_bool(_get_prop(mesh_node, "consume_key", false)))
	body.set("remote_only", _to_bool(_get_prop(mesh_node, "locked", false)))
	match str(_get_prop(mesh_node, "open_side", "")).strip_edges().to_lower():
		"front", "frente":
			body.set("open_side", 1)
		"back", "tras", "trás":
			body.set("open_side", 2)
	var ang = _get_prop(mesh_node, "angle", null)
	if ang != null:
		body.set("angle", float(ang))
	var dur = _get_prop(mesh_node, "duration", null)
	if dur != null:
		body.set("duration", float(dur))


# =====================================================================
# ESTÁTICO (-col/-coll = trimesh · -box = caixa · -convex = convex hull)
# =====================================================================
func _replace_with_static(scene: Node, mesh_node: MeshInstance3D) -> void:
	if mesh_node.mesh == null:
		push_warning("[PostImport] %s sem mesh, ignorado." % mesh_node.name)
		return

	var parent := mesh_node.get_parent()
	var index := mesh_node.get_index()
	var original_xform := mesh_node.transform
	var obj_scale := original_xform.basis.get_scale().abs()

	# Remove -invis antes de verificar o sufixo de colisão (-col, -coll, -box, -convex)
	var raw_name := String(mesh_node.name)
	var clean_for_mode := _strip_invisible_tag(raw_name)
	var mode := "trimesh"
	if clean_for_mode.ends_with(BOX_SUFFIX):
		mode = "box"
	elif clean_for_mode.ends_with(CONVEX_SUFFIX):
		mode = "convex"

	var static_name := _strip_static_suffix(raw_name)
	if static_name == "":
		static_name = "Static"

	parent.remove_child(mesh_node)

	var body := StaticBody3D.new()
	body.name = static_name
	body.transform = Transform3D(original_xform.basis.orthonormalized(), original_xform.origin)

	parent.add_child(body)
	parent.move_child(body, index)
	body.owner = scene

	body.add_child(mesh_node)
	mesh_node.name = "Mesh"
	mesh_node.transform = Transform3D(Basis.from_scale(obj_scale), Vector3.ZERO)
	_set_owner_recursive(mesh_node, scene)

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var aabb := mesh_node.mesh.get_aabb()
	match mode:
		"box":
			var box := BoxShape3D.new()
			box.size = aabb.size * obj_scale
			col.shape = box
			col.position = (aabb.position + aabb.size * 0.5) * obj_scale
		"convex":
			col.shape = _make_convex_shape(mesh_node.mesh, obj_scale)
		_:
			col.shape = _make_static_shape(mesh_node.mesh, obj_scale)
	body.add_child(col)
	col.owner = scene


func _replace_with_invisibles(scene: Node, mesh_node: MeshInstance3D) -> void:
	mesh_node.hide()


func _make_static_shape(mesh: Mesh, obj_scale: Vector3) -> Shape3D:
	if STATIC_USE_CONVEX:
		var convex := _make_convex_shape(mesh, obj_scale)
		if convex:
			return convex

	var trimesh := mesh.create_trimesh_shape() as ConcavePolygonShape3D
	if trimesh:
		var faces := trimesh.get_faces()
		for i in faces.size():
			faces[i] *= obj_scale
		trimesh.set_faces(faces)
		return trimesh

	var box := BoxShape3D.new()
	box.size = mesh.get_aabb().size * obj_scale
	return box


func _make_convex_shape(mesh: Mesh, obj_scale: Vector3) -> Shape3D:
	var convex := mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
	if convex:
		var pts := convex.points
		for i in pts.size():
			pts[i] *= obj_scale
		convex.points = pts
		return convex

	var box := BoxShape3D.new()
	box.size = mesh.get_aabb().size * obj_scale
	return box


# =====================================================================
# PICKABLE
# =====================================================================
func _replace_with_pickable(scene: Node, mesh_node: MeshInstance3D) -> void:
	if mesh_node.mesh == null:
		push_warning("[PostImport] %s sem mesh, ignorado." % mesh_node.name)
		return

	var parent := mesh_node.get_parent()
	var index := mesh_node.get_index()
	var original_xform := mesh_node.transform
	var obj_scale := original_xform.basis.get_scale().abs()
	var aabb := mesh_node.mesh.get_aabb()
	var size := aabb.size * obj_scale

	var pickable_name := _clean_name(mesh_node.name)
	if pickable_name == "":
		pickable_name = "Pickable"

	if not KEEP_ORIGINAL_HIDDEN:
		parent.remove_child(mesh_node)

	var body: RigidBody3D = load(PICKABLE_SCRIPT).new()
	body.name = pickable_name
	body.transform = Transform3D(original_xform.basis.orthonormalized(), original_xform.origin)

	_apply_physics(body, size)

	parent.add_child(body)
	parent.move_child(body, index)
	body.owner = scene

	var visual: MeshInstance3D
	if KEEP_ORIGINAL_HIDDEN:
		visual = mesh_node.duplicate() as MeshInstance3D
		mesh_node.visible = false
		body.add_child(visual)
	else:
		body.add_child(mesh_node)
		visual = mesh_node

	visual.name = "Mesh"
	visual.transform = Transform3D(Basis.from_scale(obj_scale), Vector3.ZERO)
	visual.visible = true
	_set_owner_recursive(visual, scene)

	var interactable := Node.new()
	interactable.set_script(load(INTERACTABLE_SCRIPT))
	interactable.name = "InteractableComponent"
	body.add_child(interactable)
	interactable.owner = scene

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = _make_shape(visual.mesh, aabb, obj_scale, size)
	body.add_child(col)
	col.owner = scene
	if col.shape is BoxShape3D:
		col.position = (aabb.position + aabb.size * 0.5) * obj_scale

	_link_item_data(body, pickable_name)


# =====================================================================
# ITENS (I_PK -> ItemsData/<Nome>.tres)
# =====================================================================
## Liga o PickableBody ao ItemData de mesmo nome e gera a cena do item (para largar e para o ícone).
func _link_item_data(body: RigidBody3D, pickable_name: String) -> void:
	var base := _item_base_name(pickable_name)
	var path: String = _get_item_index().get(base.to_lower(), "")
	if path == "":
		print("[PostImport] %s: sem %s/%s.tres; fica só como objeto pegável." % [pickable_name, ITEMS_DATA_DIR, base])
		return
	var data := load(path) as ItemData
	if data == null:
		push_warning("[PostImport] %s não é um ItemData." % path)
		return
	body.set("id_item", data)
	_items_linked += 1
	_save_item_scene(body, data)


## "CanGiantLobster_01" / "CanGiantLobster.001" / "CanGiantLobster 2" -> "CanGiantLobster".
func _item_base_name(n: String) -> String:
	var re := RegEx.create_from_string("[-_. ]*\\d+$")
	return re.sub(n, "").strip_edges()


func _get_item_index() -> Dictionary:
	if _item_index.is_empty():
		_index_items(ITEMS_DATA_DIR)
	return _item_index


func _index_items(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.get_extension() in ["tres", "res"]:
			var key := f.get_basename().to_lower()
			if _item_index.has(key):
				push_warning("[PostImport] Dois itens chamados '%s' em %s; usando o primeiro." % [f.get_basename(), ITEMS_DATA_DIR])
			else:
				_item_index[key] = dir.path_join(f)
	for d in DirAccess.get_directories_at(dir):
		_index_items(dir.path_join(d))


## Salva o objeto como cena própria (ItemsData/Scenes/<id>.tscn) e grava o caminho no .tres.
## Se o .tres já aponta para OUTRA cena (escolhida à mão), não mexe.
func _save_item_scene(body: RigidBody3D, data: ItemData) -> void:
	var scene_path := ITEM_SCENES_DIR.path_join(data.resource_path.get_file().get_basename() + ".tscn")
	if data.world_scene_path != "" and data.world_scene_path != scene_path:
		return
	if _item_scenes_saved.has(scene_path):
		return
	_item_scenes_saved[scene_path] = true

	var copy := body.duplicate() as Node3D
	copy.name = scene_path.get_file().get_basename()
	copy.transform = Transform3D.IDENTITY
	for c in copy.get_children():
		_set_owner_recursive(c, copy)
	_detach_resources(copy)
	var packed := PackedScene.new()
	var err := packed.pack(copy)
	copy.free()
	if err != OK:
		push_warning("[PostImport] Não foi possível empacotar a cena de %s (erro %d)." % [data.resource_path, err])
		return
	DirAccess.make_dir_recursive_absolute(ITEM_SCENES_DIR)
	err = ResourceSaver.save(packed, scene_path)
	if err != OK:
		push_warning("[PostImport] Não foi possível salvar %s (erro %d)." % [scene_path, err])
		return
	if data.world_scene_path != scene_path:
		data.world_scene_path = scene_path
		ResourceSaver.save(data, data.resource_path)
	print("[PostImport] Cena do item salva: %s" % scene_path)


## A cena do item recebe CÓPIAS das meshes/materiais/formas: salvar a cena não pode "roubar" os
## recursos do .glb da fase (eles passariam a apontar para o .tscn do item).
func _detach_resources(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			mi.mesh = mi.mesh.duplicate(true)
		if mi.material_override != null:
			mi.material_override = mi.material_override.duplicate(true)
		for i in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(i)
			if m != null:
				mi.set_surface_override_material(i, m.duplicate(true))
	elif node is CollisionShape3D and (node as CollisionShape3D).shape != null:
		var col := node as CollisionShape3D
		col.shape = col.shape.duplicate(true)
	for c in node.get_children():
		_detach_resources(c)


func _make_shape(mesh: Mesh, aabb: AABB, obj_scale: Vector3, size: Vector3) -> Shape3D:
	var longest := maxf(size.x, maxf(size.y, size.z))

	if longest <= CONVEX_MAX_LONGEST_SIDE:
		var convex := mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
		if convex:
			var pts := convex.points
			for i in pts.size():
				pts[i] *= obj_scale
			convex.points = pts
			return convex

	var box := BoxShape3D.new()
	box.size = size
	return box


func _apply_physics(body: RigidBody3D, size: Vector3) -> void:
	var volume := size.x * size.y * size.z * FILL_FACTOR
	var mass := clampf(volume * DENSITY, MIN_MASS, MAX_MASS)
	var longest := maxf(size.x, maxf(size.y, size.z))

	body.mass = snappedf(mass, 0.01)
	body.continuous_cd = longest < 0.5

	body.set("pull_strength", clampf(14.0 - mass * 0.15, 5.0, 14.0))
	body.set("max_speed", clampf(9.0 - mass * 0.08, 3.0, 9.0))
	body.set("rotation_strength", clampf(10.0 - mass * 0.15, 3.0, 10.0))
	body.set("throw_speed", clampf(10.0 - mass * 0.15, 3.0, 10.0))
	body.set("break_distance", 1.6 + longest * 0.5)

func _apply_shader_tag(mesh_node: MeshInstance3D) -> void:
	var n := String(mesh_node.name)
	var applied := ""
	for tag in SHADER_TAGS:
		var re := _get_tag_regex(tag)
		if re.search(n) == null:
			continue
		if applied == "":
			_apply_shader(mesh_node, SHADER_TAGS[tag])
			applied = tag
		else:
			push_warning("[PostImport] %s: tem '%s' e '%s'; usando só '%s'." % [n, applied, tag, applied])
		n = re.sub(n, "", true)   # tira a tag e o separador da esquerda
	if applied == "":
		return
	# Limpa separadores que sobraram: "Parede_-col" -> "Parede-col", "__" -> "_", bordas.
	n = n.replace("_-", "-").replace("__", "_").lstrip("_- ").rstrip("_ ")
	mesh_node.name = n if n != "" else "Mesh"


## Tag como palavra inteira: início ou separador antes, e nada alfanumérico depois.
func _get_tag_regex(tag: String) -> RegEx:
	if not _tag_regex.has(tag):
		var re := RegEx.new()
		re.compile("(?i)(^|[-_ ])" + tag + "(?![A-Za-z0-9])")
		_tag_regex[tag] = re
	return _tag_regex[tag]

var _brush_noise: NoiseTexture2D   # junto das outras variáveis do script

func _apply_shader(mesh_node: MeshInstance3D, shader_path: String) -> void:
	if mesh_node.mesh == null:
		return
	var shader := _get_shader(shader_path)
	if shader == null:
		return
	for i in mesh_node.mesh.get_surface_count():
		var src := mesh_node.get_active_material(i)
		var key := "%s|%d" % [shader_path, src.get_instance_id() if src else 0]
		var mat: ShaderMaterial = _material_cache.get(key)
		if mat == null:
			mat = ShaderMaterial.new()
			mat.shader = shader
			mat.resource_name = "%s_%s" % [src.resource_name if src else "Default", shader_path.get_file().get_basename()]
			_copy_material_params(src, mat, shader_path, mesh_node.name)
			if shader_path.get_file().get_basename() == "Painting":
				mat.set_shader_parameter("albedo_nearest", true)
				mat.set_shader_parameter("brush_texture", _get_brush_noise())
			_material_cache[key] = mat
		mesh_node.set_surface_override_material(i, mat)
	_shaded_count += 1


## Um noise só, compartilhado por todos os materiais Painting deste import.
func _get_brush_noise() -> NoiseTexture2D:
	if _brush_noise == null:
		_brush_noise = NoiseTexture2D.new()
		_brush_noise.seamless = true
		_brush_noise.noise = FastNoiseLite.new()
	return _brush_noise


func _get_shader(path: String) -> Shader:
	if _shader_cache.has(path):
		return _shader_cache[path]
	var shader: Shader = load(path) if ResourceLoader.exists(path) else null
	if shader == null:
		push_warning("[PostImport] Shader '%s' não encontrado." % path)
		return null
	var names := {}
	for u in shader.get_shader_uniform_list():
		names[u.name] = true
	_shader_cache[path] = shader
	_uniform_cache[path] = names
	return shader


## Copia albedo (cor + textura) e afins do material do Blender para os uniforms que o shader tiver.
## Sem material (ou material que não é StandardMaterial3D), usa os padrões de um StandardMaterial3D,
## para o PSX (que não tem valores padrão) não ficar preto.
func _copy_material_params(src: Material, mat: ShaderMaterial, shader_path: String, mesh_name: String) -> void:
	if src != null and not (src is BaseMaterial3D):
		push_warning("[PostImport] %s: material '%s' não é StandardMaterial3D; usando valores padrão." % [mesh_name, src.resource_name])
	var base: BaseMaterial3D = src if src is BaseMaterial3D else StandardMaterial3D.new()
	var uniforms: Dictionary = _uniform_cache[shader_path]
	for prop in SHADER_PARAM_MAP:
		for uniform_name in SHADER_PARAM_MAP[prop]:
			if uniforms.has(uniform_name):
				mat.set_shader_parameter(uniform_name, base.get(prop))
				break

# =====================================================================
# GRAMA ("Grass..." -> MultiMesh com Grass.gdshader)
# =====================================================================
func _build_grass(scene: Node) -> void:
	var found: Array[MeshInstance3D] = []
	_find_grass(scene, found, false)
	if found.is_empty():
		return
	var base := load(GRASS_MATERIAL) as ShaderMaterial if ResourceLoader.exists(GRASS_MATERIAL) else null
	if base == null:
		push_warning("[PostImport] Material de grama '%s' não encontrado; usando %s com valores padrão." % [GRASS_MATERIAL, GRASS_SHADER])
	var shader := _get_shader(base.shader.resource_path if base != null and base.shader != null else GRASS_SHADER)
	if shader == null:
		push_warning("[PostImport] Grama ignorada: sem shader (confira GRASS_MATERIAL / GRASS_SHADER).")
		return
	_grass_base = base
	_grass_meshes.clear()
	var groups := {}   # "mesh|x|z" -> {mesh, name, xforms}
	for mi in found:
		if mi.mesh == null:
			continue
		if mi.get_child_count() > 0:
			push_warning("[PostImport] %s: grama com filhos; os filhos serão descartados." % mi.name)
		var xf := _scene_transform(mi, scene)
		var cell := Vector2i(floori(xf.origin.x / GRASS_CHUNK_SIZE), floori(xf.origin.z / GRASS_CHUNK_SIZE))
		var key := "%d|%d|%d" % [mi.mesh.get_instance_id(), cell.x, cell.y]
		if not groups.has(key):
			groups[key] = {
				"mesh": _grass_mesh(mi, shader),
				"name": "%s_%d_%d" % [_grass_base_name(mi.name), cell.x, cell.y],
				"xforms": [],
			}
		groups[key].xforms.append(xf)

	var root := scene.get_node_or_null(GRASS_COLLECTION) as Node3D
	if root == null:
		root = Node3D.new()
		root.name = GRASS_COLLECTION
		scene.add_child(root)
		root.owner = scene
	var root_inv := _scene_transform(root, scene).affine_inverse() if root != scene else Transform3D.IDENTITY
	var script: Script = load(GRASS_SCRIPT) if ResourceLoader.exists(GRASS_SCRIPT) else null

	var instances := 0
	for key in groups:
		var g: Dictionary = groups[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = g.mesh
		mm.instance_count = g.xforms.size()
		for i in g.xforms.size():
			mm.set_instance_transform(i, root_inv * g.xforms[i])
		var mmi := MultiMeshInstance3D.new()
		var unique_name: String = g.name   # dois tipos de grama no mesmo pedaço: Grass_0_0, Grass_0_0_2...
		var k := 2
		while root.has_node(NodePath(unique_name)):
			unique_name = "%s_%d" % [g.name, k]
			k += 1
		mmi.name = unique_name
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = GRASS_VISIBILITY_RANGE
		if script != null:
			mmi.set_script(script)
		root.add_child(mmi)
		mmi.owner = scene
		instances += mm.instance_count

	for mi in found:
		mi.get_parent().remove_child(mi)
		mi.free()
	print("[PostImport] Grama: %d objeto(s) -> %d MultiMesh (%d tipo(s) de mesh)." % [instances, groups.size(), _grass_meshes.size()])


## Grama = MeshInstance3D com nome "Grass..." ou dentro da collection "Grass".
func _find_grass(node: Node, out: Array[MeshInstance3D], in_collection: bool) -> void:
	var inside := in_collection or _get_collection(node) == GRASS_COLLECTION \
			or (node.get_parent() != null and node.get_parent().get_parent() == null and String(node.name) == GRASS_COLLECTION)
	if node is MeshInstance3D and (inside or String(node.name).begins_with(GRASS_PREFIX)):
		out.append(node)
		return
	for c in node.get_children():
		_find_grass(c, out, inside)


## Cópia da mesh com o material de grama em cada superfície (uma por mesh original).
func _grass_mesh(mi: MeshInstance3D, shader: Shader) -> Mesh:
	var id := mi.mesh.get_instance_id()
	if _grass_meshes.has(id):
		return _grass_meshes[id]
	var mesh := mi.mesh.duplicate() as Mesh
	var aabb := mi.mesh.get_aabb()
	if aabb.position.y < -0.05 or aabb.position.y > aabb.end.y * 0.25:
		push_warning("[PostImport] %s: a origem não parece estar no pé da grama (Y de %.2f a %.2f). O vento/pisoteio usa Y = 0 como base." % [mi.name, aabb.position.y, aabb.end.y])
	var shader_path := shader.resource_path
	for s in mesh.get_surface_count():
		var src := mi.get_active_material(s)
		var mat: ShaderMaterial
		if _grass_base != null:
			# Cópia do Grass.tres: só a textura do Blender e a altura mudam.
			mat = _grass_base.duplicate() as ShaderMaterial
			_copy_grass_texture(src, mat, shader_path)
		else:
			mat = ShaderMaterial.new()
			mat.shader = shader
			_copy_material_params(src, mat, shader_path, mi.name)
			mat.set_shader_parameter("albedo_nearest", true)
			mat.set_shader_parameter("brush_texture", _get_brush_noise())
		mat.resource_name = "%s_Grass" % (src.resource_name if src else "Default")
		mat.set_shader_parameter("blade_height", maxf(aabb.end.y, 0.01))
		if mesh is ArrayMesh:
			(mesh as ArrayMesh).surface_set_material(s, mat)
	_grass_meshes[id] = mesh
	return mesh


## Copia só a textura do material do Blender para o material de grama.
func _copy_grass_texture(src: Material, mat: ShaderMaterial, shader_path: String) -> void:
	if not (src is BaseMaterial3D) or (src as BaseMaterial3D).albedo_texture == null:
		return
	var uniforms: Dictionary = _uniform_cache.get(shader_path, {})
	for uniform_name in SHADER_PARAM_MAP["albedo_texture"]:
		if uniforms.has(uniform_name):
			mat.set_shader_parameter(uniform_name, (src as BaseMaterial3D).albedo_texture)
			return


## "Grass_Yellow.001" / "Grass_Yellow_001" -> "Grass_Yellow".
func _grass_base_name(n: String) -> String:
	var re := RegEx.create_from_string("[-_. ]*\\d+$")
	return re.sub(n, "").strip_edges()


## Transformação do node em relação à raiz da cena (funciona fora da árvore, durante o import).
func _scene_transform(node: Node, scene: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != scene:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _set_owner_recursive(node: Node, owner_node: Node) -> void:
	node.owner = owner_node
	for c in node.get_children():
		_set_owner_recursive(c, owner_node)


# =====================================================================
# ZONA DE GATILHO (TR_)
# =====================================================================
func _build_trigger_zones(scene: Node) -> Array[Node3D]:
	var found: Array[MeshInstance3D] = []
	_find_trigger_zone_meshes(scene, found)
	var zones: Array[Node3D] = []
	for mesh_node in found:
		var zone := _replace_with_trigger_zone(scene, mesh_node)
		if zone:
			zones.append(zone)
	return zones


func _find_trigger_zone_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and String(node.name).begins_with(TRIGGER_ZONE_PREFIX):
		out.append(node)
		return
	for c in node.get_children():
		_find_trigger_zone_meshes(c, out)


## A mesh vira só a forma da zona (caixa do tamanho dela) e some.
func _replace_with_trigger_zone(scene: Node, mesh_node: MeshInstance3D) -> Area3D:
	var parent := mesh_node.get_parent()
	if parent == null or mesh_node.mesh == null:
		return null
	var xf := mesh_node.transform
	var obj_scale := xf.basis.get_scale().abs()
	var aabb := mesh_node.mesh.get_aabb()

	var index := mesh_node.get_index()
	var zone_name := _strip_static_suffix(String(mesh_node.name))
	parent.remove_child(mesh_node)   # antes de criar a zona, para ela herdar o nome

	var zone := Area3D.new()
	zone.set_script(load(TRIGGER_ZONE_SCRIPT))
	zone.name = zone_name
	zone.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	parent.add_child(zone)
	parent.move_child(zone, index)
	zone.owner = scene

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var box := BoxShape3D.new()
	box.size = (aabb.size * obj_scale).max(Vector3.ONE * 0.01)
	col.shape = box
	col.position = aabb.get_center() * obj_scale
	zone.add_child(col)
	col.owner = scene

	zone.set("one_shot", _to_bool(_get_prop(mesh_node, "one_shot", true)))
	zone.set("toggle", _to_bool(_get_prop(mesh_node, "toggle", false)))
	zone.set("toggle_on_exit", _to_bool(_get_prop(mesh_node, "toggle_on_exit", false)))
	zone.set("triggered_by_player", _to_bool(_get_prop(mesh_node, "triggered_by_player", true)))
	zone.set("triggered_by_npc", _to_bool(_get_prop(mesh_node, "triggered_by_npc", false)))
	var targets := str(_get_prop(mesh_node, "target", "")).strip_edges()
	if targets != "":
		zone.set_meta(&"_pi_targets", targets)
	else:
		push_warning("[PostImport] %s: zona sem a property 'target'." % zone.name)

	mesh_node.queue_free()
	return zone


# =====================================================================
# CUSTOM PROPERTIES DO BLENDER (extras do glTF)
# =====================================================================
## Lê uma Custom Property do objeto (nome sem diferenciar maiúsculas). Sem ela, devolve `default`.
func _get_prop(n: Node, key: String, default: Variant) -> Variant:
	var sources: Array = []
	if n.has_meta("extras") and n.get_meta("extras") is Dictionary:
		sources.append(n.get_meta("extras"))
	for ex: Dictionary in sources:
		for k in ex.keys():
			if str(k).to_lower() == key.to_lower():
				return ex[k]
	if n.has_meta(key):
		return n.get_meta(key)
	return default


## "RustyKey" acha RustyKey.tres ou ItemData_RustyKey.tres (subpastas incluídas, sem diferenciar maiúsculas).
func _find_item_path(item_name: String) -> String:
	var key := _item_base_name(item_name).to_lower().replace(" ", "")
	var index := _get_item_index()
	for k in [key, "itemdata_" + key, "itemdata" + key]:
		if index.has(k):
			return index[k]
	for k: String in index.keys():
		if k.trim_prefix("itemdata").trim_prefix("_").trim_prefix("-") == key:
			return index[k]
	return ""


func _to_bool(v: Variant) -> bool:
	if v is String:
		return v.strip_edges().to_lower() in ["1", "true", "sim", "yes", "on"]
	return bool(v)


## Alavanca/botão com a property "target": liga aos objetos com esses nomes.
func _link_prop_targets(scene: Node, body: Node) -> void:
	if not body.has_meta(&"_pi_targets"):
		return
	var names := str(body.get_meta(&"_pi_targets")).split(",", false)
	body.remove_meta(&"_pi_targets")
	var found: Array[Node] = []
	for raw in names:
		var target_name := raw.strip_edges()
		var target := scene.find_child(target_name, true, false)
		if target == null:
			# a porta/objeto pode ter perdido o sufixo (-col, -invis...) no nome
			target = scene.find_child(_strip_static_suffix(target_name), true, false)
		if target == null:
			push_warning("[PostImport] %s: target '%s' não encontrado na cena." % [body.name, target_name])
			continue
		var interactable := target.get_node_or_null("InteractableComponent")
		found.append(target if target.has_method(&"trigger") or interactable == null else interactable)
	body.set("targets", found)


# =====================================================================
# OBJETO ANIMADO (A_): o corpo segue a action do Blender quando acionado
# =====================================================================
func _replace_with_animated(scene: Node, mesh_node: Node3D, anim_player: AnimationPlayer) -> void:
	var raw_name := String(mesh_node.name)
	var parent := mesh_node.get_parent()
	if parent == null:
		return
	var index := mesh_node.get_index()
	var xf := mesh_node.transform
	var obj_scale := xf.basis.get_scale().abs()
	var anim_name := _strip_static_suffix(raw_name)

	parent.remove_child(mesh_node)
	var body := AnimatableBody3D.new()
	body.set_script(load(ANIMATED_SCRIPT))
	body.name = anim_name
	body.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	parent.add_child(body)
	parent.move_child(body, index)
	body.owner = scene

	_set_owner_recursive(mesh_node, null)
	body.add_child(mesh_node)
	mesh_node.name = "Mesh"
	mesh_node.transform = Transform3D(Basis.from_scale(obj_scale), Vector3.ZERO)
	_set_owner_recursive(mesh_node, scene)

	if _to_bool(_get_prop(mesh_node, "collision", true)):
		if mesh_node is MeshInstance3D and mesh_node.mesh != null:
			var col := CollisionShape3D.new()
			col.name = "CollisionShape3D"
			col.shape = _make_static_shape(mesh_node.mesh, obj_scale)
			body.add_child(col)
			col.owner = scene
		else:
			# Empty com peças dentro: uma colisão por mesh filha (que não virou corpo próprio)
			_add_child_mesh_collisions(scene, body, mesh_node)

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	body.add_child(player)
	player.owner = scene

	var wanted := str(_get_prop(mesh_node, "animation", "")).strip_edges()
	var src_key: StringName = &""
	if anim_player:
		if wanted != "":
			src_key = _find_animation_key(anim_player, wanted)
		else:
			for key in anim_player.get_animation_list():
				if _animation_targets(anim_player.get_animation(key), raw_name):
					src_key = key
					break
	if src_key == &"":
		push_warning("[PostImport] %s: nenhuma action %s mexe neste objeto (ela foi exportada?)." % [anim_name, ("'%s'" % wanted) if wanted != "" else ""])
	else:
		var src := anim_player.get_animation(src_key)
		var anim := _build_animated_animation(src, raw_name)
		var lib := AnimationLibrary.new()
		lib.add_animation(src_key, anim)
		player.add_animation_library(&"", lib)
		body.set("animation_player", player)
		body.set("animation_name", src_key)
		if anim.get_track_count() == src.get_track_count():
			_remove_animation(anim_player, src_key)

	body.set("one_shot", _to_bool(_get_prop(mesh_node, "one_shot", true)))
	body.set("toggle", _to_bool(_get_prop(mesh_node, "toggle", false)))

	if _to_bool(_get_prop(mesh_node, "interactable", false)):
		var interactable := Node.new()
		interactable.set_script(load(INTERACTABLE_SCRIPT))
		interactable.name = "InteractableComponent"
		body.add_child(interactable)
		interactable.owner = scene


func _add_child_mesh_collisions(scene: Node, body: Node3D, node: Node) -> void:
	for c in node.get_children():
		if c is CollisionObject3D:
			continue
		if c is MeshInstance3D and c.mesh != null and c.visible:
			var rel := _xf_relative(body, c)
			var col := CollisionShape3D.new()
			col.name = "Col_" + String(c.name)
			col.shape = _make_static_shape(c.mesh, rel.basis.get_scale().abs())
			col.transform = Transform3D(rel.basis.orthonormalized(), rel.origin)
			body.add_child(col)
			col.owner = scene
		_add_child_mesh_collisions(scene, body, c)


## Transform de `node` no espaço de `ancestor` (a cena do import ainda não está na árvore).
func _xf_relative(ancestor: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != ancestor:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## A animação MEXE neste objeto? O exportador do Blender grava cada action com tracks de todos os
## objetos animados da cena (os outros ficam parados), então track parado não conta.
func _animation_targets(anim: Animation, obj_name: String) -> bool:
	for i in anim.get_track_count():
		var names := String(anim.track_get_path(i).get_concatenated_names())
		if names.get_slice("/", names.count("/")) == obj_name and _track_changes(anim, i):
			return true
	return false


func _track_changes(anim: Animation, track: int) -> bool:
	var count := anim.track_get_key_count(track)
	if count < 2:
		return false
	var first = anim.track_get_key_value(track, 0)
	for k in range(1, count):
		var v = anim.track_get_key_value(track, k)
		if typeof(v) in [TYPE_VECTOR3, TYPE_QUATERNION, TYPE_FLOAT]:
			if not _approx(first, v):
				return true
		elif v != first:
			return true
	return false


func _approx(a: Variant, b: Variant) -> bool:
	match typeof(a):
		TYPE_VECTOR3:
			return (a as Vector3).is_equal_approx(b)
		TYPE_QUATERNION:
			return (a as Quaternion).is_equal_approx(b) or (a as Quaternion).is_equal_approx(-(b as Quaternion))
		TYPE_FLOAT:
			return is_equal_approx(a, b)
	return a == b


## Só os tracks do objeto. Posição/rotação vão para o corpo (a colisão acompanha); escala e o resto
## para a Mesh. As chaves já estão no espaço do pai, que é o mesmo do corpo.
func _build_animated_animation(src: Animation, obj_name: String) -> Animation:
	var anim := src.duplicate() as Animation
	for i in range(anim.get_track_count() - 1, -1, -1):
		var tp := anim.track_get_path(i)
		var names := String(tp.get_concatenated_names())
		if names.get_slice("/", names.count("/")) != obj_name:
			anim.remove_track(i)
			continue
		var sub := String(tp.get_concatenated_subnames())
		match anim.track_get_type(i):
			Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D:
				anim.track_set_path(i, NodePath("."))
			_:
				anim.track_set_path(i, NodePath("Mesh" if sub == "" else "Mesh:" + sub))
	anim.loop_mode = Animation.LOOP_NONE
	return anim


# =====================================================================
# REPLACERS (_Replace -> cena de REPLACERS_DIR)
# =====================================================================
func _replace_with_scenes(scene: Node) -> void:
	_replacer_index.clear()
	_index_replacers(REPLACERS_DIR)
	if _replace_regex == null:
		_replace_regex = RegEx.new()
		# base + "_Replace" + número opcional de duplicata do Blender (.001 vira _001 no Godot)
		_replace_regex.compile("(?i)^(.+?)" + REPLACE_SUFFIX + "(?:[._ ]?\\d+)?$")

	var targets: Array[Node3D] = []
	_collect_replace_targets(scene, scene, targets)
	var replaced := 0
	for node in targets:
		var m := _replace_regex.search(String(node.name))
		var base := m.get_string(1)
		var path: String = _replacer_index.get(_replacer_key(base), "")
		if path == "":
			push_warning("[PostImport] '%s': nenhuma cena '%s' em %s (ex.: %s.tscn). O objeto ficou como está." % [
					node.name, base, REPLACERS_DIR, base.to_snake_case().replace("-", "_")])
			continue
		var packed := load(path) as PackedScene
		var inst := packed.instantiate() as Node3D if packed != null else null
		if inst == null:
			push_warning("[PostImport] '%s': '%s' não é uma cena 3D." % [node.name, path])
			continue
		var parent := node.get_parent()
		var index := node.get_index()
		inst.transform = node.transform
		parent.remove_child(node)
		node.free()
		inst.name = base   # sem o "_Replace"; duplicatas ganham número sozinhas
		parent.add_child(inst, true)
		parent.move_child(inst, index)
		inst.owner = scene   # só a raiz: o resto continua sendo a cena instanciada (edite o .tscn)
		replaced += 1
	if replaced > 0 or not targets.is_empty():
		print("[PostImport] %d objeto(s) _Replace trocado(s) por cena de %s (de %d)." % [replaced, REPLACERS_DIR, targets.size()])


func _collect_replace_targets(node: Node, scene: Node, out: Array[Node3D]) -> void:
	for child in node.get_children():
		if child is Node3D and _replace_regex.search(String(child.name)) != null:
			out.append(child)   # não desce: os filhos somem junto
		else:
			_collect_replace_targets(child, scene, out)


func _index_replacers(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f in dir.get_files():
		var file := f.trim_suffix(".remap")
		if file.get_extension() == "tscn" or file.get_extension() == "scn":
			var key := _replacer_key(file.get_basename())
			if _replacer_index.has(key):
				push_warning("[PostImport] Replacers: '%s' e '%s' têm o mesmo nome; usando o primeiro." % [_replacer_index[key], dir_path.path_join(file)])
			else:
				_replacer_index[key] = dir_path.path_join(file)
	for d in dir.get_directories():
		_index_replacers(dir_path.path_join(d))


## "SM-GlowingMushroom" e "sm_glowing_mushroom" -> "smglowingmushroom".
func _replacer_key(n: String) -> String:
	var out := ""
	for c in n.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
	return out
