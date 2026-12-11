@tool
class_name GlbFindTexture
extends GLTFDocumentExtension
## Na importação de .glb (no editor): para cada material do GLB procura um material compartilhado com
## o MESMO NOME da textura (cor base) e, se não achar, com o mesmo nome do material, na pasta de
## materiais (e subpastas). Achou: o GLB usa ele. Não achou: cria o compartilhado (reaproveitando um
## .png de mesmo nome que já exista em Assets) e reimporta o GLB.
## Quando todos os materiais do GLB têm compartilhado, o Godot nem extrai a cópia da textura.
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

## Antes de ler as imagens: decide quais materiais têm compartilhado. Se todos têm, não extrai texturas.
func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
	if not Engine.is_editor_hint():
		return OK
	var info := _scan_json(state.json)
	var found := {}       # índice do material -> caminho do .tres
	var missing := []     # índices sem compartilhado (com textura)
	var index := _material_index()
	for i in info.size():
		var e: Dictionary = info[i]
		var path := ""
		for key in [e.texture, e.material]:
			if key != "" and index.has(_norm(key)):
				path = index[_norm(key)]
				break
		if path != "":
			found[i] = path
		elif e.texture != "":
			missing.append(i)
	state.set_additional_data(&"gft_found", found)
	state.set_additional_data(&"gft_info", info)
	if missing.is_empty() and not found.is_empty():
		state.handle_binary_image = GLTFState.HANDLE_BINARY_DISCARD_TEXTURES
	return OK


## Depois de ler: troca os materiais encontrados; prepara a criação dos que faltam.
func _import_post_parse(state: GLTFState) -> Error:
	if not Engine.is_editor_hint():
		return OK
	var found: Dictionary = state.get_additional_data(&"gft_found") if state.get_additional_data(&"gft_found") != null else {}
	var info: Array = state.get_additional_data(&"gft_info") if state.get_additional_data(&"gft_info") != null else []
	var mats := state.get_materials()
	var job := {glb = _glb_path(state), materials = [], new_textures = PackedStringArray(),
			extracted = PackedStringArray(), missing = false, map = {}}
	var current := _external_map(job.glb)
	for i in mats.size():
		if found.has(i):
			var shared := load(found[i]) as Material
			if shared:
				mats[i] = shared
				var mname: String = info[i].material
				if mname != "" and current.get(mname, "") != found[i]:
					job.map[mname] = found[i]   # grava "Use External" no .import do GLB
					print("[GLB Find Texture] %s: material '%s' -> %s" % [job.glb.get_file(), mname, found[i]])
			continue
		if i >= info.size() or info[i].texture == "" or not bool(_setting(SETTING_CREATE, true)):
			continue
		job.missing = true
		var plan := _plan_shared(state, i, info[i], mats[i], job)
		if not plan.is_empty():
			job.materials.append(plan)
		if info[i].material != "":
			job.map[info[i].material] = settings_materials_dir().path_join(_safe(info[i].texture) + ".tres")
	state.set_materials(mats)
	if (job.missing or not job.map.is_empty()) and job.glb != "":
		pending.append(job)   # grava o .import e reimporta depois que o compartilhado existir
	return OK


# ---------------------------------------------------------------- criar compartilhado

## Prepara um material compartilhado novo a partir do embutido: texturas vão para a pasta comum
## (ou reaproveita um .png de mesmo nome já existente) e o material é salvo depois da importação.
func _plan_shared(state: GLTFState, i: int, e: Dictionary, mat: Material, job: Dictionary) -> Dictionary:
	var name := _safe(e.texture)
	var save_path := settings_materials_dir().path_join(name + ".tres")
	var images := state.get_images()
	var gtex := state.get_textures()
	var already := false   # outro GLB do mesmo lote já vai criar este material
	for m in pending:
		for p in m.materials:
			if p.path == save_path:
				already = true
	if already:
		for slot in e.slots:
			var ti: int = e.slots[slot]
			if ti >= 0 and ti < gtex.size() and gtex[ti].src_image < images.size():
				var t: Texture2D = images[gtex[ti].src_image]
				if t and t.resource_path != "" and not job.extracted.has(t.resource_path):
					job.extracted.append(t.resource_path)
		return {}
	var textures := {}   # propriedade -> caminho do .png compartilhado
	for slot in e.slots:
		var tex_idx: int = e.slots[slot]
		if tex_idx < 0 or tex_idx >= gtex.size():
			continue
		var img_idx := gtex[tex_idx].src_image
		var img_name := _safe(String(e.image_names.get(img_idx, "")))
		if img_name == "":
			continue
		var existing := _find_png(img_name)
		if existing == "":
			var src: Texture2D = images[img_idx] if img_idx < images.size() else null
			if src == null or src.resource_path == "":
				continue
			existing = String(_setting(SETTING_TEXTURES, "res://Assets/Textures")).path_join(img_name + ".png")
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(existing.get_base_dir()))
			DirAccess.copy_absolute(ProjectSettings.globalize_path(src.resource_path), ProjectSettings.globalize_path(existing))
			job.new_textures.append(existing)
			print("[GLB Find Texture] Textura compartilhada criada: ", existing)
		textures[_SLOTS[slot]] = existing
		var src2: Texture2D = images[img_idx] if img_idx < images.size() else null
		if src2 and src2.resource_path != "" and src2.resource_path != existing and not job.extracted.has(src2.resource_path):
			job.extracted.append(src2.resource_path)   # cópia que o Godot extraiu deste GLB
	var copy := mat.duplicate() if mat else StandardMaterial3D.new()
	copy.resource_name = name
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
		if not sub.begins_with("."):
			_walk(dir.path_join(sub), f)


func _glb_path(state: GLTFState) -> String:
	var base := state.base_path
	var fname := state.filename
	if base == "" or fname == "":
		return ""
	var p := base.path_join(fname)
	if not p.get_extension().to_lower() in ["glb", "gltf"]:
		for ext in ["glb", "gltf"]:
			if FileAccess.file_exists(p + "." + ext):
				return p + "." + ext
	return p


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
