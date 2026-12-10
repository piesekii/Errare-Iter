@tool
class_name EnemyAttackData
extends Resource
## Um golpe de inimigo. O cérebro (BehaviorTree) só pede "ataque"; QUAL golpe sai e como ele machuca vem daqui.
## Vários golpes no EnemyData = o inimigo escolhe um sorteado entre os que servem para a distância atual.

@export var id: StringName = &"attack"
@export_group("Animação")
## Nome da animação no AnimationPlayer do inimigo. Vazio ou inexistente: o golpe ainda funciona (usa fallback_duration).
@export var animation: StringName = &""
@export var animation_speed: float = 1.0
## Duração total do golpe em segundos. 0 = duração da animação (ou fallback_duration se não houver).
@export var duration: float = 0.0
@export var fallback_duration: float = 0.8

@export_group("Janela de dano (segundos DA ANIMAÇÃO)")
@export var hit_start: float = 0.3
@export var hit_end: float = 0.5
## Até quando o inimigo continua virando para o alvo durante o golpe (0 = trava a mira ao começar).
@export var track_until: float = 0.2
## Velocidade máxima de giro enquanto rastreia o alvo (até track_until). -1 = EnemyData.turn_speed_deg.
## Golpes pesados com valor baixo deixam o player contornar o inimigo.
@export var turn_speed_deg: float = -1.0

@export_group("Arma (WeaponHitbox)")
## Quais WeaponHitbox este golpe usa, pelo campo "group" delas (ex.: "espada", "pe_direito").
## Vazio = todas as WeaponHitbox do inimigo.
@export var hitbox_groups: Array[StringName] = []

@export_group("Alcance do acerto")
## Distância à frente do inimigo onde fica o centro do acerto.
@export var reach: float = 1.2
@export var radius: float = 0.8
## Altura do centro do acerto (do chão).
@export var height: float = 1.0
## O que o golpe consegue acertar. Padrão: camada 1 (onde fica o Player).
@export_flags_3d_physics var hit_mask: int = 1

@export_group("Dano")
@export var damage: float = 10.0
@export var knockback_force: float = 4.0
@export var launch_force: float = 0.0
@export var stagger_time: float = 0.4

@export_group("Direção")
## Direção do golpe (telegrafada pela própria animação). Usada pelo escudo/feedback do player.
@export var direction: AttackData.Direction = AttackData.Direction.ANY

@export_group("Recoil (parede)")
## A arma bater numa parede durante a janela de dano cancela o golpe e atordoa o inimigo.
@export var recoil_on_wall: bool = true
@export var recoil_stun_time: float = 0.8

@export_group("Interrupção")
## Depois de começar, o golpe vai até o fim mesmo se o inimigo for acertado: ele não cambaleia
## nem toca a animação de dano (o dano em si continua valendo).
@export var uninterruptible: bool = true
## Enquanto este golpe acontece, o inimigo não é empurrado pelos acertos ("hyper armor").
## Desligado = é empurrado, mas (com uninterruptible) o golpe continua.
@export var hyper_armor: bool = true
## Pode ser aparado por um escudo com parry (interrompe o golpe mesmo com as opções acima).
@export var parryable: bool = true

@export_group("Quando o cérebro pode usar")
## Distância (até o alvo) mínima e máxima em que este golpe é uma opção.
@export var min_range: float = 0.0
@export var max_range: float = 2.2
## Segundos até poder repetir ESTE golpe.
@export var cooldown: float = 1.5
## Peso no sorteio entre golpes possíveis.
@export var weight: float = 1.0

var _attack_data: AttackData

## AttackData equivalente (o HitReceiver/HitData esperam esse formato). Criado uma vez só.
# Listas do editor (preenchidas pelo EnemyData dono); não são salvas.
var editor_anims := PackedStringArray()
var editor_groups := PackedStringArray()


func _validate_property(property: Dictionary) -> void:
	if not Engine.is_editor_hint():
		return
	match property.name:
		&"animation":
			var names := editor_anims if not editor_anims.is_empty() else EnemyAnimList.last_anims
			EnemyAnimList.make_dropdown(property, names, animation)
		&"hitbox_groups":
			var groups := editor_groups if not editor_groups.is_empty() else EnemyAnimList.last_groups
			EnemyAnimList.make_array_dropdown(property, groups)


func to_attack_data() -> AttackData:
	if _attack_data == null:
		_attack_data = AttackData.new()
		_attack_data.animation = animation
		_attack_data.damage = damage
		_attack_data.knockback_force = knockback_force
		_attack_data.launch_force = launch_force
		_attack_data.stagger_time = stagger_time
		_attack_data.hit_radius = radius
		_attack_data.backstab_multiplier = 1.0   # bônus de costas é mecânica do jogador, não do inimigo
		_attack_data.direction = direction
	return _attack_data
