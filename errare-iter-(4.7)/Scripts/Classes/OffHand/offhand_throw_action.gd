@tool
class_name OffHandThrowAction
extends OffHandAction
## Arremessáveis da mão esquerda: adaga, shuriken, poção, granada...
##   • Segure o botão para carregar (tem que segurar pelo menos `min_charge_time`; soltar antes cancela).
##     Quanto mais segura (até `full_charge_time`), mais longe vai. Soltar arremessa.
##   • Cada arremesso gasta 1 da pilha que está na mão. Acabou a pilha, a mão fica vazia.
##   • Gasta estamina como um golpe normal (a barra em recarga), se `consumes_stamina`.
##   • `blocks_regen_while_charging`: enquanto segura, a estamina não recarrega.
##   • `auto_throw_at_full_charge`: chegou na carga máxima, arremessa sozinho (desligado = segura o quanto quiser).
## O objeto arremessado é a cena do item no mundo (world_scene_path), que já é pegável:
## adagas e shurikens cravados voltam para a pilha da mão ao pegar (F).

enum Impact {
	STICK,    ## Crava onde bater (parede, chão, inimigo) e fica pegável. Adaga, shuriken.
	SHATTER,  ## Quebra no primeiro impacto e causa dano em área. Poção.
	EXPLODE,  ## Quica com física e explode quando o pavio acaba. Granada.
}

@export var impact: Impact = Impact.STICK

@export_group("Carga")
## Segurar menos que isso (s) e soltar cancela o arremesso.
@export var min_charge_time: float = 0.25
## Segurando até aqui (s) o arremesso chega na força máxima.
@export var full_charge_time: float = 0.9
## Velocidade (m/s) com a carga mínima e com a máxima.
@export var min_speed: float = 8.0
@export var max_speed: float = 24.0
## Ligado: arremessa sozinho ao chegar em `full_charge_time`. Desligado: segura carregado até soltar.
@export var auto_throw_at_full_charge: bool = false

@export_group("Estamina")
## Gasta estamina ao arremessar (a barra em recarga, como um golpe normal).
@export var consumes_stamina: bool = true
## Enquanto carrega (segurando o botão), a estamina não recarrega.
@export var blocks_regen_while_charging: bool = false

@export_group("Animações (nomes curtos, ex.: LH_Throw_Charge)")
@export var charge_animation: StringName = &""
@export var throw_animation: StringName = &""
@export var charge_blend: float = 0.1
## Tempo depois de começar a animação de arremesso até o objeto sair da mão (s).
@export var release_delay: float = 0.08
## Tempo total da animação de arremesso (s): depois disso a mão volta ao idle.
@export var throw_duration: float = 0.35

@export_group("Objeto")
## Cena arremessada. Vazio = a cena do item no mundo (world_scene_path do item).
@export var projectile_scene: PackedScene
## Aponta a frente do modelo (-Z) para onde está voando (adaga, flecha).
@export var align_to_velocity: bool = true
## Giro em voo (graus/s nos eixos locais). Shuriken: (0, 0, 1440).
@export var spin_degrees: Vector3 = Vector3.ZERO
@export var gravity_scale: float = 1.0
## Quanto o objeto entra na superfície ao cravar (m).
@export var stick_depth: float = 0.06
## Fração da velocidade do jogador somada ao arremesso (correndo, joga mais longe).
@export_range(0.0, 1.0) var inherit_velocity: float = 0.5

@export_group("Dano no impacto")
@export var damage: float = 12.0
@export var knockback_force: float = 3.0
@export var stagger_time: float = 0.3
@export var backstab_multiplier: float = 1.5
@export var hitstop: float = 0.0

@export_group("Área (poção e granada)")
@export var radius: float = 3.0
@export var area_damage: float = 40.0
@export var area_knockback: float = 12.0
## Causa dano também em quem arremessou, se estiver no raio.
@export var hurts_thrower: bool = true
## Granada: pavio (s). Começa ao APERTAR o botão (cozinhar); acabou na mão, explode na mão.
@export var fuse_time: float = 3.0
## Efeito visual/sonoro no ponto da explosão/estilhaço (opcional).
@export var effect_scene: PackedScene


