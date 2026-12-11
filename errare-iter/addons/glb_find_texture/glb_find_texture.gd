@tool
class_name GlbFindTexture
extends GLTFDocumentExtension
## Na importação de .glb/.gltf/.blend (no editor): cada material do arquivo é ligado a um material
## compartilhado com o MESMO NOME DO MATERIAL no Blender (sem o sufixo ".001"), na pasta de materiais
## (e subpastas), via "Use External" no .import. Outro .blend/.glb com um material de mesmo nome usa o
## mesmo .tres. Não existe: cria (a textura reaproveita um .png de mesmo nome que já exista em Assets).
## Nome padrão do Blender ("Material", "Material.002") usa o nome da textura no lugar.
## Quando todos os materiais já estão ligados, o Godot nem extrai a cópia da textura.
##
## Configuração (Project Settings > glb_find_texture): pasta dos materiais, das texturas e onde
## procurar .png já existentes.

const SETTING_MATERIALS := "glb_find_texture/materials_dir"
const SETTING_TEXTURES := "glb_find_texture/textures_dir"
const SETTING_SEARCH := "glb_find_texture/texture_search_dir"
const SETTING_CREATE := "glb_find_texture/create_missing"

## Trabalho para depois da importação (o plugin processa): [{glb, materials, new_textures, extracted}]
static var pending: Array = []

const _SLOTS := {   # campo do material glTF -> propriedade do StandardMaterial3D
	"baseColorTexture": "albedo_texture",
	"normalTexture": "normal_texture",
	"emissiveTexture": "emission_texture",
	"occlusionTexture": "ao_texture",
	"metallicRoughnessTexture": "metallic_texture",
}


static func ensure_settings() -> void:
	var defaults := {
		SETTING_MATERIALS: "res://Assets/Materials",
		SETTING_TEXTURES: "res://Assets/Textures",
		SETTING_SEARCH: "res://Assets",
		SETTING_CREATE: true,
	}
	for k in defaults:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, defaults[k])
		ProjectSettings.set_initial_value(k, defaults[k])


static func settings_materials_dir() -> String:
	return String(ProjectSettings.get_setting(SETTING_MATERIALS, "res://Assets/Materials"))


static func _setting(k: String, def: Variant) -> Variant:
	return ProjectSettings.get_setting(k, def)


# ---------------------------------------------------------------- etapas da importação

## Antes de ler as imagens: decide o material compartilhado de cada material do arquivo.
## Só descarta as texturas quando o .import já aponta todos para compartilhados (o Godot usa eles).
func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
	if not Engine.is_editor_hint():
		return OK
	var src := source_path(state)
	if src == "":
		return OK   # não sei qual arquivo do projeto é: não mexe em nada
	var info := _scan_json(state.json)
	var index := _material_index()
	var current := _external_map(src)
	var targets := {}     # índice -> caminho do .tres (existente ou a criar)
	var exists := {}      # índice -> true se o .tres já existe
	var covered := true
	var any := false
	for i in info.size():
		var e: Dictionary = info[i]
		var key := material_key(e.material, e.texture, src)
		var path := ""
		if key != "" and index.has(_norm(key)):
			path = index[_norm(key)]
			exists[i] = true
		elif key != "" and bool(_setting(SETTING_CREATE, true)):
			path = settings_materials_dir().path_join(key + ".tres")
		if path == "":
			if e.texture != "":
				covered = false
			continue
		targets[i] = path
		any = true
		if not exists.has(i) or e.material == "" or current.get(e.material, "") != path:
			covered = false
	state.set_additional_data(&"gft", {src = src, info = info, targets = targets, exists = exists})
	if any and covered:
		state.handle_binary_image = GLTFState.HANDLE_BINARY_DISCARD_TEXTURES
	return OK


