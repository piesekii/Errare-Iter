class_name MeleeFeedback
extends Node
## Som e tremor de câmera do combate. Só OUVE o MeleeController (não muda a lógica do golpe).
##
## Sons (cinco tipos: acerto, acerto forte, swing, carga, soltar):
##   cada tipo é uma LISTA sorteada (sem repetir o anterior) e o pitch varia a cada vez.
##   Prioridade: AttackData (seção "Sons deste golpe") > WeaponData ("Sons da arma") > padrão deste node.
## Tremor: a cada acerto; mais forte quanto maior o `power` do golpe carregado.
##
## Como usar: filho do Player. Aponte `melee` para o MeleeController.

enum Kind { HIT, HEAVY_HIT, SWING, CHARGE, RELEASE }
const PROP := {
	Kind.HIT: &"hit_sounds", Kind.HEAVY_HIT: &"heavy_hit_sounds", Kind.SWING: &"swing_sounds",
	Kind.CHARGE: &"charge_sounds", Kind.RELEASE: &"release_sounds",
}

@export var melee: MeleeController
## Quem treme a câmera: este node ou algum PAI dele precisa ter `add_camera_shake(amount: float)`
## (o Player tem). Vazio = o owner_body do controller.
@export var shake_target: Node

@export_group("Sons padrão (quando nem o golpe nem a arma definem)")
@export var hit_sounds: Array[AudioStream] = []
@export var heavy_hit_sounds: Array[AudioStream] = []
@export var swing_sounds: Array[AudioStream] = []
@export var charge_sounds: Array[AudioStream] = []
@export var release_sounds: Array[AudioStream] = []

@export_group("Acerto")
## A partir de que `power` o golpe conta como carregado (1.0 = normal).
@export var heavy_power_threshold: float = 1.3
@export var hit_volume_db: float = -4.0
## DB somados no máximo da força do golpe (power 2.0 ou mais).
@export var heavy_volume_boost_db: float = 4.0
## Variação aleatória de pitch (±). 0.12 = de 0.88 a 1.12.
@export_range(0.0, 0.5) var pitch_variation: float = 0.12
## Golpe forte soa mais grave: pitch dividido por power^este valor.
@export_range(0.0, 1.0) var heavy_pitch_drop: float = 0.35
## Acertou algo que não reage (parede): volume reduzido em dB.
@export var non_reactive_db: float = -6.0

@export_group("Swing e soltar")
@export var swing_volume_db: float = -8.0
@export var release_volume_db: float = -3.0

@export_group("Carregando o golpe forte")
@export var charge_volume_min_db: float = -22.0
@export var charge_volume_max_db: float = -5.0
@export var charge_pitch_min: float = 0.7
@export var charge_pitch_max: float = 1.5

@export_group("Tremor de câmera")
## Trauma (0..1) de um golpe normal. O tremor do Player é quadrático: valores abaixo de ~0.3 mal aparecem.
@export_range(0.0, 1.0) var shake_normal: float = 0.4
## Trauma multiplicado pelo power: golpe carregado treme mais (limitado a 1.0).
@export var shake_power_scale: float = 1.0
## Parede: fração do tremor.
@export_range(0.0, 1.0) var shake_non_reactive: float = 0.5

const POOL_SIZE := 6
var _pool: Array[AudioStreamPlayer] = []
var _pool_next := 0
var _charge_player: AudioStreamPlayer
var _charge_attack: AttackData
var _last_index: Dictionary = {}   # lista -> último índice sorteado
var _shaker: Node


func _ready() -> void:
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_charge_player = AudioStreamPlayer.new()
	add_child(_charge_player)
	if melee != null:
		melee.hit_landed.connect(_on_hit)
		melee.attack_started.connect(_on_attack_started)
		melee.charge_started.connect(_on_charge_started)
		melee.charge_ended.connect(_on_charge_ended)
		if shake_target == null:
			shake_target = melee.owner_body
	_shaker = _find_shaker(shake_target)
	if _shaker == null:
		push_warning("MeleeFeedback: nenhum node com add_camera_shake() em 'shake_target' ou nos pais dele; a câmera não vai tremer.")


