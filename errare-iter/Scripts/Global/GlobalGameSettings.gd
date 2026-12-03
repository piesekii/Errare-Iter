extends Node
## Guarda, aplica e salva as opções do jogo.
## Registrar como Autoload com o nome "GameSettings".
##
## Quem precisa de uma opção (ex.: o Player) lê a variável direto e escuta o
## sinal `changed` para reagir quando o jogador mexer no menu.

signal changed

const SAVE_PATH := "user://settings.cfg"

## Valores padrão. As chaves são os nomes das variáveis logo abaixo.
const DEFAULTS := {
	"mouse_sensitivity": 0.003,
	"fov": 75.0,
	"master_volume": 1.0,
	"fullscreen": false,
	"vsync": true,
}

## Ações que o jogador pode remapear (nome no InputMap -> texto no menu).
## Ações que não existirem no seu InputMap são ignoradas.
const REBINDABLE_ACTIONS := {
	"move_forward": "Andar para frente",
	"move_back": "Andar para trás",
	"move_left": "Andar para esquerda",
	"move_right": "Andar para direita",
	"jump": "Pular",
	"sprint": "Correr",
	"crouch": "Agachar",
	"interact": "Interagir",
	"attack": "Atacar",
	"drop_item": "Soltar item",
	"throw_item": "Arremessar item",
	"open_inventory": "Abrir inventário",
	"weapon_next": "Próxima arma",
	"weapon_previous": "Arma anterior",
	"hide_weapon": "Guardar arma",
}

var mouse_sensitivity: float = DEFAULTS["mouse_sensitivity"]
var fov: float = DEFAULTS["fov"]
var master_volume: float = DEFAULTS["master_volume"]  # 0.0 a 1.0
var fullscreen: bool = DEFAULTS["fullscreen"]
var vsync: bool = DEFAULTS["vsync"]

# Teclas originais de cada ação, para o botão "Restaurar padrão".
var _default_events := {}


func _ready() -> void:
	# Guarda as teclas definidas no Project Settings ANTES de carregar o arquivo salvo.
	for action in REBINDABLE_ACTIONS:
		if InputMap.has_action(action):
			_default_events[action] = InputMap.action_get_events(action)
	load_settings()
	apply_all()


func _notification(what: int) -> void:
	# Garante que as opções são salvas se o jogador fechar a janela com o menu aberto.
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_settings()


# --------------------------------------------------------- VALORES

## Muda uma opção pelo nome da variável (ex.: set_value("fov", 90.0)).
func set_value(key: String, value: Variant) -> void:
	set(key, value)
	_apply(key)
	changed.emit()


func apply_all() -> void:
	for key in DEFAULTS:
		_apply(key)
	changed.emit()


## Aplica só as opções que dependem de algo global (áudio, janela).
## FOV e sensibilidade são aplicados pelo Player, que escuta `changed`.
func _apply(key: String) -> void:
	match key:
		"master_volume":
			# Bus 0 = Master. Volume 0 vira mute (linear_to_db(0) seria -infinito).
			AudioServer.set_bus_mute(0, master_volume <= 0.001)
			AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.001)))
		"fullscreen":
			DisplayServer.window_set_mode(
				DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
			)
		"vsync":
			DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
			)


func reset_to_defaults() -> void:
	for key in DEFAULTS:
		set(key, DEFAULTS[key])
	for action in _default_events:
		InputMap.action_erase_events(action)
		for e in _default_events[action]:
			InputMap.action_add_event(action, e)
	apply_all()
	save_settings()


# ---------------------------------------------------------- TECLAS

## Texto da tecla atual da ação (ex.: "W", "Space", "Mouse Left").
func get_action_text(action: String) -> String:
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return "—"
	return events[0].as_text().replace(" (Physical)", "")


## Troca a tecla de uma ação. Se outra ação já usava essa tecla, as duas trocam
## de tecla (assim nenhuma fica sem nada).
func rebind(action: String, event: InputEvent) -> void:
	var old_events := InputMap.action_get_events(action)
	for other in REBINDABLE_ACTIONS:
		if other != action and InputMap.has_action(other) and InputMap.action_has_event(other, event):
			InputMap.action_erase_events(other)
			for e in old_events:
				InputMap.action_add_event(other, e)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, event)


# ----------------------------------------------------- SALVAR / CARREGAR

func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in DEFAULTS:
		cfg.set_value("settings", key, get(key))

	for action in REBINDABLE_ACTIONS:
		if not InputMap.has_action(action):
			continue
		var events := InputMap.action_get_events(action)
		if events.is_empty():
			continue
		var data := _event_to_data(events[0])
		if not data.is_empty():
			cfg.set_value("controls", action, data)

	cfg.save(SAVE_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return  # primeira execução: fica tudo no padrão

	for key in DEFAULTS:
		set(key, cfg.get_value("settings", key, DEFAULTS[key]))

	if cfg.has_section("controls"):
		for action in cfg.get_section_keys("controls"):
			if not InputMap.has_action(action):
				continue
			var event: InputEvent = _data_to_event(cfg.get_value("controls", action))
			if event:
				InputMap.action_erase_events(action)
				InputMap.action_add_event(action, event)


# O ConfigFile não guarda InputEvent direto, então convertemos para um
# Dictionary simples (tipo + código) e de volta.
func _event_to_data(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		return {"type": "key", "code": code}
	if event is InputEventMouseButton:
		return {"type": "mouse", "button": event.button_index}
	return {}


func _data_to_event(data: Variant) -> InputEvent:
	if not data is Dictionary:
		return null
	match data.get("type", ""):
		"key":
			var key_event := InputEventKey.new()
			key_event.physical_keycode = int(data["code"]) as Key
			return key_event
		"mouse":
			var mouse_event := InputEventMouseButton.new()
			mouse_event.button_index = int(data["button"]) as MouseButton
			return mouse_event
	return null