## Depois de ler: NÃO mexe nos materiais da importação (o Godot usa o "Use External" do .import).
## Só agenda: criar os compartilhados que faltam, gravar o .import e reimportar uma vez.
func _import_post_parse(state: GLTFState) -> Error:
	if not Engine.is_editor_hint():
		return OK
	var d = state.get_additional_data(&"gft")
	if d == null:
		return OK
	var src: String = d.src
	var info: Array = d.info
	var current := _external_map(src)
	var job := {glb = src, materials = [], new_textures = PackedStringArray(),
			extracted = PackedStringArray(), map = {}}
	var mats := state.get_materials()
	for i: int in d.targets:
		var path: String = d.targets[i]
		var e: Dictionary = info[i]
		if not d.exists.has(i):
			var plan := _plan_shared(state, e, mats[i] if i < mats.size() else null, job, path)
			if not plan.is_empty():
				job.materials.append(plan)
		if e.material != "" and current.get(e.material, "") != path:
			job.map[e.material] = path
	if not job.map.is_empty():
		pending.append(job)
	return OK


## Nome do .tres compartilhado para um material: o nome do material no Blender, sem o sufixo ".001".
## Nome padrão do Blender ("Material", "Material.002"...) não serve: usa o nome da textura de cor.
## "" = não compartilhar (fica embutido).
static func material_key(material: String, texture: String, src := "") -> String:
	var name := material.strip_edges()
	var rx := RegEx.create_from_string("\\.\\d{3}$")
	name = rx.sub(name, "")
	var generic := name == "" or name.to_lower() == "material" or name.to_lower().begins_with("material.")
	if generic:
		if texture != "":
			push_warning("[GLB Find Texture] %s: material '%s' tem nome padrão; usando o nome da textura '%s'." % [src.get_file(), material, texture])
			return _safe(texture)
		push_warning("[GLB Find Texture] %s: material '%s' tem nome padrão e não tem textura; fica embutido. Renomeie no Blender para compartilhar." % [src.get_file(), material])
		return ""
	return _safe(name)


## Arquivo do projeto que está sendo importado (.glb/.gltf, ou o .blend por trás do .gltf temporário).
## "" = não identificado.
static func source_path(state: GLTFState) -> String:
	var base := state.base_path
	if base == "":
		return ""
	if not base.begins_with("res://"):
		base = ProjectSettings.localize_path(base)
	var fname := state.filename
	var p := base.path_join(fname)
	# .blend: o Godot exporta "<nome>-<md5 do caminho do .blend>.gltf" e importa esse arquivo.
	var stem := fname.get_basename() if fname.get_extension().to_lower() in ["gltf", "glb"] else fname
	if RegEx.create_from_string("-[0-9a-f]{32}$").search(stem) != null:
		var md5 := stem.right(32)
		var guess := base.path_join(stem.left(stem.length() - 33) + ".blend")
		if FileAccess.file_exists(guess) and guess.md5_text() == md5:
			return guess
		var found := _blend_for(stem)
		if found != "":
			return found
	if p.begins_with("res://.godot/"):
		return ""
	if FileAccess.file_exists(p):
		return p
	for ext in ["glb", "gltf"]:
		if FileAccess.file_exists(p + "." + ext):
			return p + "." + ext
	return ""


## O importador de .blend exporta "<nome>-<md5 do caminho>.gltf" em .godot/imported: acha o .blend.
static func _blend_for(stem: String) -> String:
	var dash := stem.rfind("-")
	if dash < 0:
		return ""
	var name := stem.substr(0, dash)
	var md5 := stem.substr(dash + 1)
	if md5.length() != 32:
		return ""
	var hit := [""]
	_walk_static("res://", func(f: String):
		if hit[0] == "" and f.get_extension().to_lower() == "blend" and f.get_file().get_basename() == name \
				and f.md5_text() == md5:
			hit[0] = f)
	return hit[0]


static func _walk_static(dir: String, f: Callable) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for file in d.get_files():
		if not file.ends_with(".import"):
			f.call(dir.path_join(file))
	for sub in d.get_directories():
		if not sub.begins_with(".") and sub != "addons":
			_walk_static(dir.path_join(sub), f)


# ---------------------------------------------------------------- criar compartilhado

