extends Node3D


func _input(event: InputEvent):
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_movement += event.relative

@export_group("Sway")
@export var sway_lerp: float = 10.0
@export var sway_strength: float = 1.0
@export var sway_max_angle: float = 15.0       
@export var mouse_sensitivity: float = 0.05
@export var position_sway_amount: float = 0.01 

@export_group("Idle")
@export var idle_enabled: bool = true
@export var idle_speed: float = 1.6            
@export var idle_pos_amount: Vector3 = Vector3(0.004, 0.006, 0.0)
@export var idle_rot_amount: Vector3 = Vector3(0.4, 0.3, 0.2)

var mouse_movement: Vector2 = Vector2.ZERO
var idle_time: float = 0.0
var _rest: Transform3D            # transform original do nó (pose de repouso)
var _sway_rot := Vector3.ZERO
var _sway_pos := Vector3.ZERO


func _ready() -> void:
	_rest = transform


# Física, não _process: com a interpolação de física ligada, o movimento fica liso.
func _physics_process(delta: float) -> void:
	var t := 1.0 - exp(-sway_lerp * delta)
	var target_rot := Vector3(
		clampf(deg_to_rad(mouse_movement.y * mouse_sensitivity), -deg_to_rad(sway_max_angle), deg_to_rad(sway_max_angle)),
		clampf(deg_to_rad(-mouse_movement.x * mouse_sensitivity), -deg_to_rad(sway_max_angle), deg_to_rad(sway_max_angle)),
		0.0
	) * sway_strength
	target_rot.z = -target_rot.y * 0.5

	var target_pos := Vector3(
		-mouse_movement.x * position_sway_amount * 0.01,
		mouse_movement.y * position_sway_amount * 0.01,
		0.0
	) * sway_strength

	var idle_rot := Vector3.ZERO
	var idle_pos := Vector3.ZERO
	if idle_enabled:
		idle_time += delta * idle_speed
		var breath := sin(idle_time)
		var drift := sin(idle_time * 0.5 + 1.3)
		var sway_x := cos(idle_time * 0.7)
		idle_pos = Vector3(sway_x * idle_pos_amount.x, breath * idle_pos_amount.y, 0.0)
		idle_rot = Vector3(
			deg_to_rad(breath * idle_rot_amount.x),
			deg_to_rad(sway_x * idle_rot_amount.y),
			deg_to_rad(drift * idle_rot_amount.z)
		)

	_sway_rot = _sway_rot.lerp(target_rot + idle_rot, t)
	_sway_pos = _sway_pos.lerp(target_pos + idle_pos, t)
	# Deslocamento aplicado no espaço do pai (HandSway): mesmo pivô e mesmas direções de antes.
	transform = Transform3D(Basis.from_euler(_sway_rot), _sway_pos) * _rest

	mouse_movement = mouse_movement.lerp(Vector2.ZERO, t)