func on_equip(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	s.charging = false
	s.throwing = false
	s.held_for = 0.0
	s.fuse = -1.0


func on_unequip(ctrl: OffHandController) -> void:
	_set_charging(ctrl, ctrl.action_state, false)
	super.on_unequip(ctrl)


func on_press(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	if s.get("charging", false) or s.get("throwing", false) or ctrl.melee.is_busy() or not ctrl.can_use():
		return
	_set_charging(ctrl, s, true)
	s.held_for = 0.0
	s.fuse = fuse_time if impact == Impact.EXPLODE else -1.0
	ctrl.play(charge_animation, charge_blend)


func on_release(ctrl: OffHandController) -> void:
	var s := ctrl.action_state
	if not s.get("charging", false):
		return
	_release(ctrl, s)


func process(ctrl: OffHandController, delta: float) -> void:
	var s := ctrl.action_state
	if not s.get("charging", false):
		return
	s.held_for += delta
	if s.fuse >= 0.0:
		s.fuse -= delta
		if s.fuse <= 0.0:
			_set_charging(ctrl, s, false)
			_explode_in_hand(ctrl)
			return
	if auto_throw_at_full_charge and s.held_for >= full_charge_time:
		_release(ctrl, s)


func is_busy(ctrl: OffHandController) -> bool:
	return ctrl.action_state.get("charging", false) or ctrl.action_state.get("throwing", false)


## Golpe usado no HitData (backstab, stagger...), montado a partir dos campos acima.
func make_attack_data() -> AttackData:
	var a := AttackData.new()
	a.damage = damage
	a.knockback_force = knockback_force
	a.stagger_time = stagger_time
	a.backstab_multiplier = backstab_multiplier
	a.hitstop = hitstop
	a.tags = PackedStringArray(["thrown"])
	return a


# ---------------------------------------------------------------- interno

## Solta a carga: cancela se foi curta demais, senão arremessa com a força acumulada.
func _release(ctrl: OffHandController, s: Dictionary) -> void:
	_set_charging(ctrl, s, false)
	if s.held_for < min_charge_time:
		ctrl.melee.play_idle(0.15)   # soltou cedo: cancela (sem gastar nada)
		return
	var k := clampf((s.held_for - min_charge_time) / maxf(full_charge_time - min_charge_time, 0.001), 0.0, 1.0)
	_throw(ctrl, s, lerpf(min_speed, max_speed, k), s.fuse)


## Liga/desliga a carga e o bloqueio da recarga de estamina junto.
func _set_charging(ctrl: OffHandController, s: Dictionary, on: bool) -> void:
	s.charging = on
	var stamina: StaminaComponent = ctrl.melee.stamina if ctrl.melee != null else null
	if stamina == null:
		return
	if on and blocks_regen_while_charging:
		stamina.block_regen(ctrl)
	else:
		stamina.unblock_regen(ctrl)


func _throw(ctrl: OffHandController, s: Dictionary, speed: float, fuse: float) -> void:
	s.throwing = true
	ctrl.play(throw_animation, 0.05)
	if release_delay > 0.0:
		await ctrl.get_tree().create_timer(release_delay, false).timeout
	if not is_same(ctrl.action_state, s):
		return   # o item saiu da mão no meio do arremesso
	var model := ctrl.melee.weapon_instance()
	var origin := _hand_position(ctrl)
	var dir := (_aim_point(ctrl) - origin).normalized()   # da mão até onde a mira aponta
	var vel := dir * speed
	var thrower := ctrl.melee.owner_body
	if thrower is CharacterBody3D:
		vel += (thrower as CharacterBody3D).velocity * inherit_velocity
	if _spawn(ctrl, origin, vel, fuse) and consumes_stamina and ctrl.melee.stamina != null:
		ctrl.melee.stamina.consume_partial()
	if model != null:
		model.visible = false   # o objeto saiu da mão
	ctrl.consume_one()          # pode esvaziar a mão (o slot é limpo e a mão abaixa)
	await ctrl.get_tree().create_timer(maxf(throw_duration - release_delay, 0.0), false).timeout
	if not is_same(ctrl.action_state, s):
		return
	s.throwing = false
	if is_instance_valid(model):
		model.visible = true    # ainda tem na pilha: o próximo aparece na mão
	ctrl.melee.play_idle(0.15)


func _spawn(ctrl: OffHandController, origin: Vector3, vel: Vector3, fuse: float) -> bool:
	var scene := projectile_scene
	if scene == null and ctrl.item != null:
		scene = ctrl.item.data.get_world_scene()
	if scene == null:
		push_warning("OffHandThrowAction: '%s' não tem cena para arremessar (preencha world_scene_path do item ou projectile_scene)." % (ctrl.item.data.display_name if ctrl.item else "?"))
		return false
	var obj := scene.instantiate() as Node3D
	if obj == null:
		return false
	_world(ctrl).add_child(obj)
	obj.global_position = origin
	var proj := ThrownProjectile.new()
	proj.action = self
	proj.thrower = ctrl.melee.owner_body
	proj.hit_mask = ctrl.melee.hit_mask
	proj.damage_multiplier = ctrl.melee.outgoing_damage_multiplier
	proj.melee = ctrl.melee
	proj.fuse_left = fuse
	obj.add_child(proj)
	proj.launch(vel)
	return true


func _explode_in_hand(ctrl: OffHandController) -> void:
	var at := Node3D.new()
	_world(ctrl).add_child(at)
	at.global_position = _hand_position(ctrl)
	var proj := ThrownProjectile.new()
	proj.action = self
	proj.thrower = ctrl.melee.owner_body
	proj.hit_mask = ctrl.melee.hit_mask
	proj.damage_multiplier = ctrl.melee.outgoing_damage_multiplier
	proj.melee = ctrl.melee
	at.add_child(proj)
	proj.explode(at.global_position)
	at.queue_free()
	ctrl.consume_one()
	ctrl.melee.play_idle(0.1)


## Ponto para onde o centro da tela aponta (o que a câmera "vê" até 60 m).
func _aim_point(ctrl: OffHandController) -> Vector3:
	var cam := ctrl.melee.camera
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * 60.0
	var q := PhysicsRayQueryParameters3D.create(from, to, ctrl.melee.hit_mask)
	q.collide_with_areas = true
	q.exclude = ThrownProjectile.collect_rids(ctrl.melee.owner_body)   # ignora tudo do próprio jogador
	var res := cam.get_world_3d().direct_space_state.intersect_ray(q)
	return res.position if not res.is_empty() else to


func _hand_position(ctrl: OffHandController) -> Vector3:
	var model := ctrl.melee.weapon_instance()
	if model != null:
		return model.global_position
	return ctrl.melee.hit_origin.global_position if ctrl.melee.hit_origin else ctrl.melee.camera.global_position


func _world(ctrl: OffHandController) -> Node:
	var tree := ctrl.get_tree()
	return tree.current_scene if tree.current_scene != null else tree.root