## Prepara um material compartilhado novo a partir do embutido: texturas vão para a pasta comum
## (ou reaproveita um .png de mesmo nome já existente) e o material é salvo depois da importação.
func _plan_shared(state: GLTFState, e: Dictionary, mat: Material, job: Dictionary, save_path: String) -> Dictionary:
	var images := state.get_images()
	var gtex := state.get_textures()
	var already := FileAccess.file_exists(save_path)
	for m in pending:   # outro arquivo do mesmo lote já vai criar este material
		for p in m.materials:
			if p.path == save_path:
				already = true
	var textures := {}   # propriedade -> caminho do .png compartilhado
	var src_dir := String(job.glb).get_base_dir()
	var src_stem := String(job.glb).get_file().get_basename()
	for slot in e.slots:
		var tex_idx: int = e.slots[slot]
		if tex_idx < 0 or tex_idx >= gtex.size():
			continue
		var img_idx := gtex[tex_idx].src_image
		var src: Texture2D = images[img_idx] if img_idx >= 0 and img_idx < images.size() else null
		# Cópia que o Godot extraiu ao lado do .glb ("<glb>_<imagem>.png"): apagada depois.
		if src and src.resource_path.get_base_dir() == src_dir \
				and src.resource_path.get_file().begins_with(src_stem + "_") and not job.extracted.has(src.resource_path):
			job.extracted.append(src.resource_path)
		if already:
			continue
		var img_name := _safe(String(e.image_names.get(img_idx, "")))
		if img_name == "":
			continue
		var shared := _find_png(img_name)
		if shared == "" and src and src.resource_path != "" and not job.extracted.has(src.resource_path) \
				and not src.resource_path.begins_with("res://.godot/"):
			shared = src.resource_path   # .blend com imagem que já é um arquivo do projeto: usa ele mesmo
		if shared == "":
			if src == null or src.resource_path == "" or not FileAccess.file_exists(src.resource_path):
				continue
			shared = String(_setting(SETTING_TEXTURES, "res://Assets/Textures")).path_join(img_name + "." + src.resource_path.get_extension())
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shared.get_base_dir()))
			DirAccess.copy_absolute(ProjectSettings.globalize_path(src.resource_path), ProjectSettings.globalize_path(shared))
			job.new_textures.append(shared)
			print("[GLB Find Texture] Textura compartilhada criada: ", shared)
		textures[_SLOTS[slot]] = shared
	if already:
		return {}
	var copy: Material = mat.duplicate() if mat else StandardMaterial3D.new()
	copy.resource_name = save_path.get_file().get_basename()
	return {path = save_path, material = copy, textures = textures}


## Chamado pelo plugin depois da importação (texturas já importadas). false = falhou (nada salvo).
static func save_shared_material(plan: Dictionary) -> bool:
	if FileAccess.file_exists(plan.path):
		return true
	var m: Material = plan.material
	for prop in plan.textures:
		var t := load(plan.textures[prop]) as Texture2D
		if t == null:
			push_warning("[GLB Find Texture] Não consegui carregar %s; material %s não foi criado." % [plan.textures[prop], plan.path])
			return false
		if prop in m:
			m.set(prop, t)
			if prop == "normal_texture":
				m.set("normal_enabled", true)
			elif prop == "emission_texture":
				m.set("emission_enabled", true)
			elif prop == "ao_texture":
				m.set("ao_enabled", true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(plan.path.get_base_dir()))
	m.resource_path = ""
	if ResourceSaver.save(m, plan.path) == OK:
		print("[GLB Find Texture] Material compartilhado criado: ", plan.path)
		return true
	return false


# ---------------------------------------------------------------- utilidades

## [{material, texture, slots: {campo: índice de textura}, image_names: {índice: nome}}] por material.
func _scan_json(json: Dictionary) -> Array:
	var out := []
	var images: Array = json.get("images", [])
	var textures: Array = json.get("textures", [])
	var image_names := {}
	for i in images.size():
		var n := String(images[i].get("name", ""))
		if n == "":
			n = String(images[i].get("uri", "")).get_file().get_basename()
		image_names[i] = n
	for m in json.get("materials", []):
		var slots := {}
		var pbr: Dictionary = m.get("pbrMetallicRoughness", {})
		for key in ["baseColorTexture", "metallicRoughnessTexture"]:
			if pbr.has(key):
				slots[key] = int(pbr[key].get("index", -1))
		for key in ["normalTexture", "emissiveTexture", "occlusionTexture"]:
			if m.has(key):
				slots[key] = int(m[key].get("index", -1))
		var tex_name := ""
		if slots.has("baseColorTexture"):
			var ti: int = slots.baseColorTexture
			if ti >= 0 and ti < textures.size() and textures[ti].has("source"):
				tex_name = String(image_names.get(int(textures[ti].source), ""))
		out.append({material = String(m.get("name", "")), texture = tex_name, slots = slots, image_names = image_names})
	return out


