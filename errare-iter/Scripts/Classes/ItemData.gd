class_name ItemData extends Resource

@export var name: EnumItems.ItemsList
@export var desc: String
@export var texture: Texture2D
@export var dimensions: Vector2i

@export var is_consumable := false
@export var effect_when_consumed : EnumEffects.PlayerEffects
@export var amount_effect := 10
@export var equip_tags: Array[EnumInventorySlots.InventorySlots]   # ex.: [&"hand"] para adagas, lanternas...
## Modelo 3D opcional. Se vazio, o item vira uma "placa" 3D com a textura na frente.
@export var mesh_scene: PackedScene
@export var object_scene : PackedScene

@export_group("Debug")
## Espessura do item (em unidades de slot) quando não há modelo.
@export var depth: float = 0.35
# Cor do corpo/lateral do item quando não há modelo.
@export var color: Color = Color(0.18, 0.2, 0.26)

var is_rotated: bool = false
