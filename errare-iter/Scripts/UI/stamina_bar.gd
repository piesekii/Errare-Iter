class_name StaminaBar
extends Control
## Barra de estamina segmentada (uma caixa por barra). Desenha sozinha; só precisa do StaminaComponent.
## A barra que está cheia acende (cor "ready"): é a que libera o golpe forte.
##
## Cena: filho do node "UI" do Player. Âncora embaixo à esquerda; o tamanho do Control define o desenho.

@export var stamina: StaminaComponent:
	set(v):
		if stamina != null and stamina.changed.is_connected(_on_changed):
			stamina.changed.disconnect(_on_changed)
		stamina = v
		if stamina != null:
			stamina.changed.connect(_on_changed)
		queue_redraw()
@export var gap: float = 4.0
@export var border: float = 2.0
@export var color_back := Color(0.05, 0.05, 0.05, 0.75)
@export var color_border := Color(0.75, 0.7, 0.55, 1.0)
@export var color_fill := Color(0.35, 0.65, 0.3, 1.0)
## Barra inteira: pronta para o golpe forte.
@export var color_ready := Color(0.95, 0.85, 0.35, 1.0)
## Estamina zerada correndo (exausto).
@export var color_exhausted := Color(0.7, 0.2, 0.2, 1.0)


func _on_changed(_value: float, _max: float) -> void:
	queue_redraw()


func _draw() -> void:
	if stamina == null:
		return
	var n := stamina.bars
	var w := (size.x - gap * (n - 1)) / n
	for i in n:
		var x := i * (w + gap)
		var r := Rect2(x, 0.0, w, size.y)
		draw_rect(r, color_back)
		var fill := clampf(stamina.value / stamina.bar_size - i, 0.0, 1.0)
		if fill > 0.0:
			var col := color_ready if fill >= 1.0 else color_fill
			if stamina.is_exhausted:
				col = color_exhausted
			var inner := r.grow(-border)
			inner.size.x *= fill
			draw_rect(inner, col)
		draw_rect(r, color_border, false, border)
