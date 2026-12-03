extends Node
## Autoload "GlobalInventory": acesso ao inventário do jogador de qualquer lugar.
## Ex.: GlobalInventory.has_item(chave)   /   GlobalInventory.inventory.add_item(erva, 3)

## Preenchido pelo PlayerInventory no _ready.
var inventory: PlayerInventory


func has_item(data: ItemData, amount: int = 1) -> bool:
	return inventory != null and inventory.has_item(data, amount)


func remove_item(data: ItemData, amount: int = 1) -> bool:
	return inventory != null and inventory.remove_item(data, amount)
