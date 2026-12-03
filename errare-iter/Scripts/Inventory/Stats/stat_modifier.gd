@tool
class_name StatModifier
extends Resource
## Um bônus (ou penalidade) em um atributo. Ex.: +15 Defesa, +10% Dano, -5% Velocidade.
## Usado por equipamentos (enquanto equipados) e por efeitos temporários (TimedBuffEffect).

enum Mode {
	FLAT,     ## Soma ao valor base.
	PERCENT,  ## Porcentagem sobre (base + somas). Ex.: 10 = +10%.
}

## Atributo afetado (lista em Stat.INFO).
@export var stat: StringName = Stat.DEFENSE
@export var mode: Mode = Mode.FLAT
@export var value: float = 0.0


func _validate_property(property: Dictionary) -> void:
	if property.name == "stat":
		property.hint = PROPERTY_HINT_ENUM_SUGGESTION
		property.hint_string = ",".join(Stat.ids())


## Texto para a UI: "+15 Defesa", "+10% Dano".
func describe() -> String:
	var prefix := "+" if value >= 0.0 else "-"
	var amount := absf(value)
	var number := str(roundi(amount)) if is_equal_approx(amount, roundf(amount)) else String.num(amount, 2)
	if mode == Mode.PERCENT:
		return "%s%s%% %s" % [prefix, number, Stat.display_name(stat)]
	return "%s%s %s" % [prefix, number, Stat.display_name(stat)]
