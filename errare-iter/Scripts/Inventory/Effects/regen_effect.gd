class_name RegenEffect
extends ItemEffect
## Enquanto equipado: recupera vida aos poucos (anel de regeneração).

@export var health_per_second: float = 1.0


func describe() -> String:
	return "Regenera %s de vida por segundo" % String.num(health_per_second, 1)


func on_process(inv: PlayerInventory, _item: InventoryItem, delta: float) -> void:
	if inv.health != null and not inv.health.is_dead and inv.health.health < inv.health.max_health:
		inv.health.heal(health_per_second * delta)
