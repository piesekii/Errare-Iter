class_name GameDialogueBalloon
extends CanvasLayer
## Caixa de diálogo do jogo (Dialogue Manager): nome, texto digitando, respostas e retrato 3D.
## Aparência: edite a cena Assets/Dialogue/dialogue_balloon.tscn (molduras, fontes, posições).
##
## Avançar: clique, `next_actions` (Espaço/Enter/E). Durante a digitação o mesmo input pula o texto.
## Tags de fala: [#anim=Nome] toca a animação no retrato e no objeto do mundo.

## Ações que avançam a fala (e pulam a digitação).
@export var next_actions: Array[StringName] = [&"ui_accept", &"interact"]
## Bloqueia os outros inputs do jogo (ataque, inventário...) enquanto a caixa está aberta.
@export var will_block_other_input: bool = true
## Tags que tocam animação (no retrato e no mundo).
@export var anim_tag: String = "anim"

@onready var balloon: Control = %Balloon
@onready var name_panel: Control = %NamePanel   # placa do nome (some quando a fala não tem nome)
@onready var character_label: Label = %CharacterLabel
@onready var dialogue_label: DialogueLabel = %DialogueLabel
@onready var responses_menu: DialogueResponsesMenu = %ResponsesMenu
@onready var progress: Control = %Progress
@onready var portrait: DialoguePortrait = %Portrait
@onready var voice_player: AudioStreamPlayer = %VoicePlayer

var component: DialogueComponent
var resource: DialogueResource
var game_states: Array = []
var is_waiting_for_input: bool = false

var dialogue_line: DialogueLine:
	set(value):
		dialogue_line = value
		if value != null:
			_apply_line()
		else:
			GlobalDialogue.end()   # acabou o texto


func _ready() -> void:
	balloon.hide()
	responses_menu.response_selected.connect(_on_response_selected)
	if responses_menu.next_action.is_empty() and not next_actions.is_empty():
		responses_menu.next_action = next_actions[0]
	dialogue_label.spoke.connect(_on_spoke)
	balloon.gui_input.connect(_on_balloon_gui_input)


## Chamado pelo GlobalDialogue.
func start_conversation(p_component: DialogueComponent, cue: String, extra_game_states: Array) -> void:
	component = p_component
	resource = component.dialogue
	game_states = [self] + extra_game_states
	portrait.show_for(component)
	dialogue_line = await resource.get_next_dialogue_line(cue, game_states)


func _process(_delta: float) -> void:
	if dialogue_line != null:
		progress.visible = is_waiting_for_input and dialogue_line.responses.is_empty()


func _unhandled_input(event: InputEvent) -> void:
	if not balloon.visible:
		return
	if _is_next(event):
		get_viewport().set_input_as_handled()
		_advance()
	elif will_block_other_input:
		get_viewport().set_input_as_handled()


## Toca a animação no retrato e no objeto do mundo.
func play_animation(anim_name: String) -> void:
	portrait.play(anim_name)
	GlobalDialogue.play_world_animation(anim_name)


func _apply_line() -> void:
	is_waiting_for_input = false
	var speaker := dialogue_line.character if not dialogue_line.character.is_empty() \
			else (component.get_speaker_name() if component != null else "")
	character_label.text = tr(speaker, "dialogue")
	name_panel.visible = not speaker.is_empty()
	character_label.visible = name_panel.visible

	if dialogue_line.has_tag(anim_tag):
		play_animation(dialogue_line.get_tag_value(anim_tag))

	responses_menu.hide()
	responses_menu.responses = dialogue_line.responses
	balloon.show()
	balloon.focus_mode = Control.FOCUS_ALL
	balloon.grab_focus()

	dialogue_label.dialogue_line = dialogue_line
	if not dialogue_line.text.is_empty():
		dialogue_label.type_out()
		await dialogue_label.finished_typing

	if dialogue_line.responses.size() > 0:
		balloon.focus_mode = Control.FOCUS_NONE
		responses_menu.show()
		responses_menu.focus_first_item()
	elif dialogue_line.time != "":
		var time: float = dialogue_line.text.length() * 0.02 if dialogue_line.time == "auto" else dialogue_line.time.to_float()
		await get_tree().create_timer(time).timeout
		_next(dialogue_line.next_id)
	else:
		is_waiting_for_input = true


## Clique/tecla: pula a digitação ou vai para a próxima fala.
func _advance() -> void:
	if dialogue_line == null:
		return
	if dialogue_label.is_typing:
		dialogue_label.skip_typing()
	elif is_waiting_for_input and dialogue_line.responses.is_empty():
		_next(dialogue_line.next_id)


func _next(next_id: String) -> void:
	is_waiting_for_input = false
	dialogue_line = await resource.get_next_dialogue_line(next_id, game_states)


func _is_next(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	for a in next_actions:
		if InputMap.has_action(a) and event.is_action_pressed(a):
			return true
	return false


func _on_balloon_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		_advance()


func _on_response_selected(response: DialogueResponse) -> void:
	_next(response.next_id)


## Blip de voz enquanto digita.
func _on_spoke(letter: String, letter_index: int, _speed: float) -> void:
	if component == null or component.voice_sounds.is_empty():
		return
	if letter.strip_edges().is_empty() or letter in ".,!?;:-'\"()":
		return
	if letter_index % component.voice_every_letters != 0:
		return
	voice_player.stream = component.voice_sounds.pick_random()
	voice_player.volume_db = component.voice_volume_db
	voice_player.pitch_scale = maxf(component.voice_pitch + randf_range(-1.0, 1.0) * component.voice_pitch_variation, 0.05)
	voice_player.play()
