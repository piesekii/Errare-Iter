class_name InventoryItem
extends RefCounted
## Uma pilha de itens dentro do inventário (ou equipada): o tipo (ItemData), a quantidade e
## onde está no grid. O ItemData é a "ficha" compartilhada; isto é a cópia que o jogador carrega.

var data: ItemData
var count: int = 1
## Canto superior esquerdo no grid (só vale enquanto está no grid).
var cell: Vector2i = Vector2i.ZERO
## Girado 90° no grid (largura e altura trocadas).
var rotated: bool = false
## Cargas restantes (itens com ItemData.max_charges > 0, ex.: estus).
var charges: int = 0


func _init(p_data: ItemData = null, p_count: int = 1) -> void:
	data = p_data
	count = p_count
	if data != null:
		charges = data.max_charges


## Tamanho ocupado no grid, considerando a rotação atual.
func size() -> Vector2i:
	return size_for(rotated)


func size_for(is_rotated: bool) -> Vector2i:
	var s = data.size
	return Vector2i(s.y, s.x) if is_rotated else s


func space_left() -> int:
	return data.max_stack - count
