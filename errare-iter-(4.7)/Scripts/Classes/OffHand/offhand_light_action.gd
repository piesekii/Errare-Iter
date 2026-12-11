@tool
class_name OffHandLightAction
extends OffHandAction
## Tocha, vela, lanterna...
##   • Toque rápido no botão = golpe fraco (os golpes do WeaponData do item; vazio = sem golpe).
##   • Segurar = levanta a mão e a luz brilha mais; soltar abaixa.
## A luz é qualquer Light3D (OmniLight3D, SpotLight3D) dentro do modelo do item (WeaponData.scene).
## A piora na furtividade vem dos `modifiers` do item (Stealth negativo), não desta ação.

## Animação de mão levantada (nome curto, ex.: "LH_Torch_Raise"). Vazio = só a luz muda.
@export var raise_animation: StringName = &""
## Segurar mais que isso (s) levanta; soltar antes = golpe.
@export var hold_time: float = 0.2
@export var raise_blend: float = 0.15
@export var lower_blend: float = 0.2
## Multiplicadores da luz com a mão levantada.
@export var raised_energy_multiplier: float = 2.0
@export var raised_range_multiplier: float = 1.4
## Velocidade da transição da luz (1/s).
@export var light_speed: float = 6.0


func on_equip(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	s.pressed = false
	s.raised = false
	s.held_for = 0.0
	s.k = 0.0                 # 0 = luz normal, 1 = luz levantada
	s.lights = []             # [[Light3D, energia base, alcance base]]
	s.instance = null


func on_unequip(ctrl: OffHandController) -> void:
	_set_light(ctrl.action_state, 0.0)


func on_press(ctrl: OffHandController) -> void:
	ctrl.action_state.pressed = true
	ctrl.action_state.held_for = 0.0


func on_release(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	if not s.get("pressed", false):
		return
	s.pressed = false
	if s.raised:
		s.raised = false
		ctrl.melee.play_idle(lower_blend)
	else:
		# Toque rápido: golpe fraco (o MeleeController checa estamina e a outra mão).
		ctrl.melee.press_attack()
		ctrl.melee.release_attack()


func process(ctrl: OffHandController, delta: float) -> void:
	var s := ctrl.action_state
	_find_lights(ctrl, s)
	if s.pressed and not s.raised:
		s.held_for += delta
		if s.held_for >= hold_time and not ctrl.melee.is_busy() and ctrl.can_use():
			s.raised = true
			ctrl.play(raise_animation, raise_blend)
	if s.raised and ctrl.melee.is_busy():
		s.raised = false   # algo interrompeu (troca de arma etc.)
	s.k = move_toward(s.k, 1.0 if s.raised else 0.0, light_speed * delta)
	_set_light(s, s.k)


func is_busy(ctrl: OffHandController) -> bool:
	return ctrl.action_state.get("raised", false)


## O modelo é montado só depois da animação de sacar: procura as luzes quando ele aparece.
func _find_lights(ctrl: OffHandController, s: Dictionary) -> void:
	var inst := ctrl.melee.weapon_instance()
	if inst == s.instance:
		return
	s.instance = inst
	s.lights = []
	if inst == null:
		return
	for l in inst.find_children("*", "Light3D", true, false):
		var light := l as Light3D
		var rng := 0.0
		if light is OmniLight3D:
			rng = (light as OmniLight3D).omni_range
		elif light is SpotLight3D:
			rng = (light as SpotLight3D).spot_range
		s.lights.append([light, light.light_energy, rng])


func _set_light(s: Dictionary, k: float) -> void:
	for entry in s.get("lights", []):
		var light: Light3D = entry[0]
		if not is_instance_valid(light):
			continue
		light.light_energy = entry[1] * lerpf(1.0, raised_energy_multiplier, k)
		var rng: float = entry[2] * lerpf(1.0, raised_range_multiplier, k)
		if light is OmniLight3D:
			(light as OmniLight3D).omni_range = rng
		elif light is SpotLight3D:
			(light as SpotLight3D).spot_range = rng
