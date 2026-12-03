class_name ItemEffect
extends Resource
## Efeito especial de um item. Para criar um efeito novo:
##   1) crie um script `extends ItemEffect` com `class_name`;
##   2) sobrescreva só os ganchos que precisar;
##   3) adicione o efeito no item (use_effects para usar, effects para equipado).
##
## IMPORTANTE: o mesmo recurso é compartilhado por todos os itens iguais. Não guarde estado
## (timers, contadores) em variáveis do efeito; use o `inv` (PlayerInventory) para isso.
##
## Ganchos (todos recebem o inventário do jogador e o item que tem o efeito):


## Texto mostrado no painel do item. Ex.: "Recupera 30 de vida".
func describe() -> String:
	return ""


## Item usado (inventário/cinto). Retorne true se fez efeito (aí o item é gasto).
func on_use(_inv: PlayerInventory, _item: InventoryItem) -> bool:
	return false


## Item equipado / desequipado.
func on_equip(_inv: PlayerInventory, _item: InventoryItem) -> void:
	pass


func on_unequip(_inv: PlayerInventory, _item: InventoryItem) -> void:
	pass


## Todo frame enquanto equipado (o jogo pausado não chama).
func on_process(_inv: PlayerInventory, _item: InventoryItem, _delta: float) -> void:
	pass


## O jogador acertou um golpe (enquanto equipado).
func on_hit_landed(_inv: PlayerInventory, _item: InventoryItem, _hit: HitData) -> void:
	pass


## O jogador levou dano (enquanto equipado). `hit` é null quando o dano não veio de golpe.
func on_damage_taken(_inv: PlayerInventory, _item: InventoryItem, _amount: float, _hit: HitData) -> void:
	pass
