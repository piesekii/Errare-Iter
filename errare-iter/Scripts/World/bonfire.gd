class_name Bonfire
extends StaticBody3D
## Fogueira (estilo Dark Souls). 1ª interação acende; depois abre o menu Descansar / Viajar / Sair.
## Descansar: enche vida e cargas de cura (estus), vira ponto de respawn, grava o save e recarrega a
## fase (os inimigos voltam). No Blender: objeto "Bonfire_Replace" (cena em Levels/Assets/Replacers).

## Nome no menu e na viagem rápida.
@export var display_name := "Fogueira"
## Id único. Vazio = caminho do nó na fase (estável para objetos vindos do Blender).
@export var bonfire_id := ""
## Onde o player aparece ao descansar/renascer (olhando para a fogueira). Vazio = 1,5 m à frente.
@export var spawn_point: Marker3D
## Liga só com a fogueira acesa (luz, fogo, partículas...).
@export var lit_nodes: Array[Node3D] = []

var is_lit := false


func _ready() -> void:
	add_to_group(&"bonfire")
	is_lit = GlobalSave.lit_bonfires.has(get_bonfire_id())
	_apply_lit()
	var interactable := get_node_or_null("InteractableComponent")
	if interactable:
		interactable.interacted_by_character.connect(_on_interacted)


func get_bonfire_id() -> String:
	return bonfire_id if bonfire_id != "" else GlobalSave.id_of(self)


func _on_interacted(character: Node3D) -> void:
	var player := character as Player
	if player == null:
		player = GlobalPlayerVariables.player
	if not is_lit:
		is_lit = true
		_apply_lit()
		GlobalSave.light_bonfire(self)
		return
	GlobalSave.open_menu(self, player)


func _apply_lit() -> void:
	for n in lit_nodes:
		if n:
			n.visible = is_lit


## Põe o player no ponto de respawn, olhando para a fogueira.
func place_player(player: Node3D) -> void:
	var pos := spawn_point.global_position if spawn_point else global_position + global_transform.basis.z * 1.5
	player.global_position = pos
	var look := global_position - pos
	look.y = 0.0
	if look.length() > 0.01:
		player.rotation.y = atan2(-look.x, -look.z)
