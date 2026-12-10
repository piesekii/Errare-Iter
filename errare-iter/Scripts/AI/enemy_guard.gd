@tool
class_name EnemyGuard
extends Node
## Guarda direcional do inimigo. Filho do Enemy.
## Quando o player começa um golpe, o inimigo LÊ a direção depois de `reaction_time` e ergue a guarda
## naquele lado. Golpe que chega antes da leitura (accel!) ou de outra direção passa.
## Bloquear gasta estamina de guarda; golpe carregado gasta mais. Sem estamina: guarda quebra e o
## inimigo fica atordoado (StunFX), abrindo para riposte. O empurrão do escudo também drena a guarda.
## A arma do player ricocheteia ao ser bloqueada (sem atordoar o player).

@export var enabled := true
## Tempo até o inimigo perceber a direção do golpe (s). Elites: menor.
@export var reaction_time: float = 0.25
## Variação aleatória do tempo de reação (±).
@export var reaction_jitter: float = 0.08
## Chance de reagir a cada golpe lido (0..1).
@export_range(0.0, 1.0) var block_chance: float = 0.8
## Por quanto tempo segura a guarda depois de erguer (s).
@export var guard_hold_time: float = 0.9
## Ângulo frontal que a guarda cobre (graus).
@export var guard_angle: float = 140.0

@export_group("Estamina da guarda")
@export var guard_stamina: float = 60.0
@export var stamina_regen: float = 15.0
## Estamina gasta por ponto de dano bloqueado.
@export var stamina_per_damage: float = 1.0
## Golpe carregado (power >= 1.3) gasta este múltiplo.
@export var heavy_multiplier: float = 2.0
## Estamina tirada por um empurrão do escudo do player.
@export var shove_damage: float = 40.0
## Atordoado ao quebrar a guarda (s).
@export var guard_break_stun: float = 1.5
## Fração do dano que passa mesmo bloqueando.
@export_range(0.0, 1.0) var chip_damage: float = 0.0

@export_group("Animações (opcional)")
## Pose de guarda por direção. Vazio = sem animação (só a lógica).
@export var anim_guard_left: StringName = &""
@export var anim_guard_right: StringName = &""
@export var anim_guard_overhead: StringName = &""
@export var anim_guard_underhand: StringName = &""
@export var anim_guard_stab: StringName = &""
@export var anim_block_impact: StringName = &""

@export_group("Textos")
@export var text_blocked := "%s bloqueou"
@export var text_guard_broken := "Guarda de %s quebrou"

signal guard_raised(direction: int)
signal blocked(hit: HitData)
signal guard_broken

var guard_dir: int = -1          # -1 = sem guarda
var stamina := 0.0
var _hold := 0.0
var _pending_dir := -1
var _pending_t := 0.0
var _enemy: Enemy
var _player_melee: MeleeController


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	stamina = guard_stamina
	_enemy = get_parent() as Enemy
	var receiver := HitReceiver.find_for(get_parent())
	if receiver:
		receiver.add_guard(_guard)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not enabled or _enemy == null or _enemy.is_dead:
		return
	_connect_player()
	stamina = minf(stamina + stamina_regen * delta, guard_stamina)
	if _pending_dir != -1:
		_pending_t -= delta
		if _pending_t <= 0.0:
			_raise(_pending_dir)
			_pending_dir = -1
	if guard_dir != -1:
		_hold -= delta
		if _hold <= 0.0 or not _can_guard():
			guard_dir = -1


## Editor: animações de guarda viram lista, lida dos AnimationPlayer do inimigo pai.
func _validate_property(property: Dictionary) -> void:
	if not Engine.is_editor_hint() or not String(property.name).begins_with("anim_"):
		return
	var names := PackedStringArray()
	var p := get_parent()
	if p != null:
		for ap in p.find_children("*", "AnimationPlayer", true, false):
			for a in EnemyAnimList.anims_of_player(ap):
				if not names.has(a):
					names.append(a)
	EnemyAnimList.make_dropdown(property, names, get(property.name))


func _connect_player() -> void:
	if _player_melee != null and is_instance_valid(_player_melee):
		return
	var p := GlobalPlayerVariables.player as Player
	if p and p.get("_melee"):
		_player_melee = p._melee
		_player_melee.attack_started.connect(_on_player_attack)


