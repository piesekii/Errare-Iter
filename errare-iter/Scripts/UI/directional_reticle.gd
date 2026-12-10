@tool
class_name DirectionalReticle
extends Control
## Tracinhos em volta da mira, um por direção de ataque que a arma tem (estilo Mordhau/Chivalry).
## O tracinho da direção que o mouse aponta agora (ou do golpe em andamento) acende.
## Criado pelo MeleeController (Ataque direcional > direction_reticle_scene). Edite o visual na cena.

## Distância do centro da tela até os tracinhos (px).
@export var radius := 18.0:
	set(v): radius = v; queue_redraw()
@export var tick_length := 8.0:
	set(v): tick_length = v; queue_redraw()
@export var tick_width := 2.0:
	set(v): tick_width = v; queue_redraw()
## Raio do anel da estocada (direção "Frente").
@export var stab_ring_radius := 6.0:
	set(v): stab_ring_radius = v; queue_redraw()
@export var color := Color(0.93, 0.86, 0.7, 0.45):
	set(v): color = v; queue_redraw()
@export var highlight_color := Color(1.0, 0.75, 0.3, 1.0):
	set(v): highlight_color = v; queue_redraw()
## Tracinho aceso fica este tanto maior.
@export var highlight_scale := 1.5:
	set(v): highlight_scale = v; queue_redraw()

var _available: Array[int] = [1, 2, 3, 4, 5]   # no editor mostra todos
var _aimed := 1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func set_state(available: Array[int], aimed: int) -> void:
	if available == _available and aimed == _aimed:
		return
	_available = available.duplicate()
	_aimed = aimed
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	for d in _available:
		var on := d == _aimed
		var col := highlight_color if on else color
		var w := tick_width * (highlight_scale if on else 1.0)
		var l := tick_length * (highlight_scale if on else 1.0)
		match d:
			AttackData.Direction.LEFT:
				draw_line(c + Vector2(-radius - l, 0), c + Vector2(-radius, 0), col, w)
			AttackData.Direction.RIGHT:
				draw_line(c + Vector2(radius, 0), c + Vector2(radius + l, 0), col, w)
			AttackData.Direction.OVERHEAD:
				draw_line(c + Vector2(0, -radius - l), c + Vector2(0, -radius), col, w)
			AttackData.Direction.UNDERHAND:
				draw_line(c + Vector2(0, radius), c + Vector2(0, radius + l), col, w)
			AttackData.Direction.STAB:
				draw_arc(c, stab_ring_radius * (highlight_scale if on else 1.0), 0.0, TAU, 24, col, w * 0.75)
