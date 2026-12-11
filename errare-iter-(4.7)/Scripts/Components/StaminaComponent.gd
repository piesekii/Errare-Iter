class_name StaminaComponent
extends Node
## Estamina em BARRAS (estilo King's Field). Um único recurso para tudo: correr gasta, atacar zera.
##
## - O total é `bars * bar_size`. Mais barras = mais estamina guardada (upgrade: `set_bars()` / `add_bar()`).
## - Recarrega devagar e contínuo; as barras vão enchendo uma de cada vez, da esquerda para a direita.
## - Correr gasta aos poucos (`drain`). Golpe normal (e arremesso) só pausa a recarga (`consume_partial`);
##   com `attack_empties_partial` ligado, ele também zera a barra parcial (regra antiga).
## - Golpe forte exige pelo menos UMA barra cheia (`has_full_bar`).
##
## Como usar: filho do Player. Quem gasta (Player, MeleeController) só chama os métodos abaixo;
## quem mostra (StaminaBar) ouve `changed`.

## Valor ou número de barras mudou (a HUD redesenha).
signal changed(value: float, maximum: float)
## Chegou a zero correndo: fica exausto até recuperar `exhaustion_recover_ratio` de uma barra.
signal exhausted
signal recovered

## Quantidade de barras. Aumentar enche só o espaço novo, não dá estamina de graça.
@export_range(1, 12) var bars: int = 3:
	set(v):
		bars = maxi(v, 1)
		value = minf(value, max_value())
		changed.emit(value, max_value())
## Estamina que cabe em UMA barra.
@export var bar_size: float = 100.0
@export_group("Recarga")
## Estamina por segundo.
@export var regen_per_second: float = 20.0
## Espera, em segundos, depois de gastar antes de começar a recarregar.
@export var regen_delay: float = 1.0
## Depois de zerar correndo, só volta a correr ao ter esta fração de UMA barra (1 = barra cheia).
@export_range(0.0, 1.0) var exhaustion_recover_ratio: float = 1.0
@export_group("Golpes")
## Desligado: golpe normal/arremesso não custa nada, só pausa a recarga por `regen_delay`.
## Ligado: também zera a barra que está recarregando (barras cheias ficam intactas).
@export var attack_empties_partial: bool = false

## Multiplicador da recarga (ex.: agachado recarrega mais rápido). Quem usa define a cada frame.
var regen_multiplier: float = 1.0
var value: float = 0.0
var is_exhausted: bool = false
var _regen_timer: float = 0.0
## Quem está impedindo a recarga agora (ex.: carregando um arremesso). Vazio = recarrega normal.
var _regen_blockers: Dictionary = {}


func _ready() -> void:
	value = max_value()
	changed.emit(value, max_value())


func _process(delta: float) -> void:
	_regen_timer = maxf(_regen_timer - delta, 0.0)
	if _regen_timer > 0.0 or not _regen_blockers.is_empty() or value >= max_value():
		return
	_set_value(value + regen_per_second * regen_multiplier * delta)
	if is_exhausted and value >= bar_size * exhaustion_recover_ratio:
		is_exhausted = false
		recovered.emit()


func max_value() -> float:
	return bars * bar_size


## Barras totalmente cheias (0..bars).
func full_bars() -> int:
	return mini(int(value / bar_size), bars)


## Pode fazer o golpe forte?
func has_full_bar() -> bool:
	return value >= bar_size


## Gasto contínuo (correr). Devolve false se zerou. Reinicia a espera da recarga.
func drain(amount: float) -> bool:
	_regen_timer = regen_delay
	_set_value(value - amount)
	if value <= 0.0 and not is_exhausted:
		is_exhausted = true
		exhausted.emit()
	return value > 0.0


## Gasto sem exaustão (carregar golpe forte): reinicia a espera da recarga. Devolve quanto gastou de fato.
func spend(amount: float) -> float:
	_regen_timer = regen_delay
	var before := value
	_set_value(value - amount)
	return before - value


## Devolve estamina (toque que cancelou a carga).
func restore(amount: float) -> void:
	_set_value(value + amount)


## Golpe normal / arremesso: pausa a recarga (reinicia a espera). Não gasta nada, a menos que
## `attack_empties_partial` esteja ligado (aí zera só a barra parcial; barras cheias ficam intactas).
func consume_partial() -> void:
	_regen_timer = regen_delay
	if attack_empties_partial:
		_set_value(float(full_bars()) * bar_size)


## Zera tudo (uso futuro: dano, efeitos).
func consume_all() -> void:
	_regen_timer = regen_delay
	_set_value(0.0)


## Impede a recarga enquanto `source` não chamar `unblock_regen`. Várias fontes podem bloquear ao mesmo tempo.
func block_regen(source: Object) -> void:
	_regen_blockers[source.get_instance_id()] = true


## Libera o bloqueio de `source`. A espera normal (`regen_delay`) começa a contar daqui.
func unblock_regen(source: Object) -> void:
	if _regen_blockers.erase(source.get_instance_id()):
		_regen_timer = regen_delay


func is_regen_blocked() -> bool:
	return not _regen_blockers.is_empty()


## Upgrade: muda o número de barras (a nova barra começa vazia e enche com o tempo).
func set_bars(new_bars: int) -> void:
	bars = new_bars


func add_bar(count: int = 1) -> void:
	bars += count


func fill() -> void:
	_set_value(max_value())


func _set_value(v: float) -> void:
	var nv := clampf(v, 0.0, max_value())
	if is_equal_approx(nv, value):
		return
	value = nv
	changed.emit(value, max_value())
