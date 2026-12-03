class_name LifestealEffect
extends ItemEffect
## Enquanto equipado: cada golpe que acerta um inimigo devolve parte do dano como vida.

@export_range(0.0, 100.0) var percent_of_damage: float = 10.0


func describe() -> String:
	return "Rouba %d%% do dano causado como vida" % roundi(percent_of_damage)


func on_hit_landed(inv: PlayerInventory, _item: InventoryItem, hit: HitData) -> void:
	if inv.health != null and hit.reactive and hit.damage > 0.0:
		inv.health.heal(hit.damage * percent_of_damage / 100.0)
