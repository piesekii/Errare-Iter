class_name DialogueComponent
extends Node

@export var Dialogue : Resource
@export var Balloon_Scene : PackedScene
func _on_interactable_component_interacted() -> void:
	DialogueManager.show_dialogue_balloon_scene(Balloon_Scene, Dialogue)
	
