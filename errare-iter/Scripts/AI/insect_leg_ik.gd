@tool
class_name InsectLegIK
extends SkeletonModifier3D
## IK + passada procedural para pernas de inseto (3 ossos: Base -> Meio -> Ponta).
##  - Base: gira em torno do "cima" para mirar o pé (mantém a inclinação da animação).
##  - Meio + Ponta: IK de 2 ossos com o joelho para cima.
##  - Pés plantados no chão (raycast); dão um passo em arco quando o corpo se afasta demais.
##  - Passada em tripé: um grupo só levanta quando o outro está todo no chão.
## Filho do Skeleton3D (precisa de "Editable Children"). Roda DEPOIS do AnimationPlayer.
## No editor mostra a pose com os pés no lugar de descanso (para ajustar tip_length).

@export_group("Ossos")
@export var base_prefix := "BasePerna":
	set(v): base_prefix = v; _dirty = true
@export var middle_prefix := "MeioPerna":
	set(v): middle_prefix = v; _dirty = true
@export var tip_prefix := "PontaPerna":
	set(v): tip_prefix = v; _dirty = true
## Sufixo de cada perna (osso = prefixo + sufixo).
@export var legs := PackedStringArray(["Fronte_L", "Meio_R", "Atras_L", "Fronte_R", "Meio_L", "Atras_R"]):
	set(v): legs = v; _dirty = true
## Pernas que andam juntas (tripé). As que não estão aqui formam o outro grupo.
@export var group_a := PackedStringArray(["Fronte_L", "Meio_R", "Atras_L"]):
	set(v): group_a = v; _dirty = true
## Comprimento do osso Ponta (unidades do ESQUELETO). Ele não tem osso filho, então o Godot
## não sabe onde fica a ponta: ajuste no editor até a ponta da perna encostar no chão.
@export var tip_length := 1.2:
	set(v): tip_length = v; _dirty = true

@export_group("Passada")
## Distância (metros) entre o pé e o lugar de descanso que dispara um passo.
@export var step_distance := 0.25
## Duração de um passo (segundos).
@export var step_time := 0.15
## Altura do arco do passo (metros).
@export var step_height := 0.12
## Quanto o passo antecipa o movimento (1 = onde o corpo estará ao fim do passo).
@export var step_lead := 1.5
## Acima disso (× step_distance) a perna dá o passo mesmo fora da vez (ex.: virada rápida).
@export var force_step_ratio := 3.0

@export_group("Chão")
@export_flags_3d_physics var ground_mask := 1
## Raycast que procura o chão: começa ray_up acima e vai até ray_down abaixo do lugar de descanso (metros).
@export var ray_up := 0.6
@export var ray_down := 1.2


class Leg:
	var name := ""
	var base := -1
	var mid := -1
	var tip := -1
	var group := 0
	var len_mid := 0.0
	var home := Vector3.ZERO      # lugar de descanso da ponta (espaço do esqueleto)
	var foot := Vector3.ZERO      # onde a ponta está (mundo)
	var step_from := Vector3.ZERO
	var step_t := -1.0            # < 0 = plantado


var _legs: Array[Leg] = []
var _dirty := true
var _exclude: Array[RID] = []
var _prev_pos := Vector3.ZERO
var _velocity := Vector3.ZERO


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	if _dirty:
		_setup(skel)
	if _legs.is_empty():
		return

	var xf := skel.global_transform
	var up := xf.basis.y.normalized()
	_update_velocity(xf.origin, delta)

	for leg in _legs:
		if Engine.is_editor_hint():
			leg.foot = _ground(xf * leg.home, up)   # editor: só a pose de descanso
		else:
			_update_step(leg, xf, up, delta)

	var inv := xf.affine_inverse()
	for leg in _legs:
		_solve(skel, leg, inv * leg.foot)


# ---------------------------------------------------------------- preparo

func _setup(skel: Skeleton3D) -> void:
	_dirty = false
	_legs.clear()
	for suffix in legs:
		var leg := Leg.new()
		leg.name = suffix
		leg.base = skel.find_bone(base_prefix + suffix)
		leg.mid = skel.find_bone(middle_prefix + suffix)
		leg.tip = skel.find_bone(tip_prefix + suffix)
		if leg.base < 0 or leg.mid < 0 or leg.tip < 0:
			push_warning("InsectLegIK: perna '%s' sem os 3 ossos (%s/%s/%s)." % [suffix, base_prefix + suffix, middle_prefix + suffix, tip_prefix + suffix])
			continue
		var mid_rest := skel.get_bone_global_rest(leg.mid)
		var tip_rest := skel.get_bone_global_rest(leg.tip)
		leg.len_mid = mid_rest.origin.distance_to(tip_rest.origin)
		leg.home = tip_rest.origin + tip_rest.basis.y.normalized() * tip_length
		leg.group = 0 if group_a.has(suffix) else 1
		_legs.append(leg)

	# Não deixar o raycast acertar o próprio corpo.
	_exclude.clear()
	var n: Node = skel
	while n != null:
		if n is CollisionObject3D:
			_exclude.append(n.get_rid())
			break
		n = n.get_parent()

	var xf := skel.global_transform
	var up := xf.basis.y.normalized()
	_prev_pos = xf.origin
	_velocity = Vector3.ZERO
	for leg in _legs:
		leg.foot = _ground(xf * leg.home, up)
		leg.step_t = -1.0


