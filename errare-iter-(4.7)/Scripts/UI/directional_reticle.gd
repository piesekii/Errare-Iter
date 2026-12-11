@tool
class_name DirectionalReticle
extends Control
## Mira direcional com cursor solto (estilo Mordhau). Criada pelo MeleeController.
##   • Uma barra (arco) para cada direção que a arma tem; a largura vem do manejo da arma (WeaponData).
##   • Anel no centro = zona da estocada.
##   • Pontinho = cursor solto; fica vermelho num buraco entre as barras (golpe desajeitado).
##   • A barra escolhida (ou a do golpe em andamento) acende.
## Edite o visual na cena (Assets/UI/HUD/directional_reticle.tscn).

## Raio do círculo das barras (px).
@export var radius := 26.0:
	set(v): radius = v; queue_redraw()
## Espessura das barras (px).
@export var bar_thickness := 3.0:
	set(v): bar_thickness = v; queue_redraw()
@export var color := Color(0.93, 0.86, 0.7, 0.4):
	set(v): color = v; queue_redraw()
@export var highlight_color := Color(1.0, 0.75, 0.3, 1.0):
	set(v): highlight_color = v; queue_redraw()
## Pontinho do cursor.
@export var cursor_radius := 2.5:
	set(v): cursor_radius = v; queue_redraw()
@export var cursor_color := Color(1, 1, 1, 0.9):
	set(v): cursor_color = v; queue_redraw()
## Cor do cursor e da barra num buraco (golpe desajeitado).
@export var clumsy_color := Color(0.9, 0.25, 0.2, 1.0):
	set(v): clumsy_color = v; queue_redraw()
## Mostrar o anel da zona da estocada.
@export var show_stab_ring := true:
	set(v): show_stab_ring = v; queue_redraw()

const ANGLE := {1: 180.0, 2: 0.0, 3: 90.0, 4: 270.0}   # LEFT, RIGHT, OVERHEAD, UNDERHAND (graus, 0 = direita)
const STAB := 5

var _available: Array[int] = [1, 2, 3, 4, 5]   # no editor mostra tudo
var _aimed := 1
var _cursor := Vector2(-0.6, 0.0)
var _bar_deg := 60.0
var _stab_zone := 0.35
var _clumsy := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func set_state(available: Array[int], aimed: int, cursor: Vector2, bar_deg: float, stab_zone: float, clumsy: bool) -> void:
	_available = available.duplicate()
	_aimed = aimed
	_cursor = cursor
	_bar_deg = bar_deg
	_stab_zone = stab_zone
	_clumsy = clumsy
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	for d in _available:
		if not ANGLE.has(d):
			continue
		var on := d == _aimed
		var col := (clumsy_color if _clumsy else highlight_color) if on else color
		# arco: ângulo de tela tem y para baixo, então o "cima" (90°) vira -90° no draw_arc
		var mid := -deg_to_rad(ANGLE[d])
		var half := deg_to_rad(_bar_deg) * 0.5
		draw_arc(c, radius, mid - half, mid + half, 16, col, bar_thickness * (1.6 if on else 1.0), true)
	if show_stab_ring and _available.has(STAB):
		var on_stab := _aimed == STAB
		draw_arc(c, radius * _stab_zone, 0.0, TAU, 24, highlight_color if on_stab else color,
				bar_thickness * (0.8 if on_stab else 0.5), true)
	var cur_col := clumsy_color if _clumsy else cursor_color
	draw_circle(c + _cursor * radius, cursor_radius, cur_col)
