@tool
class_name OffHandShieldAction
extends OffHandAction
## Escudo na mão esquerda.
##   • Segurar o botão = escudo erguido (animação idle erguida em loop): bloqueia golpes que vêm da frente (`block_angle`).
##     O dano cai `damage_reduction` e o bloqueio gasta estamina proporcional ao dano do golpe.
##     Sem estamina para segurar o golpe = guarda quebrada: o escudo cai e fica travado um tempo.
##   • Parry (só com `can_parry`): golpe que chega nos primeiros `parry_window` s depois de erguer
##     é aparado: dano zero, sem estamina, e o inimigo é interrompido e cambaleia.
##   • Toque rápido (soltar antes de `tap_time`) = empurrão: afasta quem está na frente, sem dano.
##   • Erguido: anda mais devagar e (opcional) a estamina não recarrega. Atacar com a mão direita
##     abaixa o escudo; segurando o botão, ele volta a subir quando o golpe acaba.
##
## O bloqueio acontece no HitReceiver do jogador (o escudo se registra como "guard" dele), então vale
## para qualquer golpe que chega por lá: corpo a corpo e projéteis.

@export_group("Animações (nomes curtos, ex.: LH_Shield_Idle)")
## Escudo erguido parado (idle). Entra com `raise_blend`; se não estiver em loop no import, reinicia sozinha.
@export var raised_idle_animation: StringName = &""
## Golpe bloqueado (curta); depois volta para a pose erguida.
@export var impact_animation: StringName = &""
@export var parry_animation: StringName = &""
@export var push_animation: StringName = &""
@export var guard_break_animation: StringName = &""
## Transição (s) da mão para a idle erguida.
@export var raise_blend: float = 0.12
@export var lower_blend: float = 0.15

@export_group("Bloqueio")
## Fração do dano segurada pelo escudo (0.8 = passa 20%).
@export_range(0.0, 1.0) var damage_reduction: float = 0.8
## Fração do empurrão segurada.
@export_range(0.0, 1.0) var knockback_reduction: float = 0.8
## Estamina gasta por ponto de dano do golpe (antes da redução).
@export var stamina_per_damage: float = 1.5
## Abertura da defesa, em graus, centrada na direção da câmera (120 = 60° para cada lado).
@export_range(10.0, 360.0) var block_angle: float = 120.0
## Também bloqueia projéteis (golpes com a tag "thrown" ou "projectile").
@export var blocks_projectiles: bool = true
## Guarda quebrada: tempo (s) com o escudo travado abaixado.
@export var guard_break_time: float = 1.2
## Velocidade de andar com o escudo erguido (1 = normal).
@export_range(0.1, 1.0) var raised_speed_multiplier: float = 0.6
## Com o escudo erguido a estamina não recarrega.
@export var blocks_regen_while_raised: bool = true

@export_group("Parry")
## Só escudos marcados aparam golpes.
@export var can_parry: bool = false
## Janela (s) depois de erguer em que o golpe é aparado.
@export var parry_window: float = 0.2
## Tempo (s) que o inimigo fica cambaleando (multiplicado pelo stagger_multiplier dele).
@export var parry_stagger_time: float = 1.2
@export var parry_hitstop: float = 0.08

@export_group("Empurrão (toque rápido)")
## Soltar antes disso (s) = empurrão.
@export var tap_time: float = 0.2
## Alcance (m) e abertura (graus) do empurrão.
@export var push_range: float = 1.8
@export_range(10.0, 360.0) var push_angle: float = 90.0
## Velocidade dada a quem é empurrado (m/s). Inimigos com hyper armor no meio do golpe não se movem.
@export var push_force: float = 7.0
@export var push_stamina_cost: float = 15.0
## Camadas atingidas pelo empurrão (vazio = as do MeleeController da mão esquerda).
@export_flags_3d_physics var push_mask: int = 0

@export_group("Sons")
@export var block_sounds: Array[AudioStream] = []
@export var parry_sounds: Array[AudioStream] = []
@export var guard_break_sounds: Array[AudioStream] = []
@export var push_sounds: Array[AudioStream] = []
@export var sound_volume_db: float = 0.0

@export_group("Tremor de câmera (0..1)")
@export var block_shake: float = 0.35
@export var parry_shake: float = 0.5
@export var guard_break_shake: float = 0.8


# ---------------------------------------------------------------- ganchos

