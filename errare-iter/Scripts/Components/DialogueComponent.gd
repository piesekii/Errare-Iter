class_name DialogueComponent
extends Node
## Deixa um objeto "conversável" (NPC, corpo, estátua, livro...). Usa o Dialogue Manager.
##
## COMO USAR
##   1. Coloque este node como filho do objeto, ao lado do InteractableComponent (o objeto precisa
##      de colisão para a mira achar). A ligação com o "interagir" é automática.
##   2. Em `dialogue`, escolha o arquivo .dialogue; `start_title` é o "~ titulo" onde começa.
##   3. Opcional: retrato 3D (`portrait_scene`), foco da câmera, animações e voz (grupos abaixo).
##
## No arquivo .dialogue dá para usar (veja GlobalDialogue):
##   [#anim=Nome]               toca a animação no retrato e no objeto do mundo quando a fala aparece
##   do give_item("Shuriken")   if has_item("Torch")   do take_item("RustyKey")
##   do set_flag("x")   if flag("x")   if times_talked() > 1

## Arquivo .dialogue desta conversa.
@export var dialogue: DialogueResource
## Título ("~ start") onde a conversa começa.
@export var start_title: String = "start"
## Nome mostrado quando a fala não tem personagem ("Nome: fala"). Vazio = nome do objeto pai.
@export var speaker_name: String = ""

@export_group("Retrato 3D")
## Mostra o objeto num quadro 3D ao lado da caixa de diálogo.
@export var show_portrait: bool = true
## Cena do retrato (modelo com AnimationPlayer, luz/câmera opcionais). Vazio = cópia das malhas do pai.
## Com uma Camera3D dentro da cena, ela é usada; senão a câmera enquadra o modelo sozinha.
@export var portrait_scene: PackedScene

@export_group("Câmera no mundo")
## Vira a câmera do jogador para o objeto ao começar a conversa.
@export var focus_camera: bool = true
## Ponto para onde a câmera olha. Vazio = posição do pai + `focus_height`.
@export var focus_point: Node3D
@export var focus_height: float = 1.0

@export_group("Animações no mundo")
## AnimationPlayer do objeto no mapa (para as tags [#anim=...]). Vazio = procura dentro do pai.
@export var world_animation_player: AnimationPlayer

@export_group("Voz (blip por letra)")
## Sons sorteados enquanto o texto é digitado. Vazio = sem voz.
@export var voice_sounds: Array[AudioStream] = []
@export var voice_pitch: float = 1.0
@export_range(0.0, 0.5) var voice_pitch_variation: float = 0.08
@export var voice_volume_db: float = -6.0
## Toca um blip a cada N letras.
@export_range(1, 10) var voice_every_letters: int = 2

@export_group("Outros")
## Cena da caixa de diálogo. Vazio = a padrão do jogo (GlobalDialogue.DEFAULT_BALLOON).
@export var balloon_scene: PackedScene
## Registra "Conversou com X" no histórico de ações.
@export var log_in_history: bool = true

## Quantas vezes a conversa já começou (o `times_talked()` do .dialogue).
var talk_count: int = 0


func _ready() -> void:
	var comp := get_parent().get_node_or_null("InteractableComponent")
	if comp != null and comp.has_signal(&"interacted") \
			and not comp.is_connected(&"interacted", _on_interactable_component_interacted):
		comp.connect(&"interacted", _on_interactable_component_interacted)


func _on_interactable_component_interacted() -> void:
	start()


## Começa a conversa (também dá para chamar por código, ex.: gatilho de área).
func start(title: String = "") -> void:
	GlobalDialogue.start(self, title)


func get_speaker_name() -> String:
	return speaker_name if not speaker_name.is_empty() else String(get_parent().name)


## Onde a câmera do jogador deve olhar.
func get_focus_position() -> Vector3:
	if focus_point != null:
		return focus_point.global_position
	var p := get_parent() as Node3D
	return (p.global_position if p != null else Vector3.ZERO) + Vector3.UP * focus_height


func get_world_animation_player() -> AnimationPlayer:
	if world_animation_player != null:
		return world_animation_player
	var found := get_parent().find_children("*", "AnimationPlayer", true, false)
	return found[0] as AnimationPlayer if not found.is_empty() else null


## DialogueComponent do objeto (`node` pode ser o próprio objeto ou um filho dele, ex.: o InteractableComponent).
static func find_on(node: Node) -> DialogueComponent:
	if node == null:
		return null
	if node is DialogueComponent:
		return node
	for owner_node in [node, node.get_parent()]:
		if owner_node == null:
			continue
		for c in owner_node.get_children():
			if c is DialogueComponent:
				return c
	return null


## Cenas antigas: "Dialogue" e "Balloon_Scene" viraram `dialogue` e `balloon_scene`.
func _set(property: StringName, value: Variant) -> bool:
	if property == &"Dialogue":
		dialogue = value as DialogueResource
		return true
	if property == &"Balloon_Scene":
		balloon_scene = value as PackedScene
		return true
	return false