func _can_guard() -> bool:
	return _enemy != null and not _enemy.is_dead and not _enemy.is_staggered() and not _enemy.is_attacking()


## Player começou um golpe: se estiver perto e na frente, lê a direção depois do tempo de reação.
func _on_player_attack(attack: AttackData) -> void:
	if not enabled or not _can_guard() or randf() > block_chance:
		return
	var p := GlobalPlayerVariables.player as Node3D
	if p == null or p.global_position.distance_to(_enemy.global_position) > 6.0:
		return
	_pending_dir = attack.direction
	_pending_t = maxf(reaction_time + randf_range(-reaction_jitter, reaction_jitter), 0.0)


func _raise(dir: int) -> void:
	if not _can_guard():
		return
	guard_dir = dir
	_hold = guard_hold_time
	var anim := _anim_for(dir)
	if anim != &"" and _enemy.animation_player and _enemy.animation_player.has_animation(anim):
		_enemy.animation_player.play(anim, 0.08)
	guard_raised.emit(dir)


func _anim_for(dir: int) -> StringName:
	match dir:
		AttackData.Direction.LEFT: return anim_guard_left
		AttackData.Direction.RIGHT: return anim_guard_right
		AttackData.Direction.OVERHEAD: return anim_guard_overhead
		AttackData.Direction.UNDERHAND: return anim_guard_underhand
		AttackData.Direction.STAB: return anim_guard_stab
	return anim_guard_stab


## Defesa registrada no HitReceiver do inimigo.
func _guard(hit: HitData) -> void:
	if not enabled or guard_dir == -1 or not _can_guard() or hit.attack == null:
		return
	if not (hit.attacker is Player):
		return
	# mesma direção (golpe sem direção é bloqueado por qualquer guarda)
	if hit.attack.direction != AttackData.Direction.ANY and hit.attack.direction != guard_dir:
		return
	var to_attacker := (hit.attacker.global_position - _enemy.global_position)
	to_attacker.y = 0.0
	var fwd := -_enemy.global_basis.z
	fwd.y = 0.0
	if to_attacker.length_squared() > 0.0001 and rad_to_deg(fwd.angle_to(to_attacker)) > guard_angle * 0.5:
		return   # veio de lado/costas
	var cost := hit.damage * stamina_per_damage * (heavy_multiplier if hit.power >= 1.3 else 1.0)
	stamina -= cost
	if stamina <= 0.0:
		_break_guard(hit)
		return
	hit.blocked_damage = hit.damage * (1.0 - chip_damage)
	hit.damage *= chip_damage
	hit.blocked = true
	hit.deflected = true          # a arma do player volta
	hit.stagger_time = 0.0
	hit.knockback *= 0.3
	_hold = guard_hold_time
	StunFX.impact(self, hit.point, hit.normal)
	if anim_block_impact != &"" and _enemy.animation_player and _enemy.animation_player.has_animation(anim_block_impact):
		_enemy.animation_player.play(anim_block_impact, 0.05)
	_log(text_blocked, &"blocked")
	blocked.emit(hit)


func _break_guard(hit: HitData) -> void:
	stamina = 0.0
	guard_dir = -1
	hit.guard_broken = true
	hit.stagger_time = 0.0
	StunFX.impact(self, hit.point, hit.normal)
	_enemy.stun.call_deferred(guard_break_stun)   # depois do golpe, para o riposte valer no próximo
	_log(text_guard_broken, &"guard_broken")
	guard_broken.emit()


## Empurrão do escudo do player: drena a guarda.
func shoved() -> void:
	if not enabled or _enemy == null or _enemy.is_dead:
		return
	stamina -= shove_damage
	if stamina <= 0.0:
		stamina = 0.0
		guard_dir = -1
		_enemy.stun(guard_break_stun)
		_log(text_guard_broken, &"guard_broken")
		guard_broken.emit()


func _log(text: String, category: StringName) -> void:
	if text == "" or GlobalInventory.inventory == null:
		return
	var who := _enemy.data.get_display_name() if _enemy and _enemy.data else "Inimigo"
	GlobalInventory.inventory.notify(text % who if text.contains("%s") else text, "", 0.0, category)
