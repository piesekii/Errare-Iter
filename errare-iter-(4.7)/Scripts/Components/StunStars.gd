class_name StunStars
extends Node3D
## Estrelinhas de "atordoado" girando sobre a cabeça. Criado por StunFX.stars(); some sozinho.

@export var count := 3
@export var radius := 0.28
@export var spin_speed := 4.0
@export var color := Color(1.0, 0.9, 0.3)

var time_left := 1.0
var _stars: Array[Label3D] = []
var _t := 0.0


func _ready() -> void:
	for i in count:
		var l := Label3D.new()
		l.text = "★"
		l.font_size = 48
		l.pixel_size = 0.004
		l.modulate = color
		l.outline_size = 8
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		add_child(l)
		_stars.append(l)


func refresh(time: float) -> void:
	time_left = maxf(time_left, time)


func _process(delta: float) -> void:
	_t += delta
	time_left -= delta
	if time_left <= 0.0:
		queue_free()
		return
	var fade := clampf(time_left / 0.25, 0.0, 1.0)
	for i in _stars.size():
		var a := _t * spin_speed + TAU * i / _stars.size()
		_stars[i].position = Vector3(cos(a) * radius, sin(_t * 6.0 + i) * 0.04, sin(a) * radius)
		_stars[i].modulate.a = fade