func on_equip(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	s.pressed = false
	s.held_for = 0.0
	s.raised = false
	s.raised_for = 0.0
	s.locked = 0.0        # guarda quebrada: tempo restante travado
	s.impact = 0.0        # tempo restante da animação de impacto
	s.guard = _guard.bind(ctrl)
	var r := ctrl.get_receiver()
	if r != null:
		r.add_guard(s.guard)


func on_unequip(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	_set_raised(ctrl, s, false, false)
	var r := ctrl.get_receiver()
	if r != null and s.has("guard"):
		r.remove_guard(s.guard)
	s.pressed = false


func on_press(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	s.pressed = true
	s.held_for = 0.0
	_try_raise(ctrl, s)


func on_release(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	if not s.get("pressed", false):
		return
	s.pressed = false
	var tap: bool = s.held_for < tap_time
	_set_raised(ctrl, s, false)
	if tap and s.locked <= 0.0:
		_push(ctrl)


func process(ctrl: OffHandController, delta: float) -> void:
	var s := ctrl.action_state
	if s.is_empty():
		return
	if s.pressed:
		s.held_for += delta
	if s.locked > 0.0:
		s.locked = maxf(s.locked - delta, 0.0)
	if s.raised:
		s.raised_for += delta
		if ctrl.melee.is_busy():
			_set_raised(ctrl, s, false, false)   # algo interrompeu (troca de item etc.)
		elif s.impact > 0.0:
			s.impact -= delta
			if s.impact <= 0.0:
				ctrl.play(raised_idle_animation, 0.1)   # volta para a idle erguida
		elif not ctrl.is_playing(raised_idle_animation):
			ctrl.play(raised_idle_animation, 0.0)   # idle sem loop: recomeça
	elif s.pressed:
		_try_raise(ctrl, s)   # ex.: a mão direita terminou o golpe, a guarda destravou


func is_busy(ctrl: OffHandController) -> bool:
	return ctrl.action_state.get("raised", false)


## A mão direita vai atacar: o escudo abaixa (volta sozinho se o botão continuar apertado).
func yield_to_other_hand(ctrl: OffHandController) -> bool:
	var s := ctrl.action_state
	if not s.get("raised", false):
		return false
	_set_raised(ctrl, s, false)
	return true


# ---------------------------------------------------------------- erguer / abaixar

func _try_raise(ctrl: OffHandController, s: Dictionary) -> void:
	if s.raised or s.locked > 0.0 or ctrl.melee.is_busy() or not ctrl.can_use():
		return
	if ctrl.right_melee != null and ctrl.right_melee.is_busy():
		return   # a mão direita está golpeando
	_set_raised(ctrl, s, true)


func _set_raised(ctrl: OffHandController, s: Dictionary, on: bool, animate: bool = true) -> void:
	if s.get("raised", false) == on:
		return
	s.raised = on
	s.raised_for = 0.0
	s.impact = 0.0
	var player := ctrl.get_player()
	var stamina := ctrl.get_stamina()
	if on:
		ctrl.play(raised_idle_animation, raise_blend)
		if player != null:
			player.set_speed_modifier(ctrl, raised_speed_multiplier)
		if stamina != null and blocks_regen_while_raised:
			stamina.block_regen(ctrl)
	else:
		if animate:
			ctrl.melee.play_idle(lower_blend)
		if player != null:
			player.clear_speed_modifier(ctrl)
		if stamina != null:
			stamina.unblock_regen(ctrl)


# ---------------------------------------------------------------- defesa (chamada pelo HitReceiver)

func _guard(hit: HitData, ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	if not s.get("raised", false) or hit.damage <= 0.0 or not _covers(ctrl, hit):
		return
	var enemy := hit.attacker as Enemy
	var who := _attacker_name(hit.attacker)

	if can_parry and s.raised_for <= parry_window and enemy != null and enemy.can_be_parried():
		hit.parried = true
		hit.blocked_damage = hit.damage
		hit.damage = 0.0
		hit.knockback = Vector3.ZERO
		hit.stagger_time = 0.0
		enemy.parried(parry_stagger_time)
		ctrl.play(parry_animation, 0.05)
		s.impact = _anim_length(ctrl, parry_animation)
		ctrl.play_sound(parry_sounds, sound_volume_db)
		ctrl.shake(parry_shake)
		ctrl.melee.hitstop(parry_hitstop)
		ctrl.log_action(_fmt(ctrl.inventory.text_parried, who), &"parried")
		return

	var original := hit.damage
	var cost := original * stamina_per_damage
	var stamina := ctrl.get_stamina()
	var covered := 1.0   # fração do golpe que a estamina conseguiu segurar
	if stamina != null and cost > 0.0:
		covered = clampf(stamina.value / cost, 0.0, 1.0)
		stamina.spend(cost)
	hit.blocked = true
	hit.damage = original * (1.0 - damage_reduction * covered)
	hit.blocked_damage = original - hit.damage
	hit.stagger_time = 0.0

	if covered < 1.0:
		hit.guard_broken = true
		_set_raised(ctrl, s, false, false)
		s.locked = guard_break_time
		if not ctrl.play(guard_break_animation, 0.05):
			ctrl.melee.play_idle(lower_blend)
		ctrl.play_sound(guard_break_sounds, sound_volume_db)
		# efeito padrão de atordoado (o mesmo do recoil na parede)
		StunFX.impact(ctrl, hit.point, hit.normal, [], sound_volume_db, guard_break_sounds.is_empty())
		StunFX.stun(ctrl.get_player(), guard_break_time)
		ctrl.shake(guard_break_shake)
		ctrl.log_action(_fmt(ctrl.inventory.text_guard_broken, who), &"guard_broken")
		return

	hit.knockback *= 1.0 - knockback_reduction
	if ctrl.play(impact_animation, 0.05):
		s.impact = _anim_length(ctrl, impact_animation)
	ctrl.play_sound(block_sounds, sound_volume_db)
	ctrl.shake(block_shake)
	#var text := ctrl.inventory.text_blocked.replace("{amount}", String.num(hit.blocked_damage, 1))
	ctrl.log_action(_fmt(ctrl.inventory.text_blocked, "%.1f" % hit.blocked_damage + " damage"), &"blocked")

## O golpe vem de dentro da abertura do escudo (em relação à câmera)?
func _covers(ctrl: OffHandController, hit: HitData) -> bool:
	if not blocks_projectiles and hit.attack != null \
			and (hit.attack.tags.has("thrown") or hit.attack.tags.has("projectile")):
		return false
	if block_angle >= 360.0:
		return true
	var player := ctrl.get_player()
	if player == null:
		return true
	var toward := -hit.direction   # do jogador para de onde o golpe veio
	if hit.attacker != null and hit.attacker != player:
		toward = hit.attacker.global_position - player.global_position
	toward.y = 0.0
	var look := -player.camera.global_basis.z
	look.y = 0.0
	if toward.length_squared() < 0.0001 or look.length_squared() < 0.0001:
		return true
	return toward.normalized().dot(look.normalized()) >= cos(deg_to_rad(block_angle * 0.5))


# ---------------------------------------------------------------- empurrão

func _push(ctrl: OffHandController) -> void:
	var player := ctrl.get_player()
	if player == null or ctrl.melee.is_busy() or not ctrl.can_use():
		return
	var stamina := ctrl.get_stamina()
	if stamina != null and push_stamina_cost > 0.0:
		if stamina.value < push_stamina_cost:
			return
		stamina.spend(push_stamina_cost)
	ctrl.play(push_animation, 0.05)
	ctrl.play_sound(push_sounds, sound_volume_db)

	var look := -player.camera.global_basis.z
	look.y = 0.0
	look = look.normalized()
	var origin := player.global_position
	var shape := SphereShape3D.new()
	shape.radius = push_range
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, origin + Vector3.UP * 0.9)
	q.collision_mask = push_mask if push_mask != 0 else ctrl.melee.hit_mask
	q.collide_with_areas = true
	q.exclude = ThrownProjectile.collect_rids(player)
	var done := {}
	var min_dot := cos(deg_to_rad(push_angle * 0.5))
	for r in player.get_world_3d().direct_space_state.intersect_shape(q, 32):
		var col := r.collider as Node3D
		if col == null:
			continue
		var receiver := HitReceiver.find_for(col)
		var target: Node3D = receiver.get_parent() as Node3D if receiver != null else col
		if target == null or target == player or done.has(target.get_instance_id()):
			continue
		var to := target.global_position - origin
		to.y = 0.0
		if to.length_squared() > 0.0001 and to.normalized().dot(look) < min_dot:
			continue
		done[target.get_instance_id()] = true
		var dir := to.normalized() if to.length_squared() > 0.0001 else look
		if target.has_method("shoved"):
			target.shoved()   # drena a guarda do inimigo (EnemyGuard)
		if target.has_method("apply_knockback"):
			target.apply_knockback(dir * push_force, 0.0)
		elif target is RigidBody3D:
			var rb := target as RigidBody3D
			rb.apply_central_impulse(dir * push_force * sqrt(rb.mass))


# ---------------------------------------------------------------- util

## Escudos antigos: o campo raise_animation virou raised_idle_animation.
func _set(property: StringName, value: Variant) -> bool:
	if property == &"raise_animation":
		if raised_idle_animation == &"":
			raised_idle_animation = value
		return true
	return false


func _anim_length(ctrl: OffHandController, anim: StringName) -> float:
	if anim == &"" or ctrl.melee.weapon == null:
		return 0.0
	var full := ctrl.melee.weapon.anim_name(anim)
	var ap := ctrl.melee.animation_player
	return ap.get_animation(full).length if ap.has_animation(full) else 0.0


func _attacker_name(attacker: Node) -> String:
	if attacker is Enemy and (attacker as Enemy).data != null:
		return (attacker as Enemy).data.get_display_name()
	return String(attacker.name) if attacker != null else ""


func _fmt(text: String, who: String) -> String:
	return text % who if text.contains("%s") else text