func _process(_delta: float) -> void:
	if melee == null or not _charge_player.playing:
		return
	var k := melee.charge_level()
	_charge_player.pitch_scale = lerpf(charge_pitch_min, charge_pitch_max, k)
	_charge_player.volume_db = lerpf(charge_volume_min_db, charge_volume_max_db, k)


# ---------------------------------------------------------------- sons

## Lista do tipo pedido: golpe > arma > padrão (a primeira que não estiver vazia).
func sounds_for(kind: Kind, attack: AttackData) -> Array:
	var prop: StringName = PROP[kind]
	if attack != null:
		var a: Array = attack.get(prop)
		if not a.is_empty():
			return a
	if melee != null and melee.weapon != null:
		var w: Array = melee.weapon.get(prop)
		if not w.is_empty():
			return w
	return get(prop)


func _on_hit(hit: HitData) -> void:
	var heavy := hit.power >= heavy_power_threshold
	var list: Array = []
	if heavy:
		list = sounds_for(Kind.HEAVY_HIT, hit.attack)
	if list.is_empty():
		list = sounds_for(Kind.HIT, hit.attack)
	var strength := clampf(inverse_lerp(1.0, 2.0, hit.power), 0.0, 1.0)
	_play(list, hit_volume_db + heavy_volume_boost_db * strength + (0.0 if hit.reactive else non_reactive_db),
			1.0 / pow(maxf(hit.power, 1.0), heavy_pitch_drop))
	_shake(hit)


func _on_attack_started(attack: AttackData) -> void:
	_play(sounds_for(Kind.SWING, attack), swing_volume_db)


## Toca um som sorteado (sem repetir o anterior) com pitch variando.
func _play(list: Array, volume_db: float, pitch_mul: float = 1.0) -> void:
	var stream := _pick(list)
	if stream == null:
		return
	var p := _pool[_pool_next]
	_pool_next = (_pool_next + 1) % POOL_SIZE
	p.stream = stream
	p.pitch_scale = randf_range(1.0 - pitch_variation, 1.0 + pitch_variation) * pitch_mul
	p.volume_db = volume_db
	p.play()


func _pick(list: Array) -> AudioStream:
	if list.is_empty():
		return null
	var key := list.hash()
	var i := randi() % list.size()
	if list.size() > 1 and i == int(_last_index.get(key, -1)):
		i = (i + 1 + randi() % (list.size() - 1)) % list.size()
	_last_index[key] = i
	return list[i] as AudioStream


# ---------------------------------------------------------------- tremor

func _shake(hit: HitData) -> void:
	if _shaker == null:
		return
	var amount := shake_normal * (1.0 + (hit.power - 1.0) * shake_power_scale)
	if not hit.reactive:
		amount *= shake_non_reactive
	_shaker.add_camera_shake(clampf(amount, 0.0, 1.0))


## Sobe pela árvore até achar quem sabe tremer a câmera (ex.: apontou a Camera3D, o Player é o pai).
func _find_shaker(from: Node) -> Node:
	var n := from
	while n != null:
		if n.has_method("add_camera_shake"):
			return n
		n = n.get_parent()
	return null


# ---------------------------------------------------------------- carga

func _on_charge_started(attack: AttackData) -> void:
	_charge_attack = attack
	var s := _pick(sounds_for(Kind.CHARGE, attack))
	if s == null:
		return
	# Loop sem precisar mexer na importação do .wav.
	if s is AudioStreamWAV and s.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		s = s.duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		var bytes_per_sample := 2 if s.format == AudioStreamWAV.FORMAT_16_BITS else 1
		s.loop_end = s.data.size() / (bytes_per_sample * (2 if s.stereo else 1))
	_charge_player.stream = s
	_charge_player.pitch_scale = charge_pitch_min
	_charge_player.volume_db = charge_volume_min_db
	_charge_player.play()


func _on_charge_ended(power: float) -> void:
	_charge_player.stop()
	if power > 1.0:   # saiu como golpe carregado (toque/cancelar vêm com 0)
		_play(sounds_for(Kind.RELEASE, _charge_attack), release_volume_db)
	_charge_attack = null
