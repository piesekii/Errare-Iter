class_name Stat
## Lista central dos atributos do jogador.
##
## Para criar um atributo novo:
##   1) adicione uma constante e uma entrada em INFO;
##   2) diga o que ele faz em PlayerInventory._apply_stats() (ou leia `stats.get_value()` onde precisar).
## Equipamentos e efeitos se referem aos atributos pelo id (StringName): nada mais precisa mudar.

const MAX_HEALTH := &"max_health"
const DEFENSE := &"defense"
const DAMAGE := &"damage"
const MOVE_SPEED := &"move_speed"
const STEALTH := &"stealth"
const STAMINA_PER_BAR := &"stamina_per_bar"
const STAMINA_REGEN := &"stamina_regen"

## name: texto na UI.
## multiplier: o valor base é 1.0 e aparece como porcentagem (1.10 -> "110%").
## lower_is_better: inverte as cores da comparação (verde quando o valor cai).
const INFO := {
	MAX_HEALTH: {name = "Vida máxima"},
	DEFENSE: {name = "Defesa"},
	DAMAGE: {name = "Dano", multiplier = true},
	MOVE_SPEED: {name = "Velocidade", multiplier = true},
	STEALTH: {name = "Furtividade", decimals = 2},
	STAMINA_PER_BAR: {name = "Estamina por barra"},
	STAMINA_REGEN: {name = "Recarga de estamina"},
}


static func ids() -> PackedStringArray:
	var out := PackedStringArray()
	for id in INFO:
		out.append(String(id))
	return out


static func display_name(id: StringName) -> String:
	return INFO.get(id, {}).get("name", String(id))


static func is_multiplier(id: StringName) -> bool:
	return INFO.get(id, {}).get("multiplier", false)


static func lower_is_better(id: StringName) -> bool:
	return INFO.get(id, {}).get("lower_is_better", false)


## Valor pronto para a UI ("25", "110%", "1.20").
static func format_value(id: StringName, value: float) -> String:
	if is_multiplier(id):
		return "%d%%" % roundi(value * 100.0)
	var decimals: int = INFO.get(id, {}).get("decimals", 0)
	if decimals <= 0:
		return str(roundi(value))
	return String.num(value, decimals)
