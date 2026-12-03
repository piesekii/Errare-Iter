class_name TimedBuffEffect
extends ItemEffect
## Ao usar: bônus temporário nos atributos (poção de força, comida que dá defesa...).

@export var modifiers: Array[StatModifier] = []
@export var duration: float = 30.0


func describe() -> String:
	var parts := PackedStringArray()
	for m in modifiers:
		if m != null:
			parts.append(m.describe())
	return "%s por %d s" % [", ".join(parts), roundi(duration)]


func on_use(inv: PlayerInventory, _item: InventoryItem) -> bool:
	if modifiers.is_empty():
		return false
	inv.add_timed_modifiers(modifiers, duration)
	return true