# ---------------------------------------------------------------- passada

func _update_velocity(pos: Vector3, delta: float) -> void:
	if delta <= 0.0:
		return
	var v := (pos - _prev_pos) / delta
	_prev_pos = pos
	_velocity = _velocity.lerp(v, 1.0 - exp(-10.0 * delta))


func _update_step(leg: Leg, xf: Transform3D, up: Vector3, delta: float) -> void:
	var home := _ground(xf * leg.home, up)

	if leg.step_t >= 0.0:
		# Em passo: o destino é recalculado todo frame (acompanha curvas e mudanças de velocidade).
		var to := _ground(xf * leg.home + _velocity * step_time * step_lead, up)
		leg.step_t += delta / maxf(step_time, 0.01)
		var t := minf(leg.step_t, 1.0)
		leg.foot = leg.step_from.lerp(to, smoothstep(0.0, 1.0, t)) + up * sin(t * PI) * step_height
		if leg.step_t >= 1.0:
			leg.step_t = -1.0
			leg.foot = to
		return

	var dist := leg.foot.distance_to(home)
	if dist > step_distance and (_other_group_planted(leg) or dist > step_distance * force_step_ratio):
		leg.step_from = leg.foot
		leg.step_t = 0.0


func _other_group_planted(leg: Leg) -> bool:
	for o in _legs:
		if o.group != leg.group and o.step_t >= 0.0:
			return false
	return true


func _ground(p: Vector3, up: Vector3) -> Vector3:
	if not is_inside_tree():
		return p
	var q := PhysicsRayQueryParameters3D.create(p + up * ray_up, p - up * ray_down, ground_mask, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else p


# ---------------------------------------------------------------- IK

## target: ponta do pé, no espaço do esqueleto. Ossos apontam para +Y (padrão do glTF/Blender).
func _solve(skel: Skeleton3D, leg: Leg, target: Vector3) -> void:
	var up := Vector3.UP  # "cima" do esqueleto

	# 1) Base: yaw em direção ao pé, mantendo a inclinação que veio da animação.
	var gb := skel.get_bone_global_pose(leg.base)
	var cur := gb.basis.y
	var cur_flat := cur - up * cur.dot(up)
	var to_flat := (target - gb.origin) - up * (target - gb.origin).dot(up)
	if cur_flat.length_squared() > 1e-6 and to_flat.length_squared() > 1e-6:
		gb.basis = Basis(up, cur_flat.signed_angle_to(to_flat, up)) * gb.basis
		skel.set_bone_global_pose(leg.base, gb)

	# 2) Meio + Ponta: dois ossos a partir do fim da Base, joelho para cima.
	var e := skel.get_bone_global_pose(leg.mid).origin
	var to_target := target - e
	if to_target.length_squared() < 1e-8:
		return
	var a := leg.len_mid
	var b := tip_length
	var dist := clampf(to_target.length(), absf(a - b) + 0.001, a + b - 0.001)
	var axis := to_target.normalized()
	var pole := up - axis * up.dot(axis)
	if pole.length_squared() < 1e-6:
		pole = Vector3.FORWARD - axis * Vector3.FORWARD.dot(axis)   # pé bem embaixo do joelho
	pole = pole.normalized()
	var cos_a := clampf((a * a + dist * dist - b * b) / (2.0 * a * dist), -1.0, 1.0)
	var knee := e + axis * (a * cos_a) + pole * (a * sqrt(1.0 - cos_a * cos_a))

	_aim(skel, leg.mid, knee)
	_aim(skel, leg.tip, e + axis * dist)


## Gira o osso (rotação mínima) para o eixo +Y apontar para `point`. Preserva o "twist".
func _aim(skel: Skeleton3D, bone: int, point: Vector3) -> void:
	var g := skel.get_bone_global_pose(bone)
	var want := point - g.origin
	if want.length_squared() < 1e-8:
		return
	var cur := g.basis.y.normalized()
	want = want.normalized()
	if cur.dot(want) > 0.99999:
		return
	g.basis = Basis(Quaternion(cur, want)) * g.basis
	skel.set_bone_global_pose(bone, g)
