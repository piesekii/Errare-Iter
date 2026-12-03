class_name StatsComponent
extends Node
## Atributos do jogador = valor base + modificadores ativos.
##   valor = (base + soma dos FLAT) * (1 + soma dos PERCENT / 100)
##
## Cada conjunto de modificadores pertence a uma "fonte" (o item equipado, um buff...),
## então tirar um item remove exatamente os bônus dele.
## Quem aplica os valores no jogo é o PlayerInventory (_apply_stats), ouvindo `changed`.

signal changed

var _base: Dictionary = {}     # StringName -> float
var _sources: Dictionary = {}  # fonte (Object) -> Array de StatModifier


func set_base(stat: StringName, value: float) -> void:
	_base[stat] = value
	changed.emit()


func get_base(stat: StringName) -> float:
	return _base.get(stat, 0.0)


## Liga os modificadores de uma fonte (substitui os anteriores dessa mesma fonte).
func add_modifiers(source: Object, modifiers: Array) -> void:
	if modifiers.is_empty():
		return
	_sources[source] = modifiers.duplicate()
	changed.emit()


func remove_modifiers(source: Object) -> void:
	if _sources.erase(source):
		changed.emit()


func get_value(stat: StringName) -> float:
	return _compute(stat, null, [])


## Valor "e se": sem os modificadores de `without` e com `extra` somados.
## Usado na comparação do inventário (trocar o item equipado por outro).
func preview_value(stat: StringName, without: Object, extra: Array) -> float:
	return _compute(stat, without, extra)


## Dano recebido depois da defesa (estilo Souls: retorno decrescente, nunca zera).
func mitigate_damage(amount: float) -> float:
	var defense := maxf(get_value(Stat.DEFENSE), 0.0)
	return amount * 100.0 / (100.0 + defense)


func _compute(stat: StringName, without: Object, extra: Array) -> float:
	var flat := 0.0
	var percent := 0.0
	for source in _sources:
		if source == without:
			continue
		for mod in _sources[source]:
			var m := mod as StatModifier
			if m != null and m.stat == stat:
				if m.mode == StatModifier.Mode.FLAT:
					flat += m.value
				else:
					percent += m.value
	for mod in extra:
		var m := mod as StatModifier
		if m != null and m.stat == stat:
			if m.mode == StatModifier.Mode.FLAT:
				flat += m.value
			else:
				percent += m.value
	return (get_base(stat) + flat) * (1.0 + percent / 100.0)
