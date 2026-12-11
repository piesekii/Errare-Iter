class_name HealEffect
extends ItemEffect
## Ao usar: recupera vida (erva, poção, comida).

@export var amount: float = 30.0
## true: `amount` é porcentagem da vida máxima.
@export var percent: bool = false


func describe() -> String:
	return "Recupera %s de vida" % (("%d%%" % roundi(amount)) if percent else str(roundi(amount)))


func on_use(inv: PlayerInventory, _item: InventoryItem) -> bool:
	var health := inv.health
	if health == null or health.is_dead or health.health >= health.max_health:
		inv.notify("A vida já está cheia.")
		return false
	health.heal(health.max_health * amount / 100.0 if percent else amount)
	return true
