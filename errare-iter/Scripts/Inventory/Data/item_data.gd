class_name ItemData
extends Resource
## Um tipo de item (um .tres por item). Base de todos os itens: chaves, consumíveis, materiais...
## Equipamentos usam EquipmentData; itens de mão (armas, tocha, vela...), HandItemData.
##
## Criar um item novo: FileSystem > botão direito > New Resource > ItemData (ou uma subclasse),
## preencher e salvar. Nenhum enum ou lista central precisa ser alterado.

## Identificador único (salvar jogo, comparar itens). Ex.: &"rusted_key".
@export var id: StringName = &""
@export var display_name: String = "Item"
@export var icon: Texture2D
## Tamanho no grid (colunas x linhas). Ex.: 1x1, 1x4, 2x2.
@export var size: Vector2i = Vector2i.ONE
## Pode ser girado no grid (tecla R enquanto arrasta).
@export var can_rotate: bool = true
## Quantos iguais cabem no mesmo espaço (1 = não empilha).
@export_range(1, 999) var max_stack: int = 1
## Texto curto do tipo ("Chave", "Erva"...). Vazio = automático.
@export var type_label: String = ""
## Resumo mostrado com os atributos.
@export_multiline var description: String = ""
## História do item (clique no item para ver).
@export_multiline var lore: String = ""
## Cena do objeto 3D criado ao largar o item (e usada para gerar o ícone).
## É um caminho (texto), não uma referência: assim a cena pode apontar para este .tres sem
## criar dependência circular. O import do Blender (I_PK) preenche sozinho.
@export_file("*.tscn", "*.scn") var world_scene_path: String = ""

@export_group("Ícone")
## Sem `icon`, o ícone é gerado da própria mesh. Rotação do modelo (graus) na foto.
@export var icon_rotation: Vector3 = Vector3(25.0, -35.0, 0.0)
## > 1 aproxima, < 1 afasta.
@export_range(0.25, 4.0, 0.05) var icon_zoom: float = 1.0

@export_group("Uso")
## Efeitos ao usar (inventário ou cinto). Lista vazia = item não é usável.
@export var use_effects: Array[ItemEffect] = []
## Gasta 1 unidade ao usar.
@export var consume_on_use: bool = true
## > 0: item com cargas (estus). Usar gasta 1 carga em vez do item; descansar na fogueira enche.
@export_range(0, 99) var max_charges: int = 0


func is_usable() -> bool:
	return not use_effects.is_empty()


## Mesmo tipo de item (mesmo .tres ou mesmo id).
func is_same(other: ItemData) -> bool:
	return other != null and (other == self or (id != &"" and id == other.id))


func get_type_label() -> String:
	if type_label != "":
		return type_label
	return "Consumível" if is_usable() else "Item"


## Cena guardada em tempo de jogo pelo PickableBody quando o caminho está vazio (reserva).
var runtime_world_scene: PackedScene


## Cena para largar o item / gerar o ícone. null = este item não existe no mundo.
func get_world_scene() -> PackedScene:
	if world_scene_path != "" and ResourceLoader.exists(world_scene_path):
		return load(world_scene_path) as PackedScene
	return runtime_world_scene


## Ícone para a UI: o `icon` manual ou o gerado da mesh (null enquanto é gerado).
func get_icon() -> Texture2D:
	return icon if icon != null else ItemIconRenderer.get_icon(self)