## nome normalizado -> caminho, de todos os materiais da pasta (e subpastas).
func _material_index() -> Dictionary:
	var idx := {}
	_walk(settings_materials_dir(), func(p: String):
		if p.get_extension() in ["tres", "res", "material"]:
			idx[_norm(p.get_file().get_basename())] = p)
	return idx


## .png de mesmo nome já existente (ex.: Assets/Blends/textures/T_RustMetal_01-Dithered.png).
func _find_png(img_name: String) -> String:
	var want := _norm(img_name)
	var hit := [""]   # array: o lambda captura variáveis simples por valor
	_walk(String(_setting(SETTING_SEARCH, "res://Assets")), func(p: String):
		if hit[0] == "" and p.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "tga"] \
				and _norm(p.get_file().get_basename()) == want:
			hit[0] = p)
	return hit[0]


func _walk(dir: String, f: Callable) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.include_hidden = false
	for file in d.get_files():
		if not file.ends_with(".import"):
			f.call(dir.path_join(file))
	for sub in d.get_directories():
		if not sub.begins_with(".") and sub != "addons":
			_walk(dir.path_join(sub), f)


static func _norm(s: String) -> String:
	return s.strip_edges().to_lower()


static func _safe(s: String) -> String:
	for ch in [":", "*", "?", "\"", "<", ">", "|", "/", "\\"]:
		s = s.replace(ch, "_")
	return s.strip_edges()


## Materiais do GLB já marcados como "Use External" no .import: {nome: caminho}.
static func _external_map(glb: String) -> Dictionary:
	var out := {}
	var cf := ConfigFile.new()
	if glb == "" or cf.load(glb + ".import") != OK:
		return out
	var sub: Dictionary = cf.get_value("params", "_subresources", {})
	var mats: Dictionary = sub.get("materials", {})
	for k in mats:
		var e: Dictionary = mats[k]
		if e.get("use_external/enabled", false):
			out[String(k)] = _resolve(String(e.get("use_external/path", "")))
	return out


## "uid://..." -> "res://..." (o .import guarda o uid).
static func _resolve(p: String) -> String:
	if p.begins_with("uid://"):
		var id := ResourceUID.text_to_id(p)
		if ResourceUID.has_id(id):
			return ResourceUID.get_id_path(id)
	return p


## Marca cada material como "Use External" (Advanced Import Settings) apontando para o compartilhado.
## Retorna true se o .import mudou.
static func write_external(glb: String, map: Dictionary) -> bool:
	var cf := ConfigFile.new()
	if map.is_empty() or cf.load(glb + ".import") != OK:
		return false
	var sub: Dictionary = cf.get_value("params", "_subresources", {})
	var mats: Dictionary = sub.get("materials", {})
	var changed := false
	for name in map:
		var path: String = map[name]
		if not FileAccess.file_exists(path):
			continue
		var e: Dictionary = mats.get(name, {})
		if e.get("use_external/enabled", false) and _resolve(String(e.get("use_external/path", ""))) == path:
			continue
		e["use_external/enabled"] = true
		e["use_external/path"] = path
		var uid := ResourceLoader.get_resource_uid(path)
		if uid != ResourceUID.INVALID_ID:
			e["use_external/fallback_path"] = path
			e["use_external/path"] = ResourceUID.id_to_text(uid)
		mats[name] = e
		changed = true
	if changed:
		sub["materials"] = mats
		cf.set_value("params", "_subresources", sub)
		cf.save(glb + ".import")
	return changed
