@tool
extends EditorPlugin
## Registra a extensão de importação GLTF e processa o que ficou pendente depois de cada importação:
## espera as texturas copiadas serem importadas, cria os materiais compartilhados, reimporta os GLBs
## (agora sem extrair textura) e apaga as cópias que o Godot tinha extraído.

var _ext: GlbFindTexture
var _jobs: Array = []
var _busy := false
var _tries := 0


func _enter_tree() -> void:
	GlbFindTexture.ensure_settings()
	_ext = GlbFindTexture.new()
	GLTFDocument.register_gltf_document_extension(_ext, true)   # antes das outras extensões
	var fs := EditorInterface.get_resource_filesystem()
	fs.resources_reimported.connect(_on_reimported)
	fs.filesystem_changed.connect(_on_changed)


func _exit_tree() -> void:
	if _ext:
		GLTFDocument.unregister_gltf_document_extension(_ext)
	var fs := EditorInterface.get_resource_filesystem()
	if fs.resources_reimported.is_connected(_on_reimported):
		fs.resources_reimported.disconnect(_on_reimported)
	if fs.filesystem_changed.is_connected(_on_changed):
		fs.filesystem_changed.disconnect(_on_changed)


func _on_reimported(_paths: PackedStringArray) -> void:
	_on_changed()


func _on_changed() -> void:
	if not GlbFindTexture.pending.is_empty():
		_jobs.append_array(GlbFindTexture.pending)
		GlbFindTexture.pending.clear()
		_tries = 0
	if not _jobs.is_empty() and not _busy:
		_busy = true
		_step.call_deferred()


func _retry() -> void:
	_tries += 1
	if _tries > 60:
		push_warning("[GLB Find Texture] Texturas novas não foram importadas a tempo; reimporte o GLB manualmente.")
		_jobs.clear()
		_busy = false
		return
	get_tree().create_timer(0.5).timeout.connect(_step)


func _step() -> void:
	var fs := EditorInterface.get_resource_filesystem()
	if fs.is_scanning() or fs.is_importing():
		_retry()
		return
	# 1) Texturas copiadas precisam estar importadas antes de criar o material.
	var waiting := false
	for job in _jobs:
		for p in job.new_textures:
			if not ResourceLoader.exists(p):
				waiting = true
	if waiting:
		if _tries == 0:
			fs.scan()
		_retry()
		return

	# 2) Materiais compartilhados.
	var glbs := PackedStringArray()
	var leftovers := PackedStringArray()
	for job in _jobs:
		var ok := true
		for m in job.materials:
			ok = GlbFindTexture.save_shared_material(m) and ok
		GlbFindTexture.write_external(job.glb, job.map)
		if not glbs.has(job.glb):
			glbs.append(job.glb)
		if ok:
			leftovers.append_array(job.extracted)
	_jobs.clear()

	# 3) Reimporta os GLBs (usando os compartilhados) e só então apaga as cópias extraídas.
	fs.update_file(GlbFindTexture.settings_materials_dir())
	fs.reimport_files(glbs)
	for p in leftovers:
		if p.begins_with(GlbFindTexture.settings_materials_dir()) or not FileAccess.file_exists(p):
			continue
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		if FileAccess.file_exists(p + ".import"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p + ".import"))
		print("[GLB Find Texture] Cópia removida: ", p)
	fs.scan()
	_busy = false
