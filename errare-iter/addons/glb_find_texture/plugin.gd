@tool
extends EditorPlugin
## Registra a extensão de importação GLTF (vale para .glb, .gltf e .blend) e, depois que a importação
## termina, processa o que ficou pendente: espera texturas copiadas serem importadas, cria os materiais
## compartilhados, grava "Use External" no .import e reimporta o arquivo UMA vez.
## Proteções: só reimporta arquivos de origem do projeto (nunca .godot/), nunca durante outra
## importação, e no máximo 1 vez por arquivo a cada 30 s (evita laço de reimportação).

const REIMPORT_COOLDOWN_MS := 30000

var _ext: GlbFindTexture
var _jobs: Array = []
var _busy := false
var _tries := 0
var _last_reimport := {}   # caminho -> Time.get_ticks_msec()


func _enter_tree() -> void:
	GlbFindTexture.ensure_settings()
	_ext = GlbFindTexture.new()
	GLTFDocument.register_gltf_document_extension(_ext)
	var fs := EditorInterface.get_resource_filesystem()
	fs.resources_reimported.connect(_on_reimported)
	fs.filesystem_changed.connect(_on_changed)


func _exit_tree() -> void:
	if _ext:
		GLTFDocument.unregister_gltf_document_extension(_ext)
		_ext = null
	var fs := EditorInterface.get_resource_filesystem()
	if fs.resources_reimported.is_connected(_on_reimported):
		fs.resources_reimported.disconnect(_on_reimported)
	if fs.filesystem_changed.is_connected(_on_changed):
		fs.filesystem_changed.disconnect(_on_changed)
	GlbFindTexture.pending.clear()


func _on_reimported(_paths: PackedStringArray) -> void:
	_on_changed()


func _on_changed() -> void:
	if not GlbFindTexture.pending.is_empty():
		_jobs.append_array(GlbFindTexture.pending)
		GlbFindTexture.pending.clear()
		_tries = 0
	if not _jobs.is_empty() and not _busy:
		_busy = true
		_later(0.3)


func _later(sec: float) -> void:
	get_tree().create_timer(sec).timeout.connect(_step, CONNECT_ONE_SHOT)


func _step() -> void:
	var fs := EditorInterface.get_resource_filesystem()
	if fs.is_scanning() or fs.is_importing():
		_retry()
		return
	# 1) Texturas copiadas precisam estar importadas antes de criar o material.
	for job in _jobs:
		for p in job.new_textures:
			if not ResourceLoader.exists(p):
				if _tries == 0:
					fs.scan()
				_retry()
				return

	# 2) Materiais compartilhados e "Use External" no .import.
	var to_reimport := PackedStringArray()
	var leftovers := PackedStringArray()
	var now := Time.get_ticks_msec()
	for job in _jobs:
		var src: String = job.glb
		if src == "" or src.begins_with("res://.godot/") or not FileAccess.file_exists(src):
			continue
		var ok := true
		for m in job.materials:
			ok = GlbFindTexture.save_shared_material(m) and ok
		if not ok:
			continue
		var changed := GlbFindTexture.write_external(src, job.map)
		if changed and not to_reimport.has(src) and now - int(_last_reimport.get(src, -REIMPORT_COOLDOWN_MS)) >= REIMPORT_COOLDOWN_MS:
			to_reimport.append(src)
			_last_reimport[src] = now
			leftovers.append_array(job.extracted)
	_jobs.clear()

	# 3) Reimporta (agora usando os compartilhados) e só então apaga as cópias extraídas.
	if not to_reimport.is_empty():
		fs.update_file(GlbFindTexture.settings_materials_dir())
		fs.reimport_files(to_reimport)
	for p in leftovers:
		if p.begins_with("res://.godot/") or not FileAccess.file_exists(p):
			continue
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		if FileAccess.file_exists(p + ".import"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p + ".import"))
		print("[GLB Find Texture] Cópia removida: ", p)
	if not leftovers.is_empty():
		fs.scan()
	_busy = false
	if not GlbFindTexture.pending.is_empty():
		_on_changed()


func _retry() -> void:
	_tries += 1
	if _tries > 60:
		push_warning("[GLB Find Texture] Importação não terminou a tempo; reimporte o arquivo manualmente.")
		_jobs.clear()
		_busy = false
		return
	_later(0.5)
