class_name RestoreStaminaEffect
extends ItemEffect
## Ao usar: recupera estamina.

@export var amount: float = 100.0


func describe() -> String:
	return "Recupera %d de estamina" % roundi(amount)


func on_use(inv: PlayerInventory, _item: InventoryItem) -> bool:
	var stamina := inv.stamina
	if stamina == null or stamina.value >= stamina.max_value():
		inv.notify("A estamina já está cheia.")
		return false
	stamina.restore(amount)
	return true
