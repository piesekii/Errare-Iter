@tool
class_name AttackData extends Resource
## Um golpe individual. Um combo é uma lista de AttackData dentro da WeaponData.
## Use UM AttackData por arma (para reaproveitar, clique em "Make Unique"): o tipo da arma vem do WeaponData dono.

## Direção do golpe escolhida pelo mouse (estilo Mordhau/Chivalry). Ex.: LEFT = começa na esquerda e vai
## para a direita (mova o mouse para a esquerda e clique). STAB = clicar sem mover o mouse.
## ANY = sem direção (combo antigo, na ordem da lista).
enum Direction { ANY, LEFT, RIGHT, OVERHEAD, UNDERHAND, STAB }

@export_group("Direção (mouse)")
## Direção que escolhe este golpe. Se a arma tiver golpes com direção, cada clique sorteia um golpe da
## direção apontada pelo mouse; a retícula mostra um tracinho para cada direção disponível.
@export var direction: Direction = Direction.ANY
## Limite de giro da câmera do começo do golpe até o fim do dano (graus/s). Dá para acelerar ou
## atrasar o golpe girando o mouse, sem girar instantaneamente. 0 = sem limite.
@export var turn_cap_deg: float = 10.0

@export_group("Animação")
## Tipo da arma dona deste golpe. Preenchido pelo WeaponData (somente leitura):
## é ele que filtra a lista de animações abaixo.
@export var weapon_type: String = WeaponAnimCatalog.ALL:
	set(value):
		weapon_type = value
		notify_property_list_changed()
## Animação da mão (dropdown filtrado pelo tipo da arma; veja WeaponAnimCatalog).
@export var animation: StringName = &""
@export var speed: float = 1.0
## Mistura com a animação anterior ao começar este golpe (segundos reais). Evita o "corte seco"
## entre golpes do combo. Deixe menor que o tempo até o hit_start, senão o golpe acerta antes
## da pose chegar (o WeaponData avisa).
@export_range(0.0, 0.5, 0.01, "suffix:s") var blend_in: float = 0.12
## Mistura de volta para o idle quando o combo termina neste golpe (segundos reais).
@export_range(0.0, 1.0, 0.01, "suffix:s") var blend_out: float = 0.2

@export_group("Timing (segundos da ANIMAÇÃO, não afetados por speed)")
## Quando a hitbox liga / desliga.
@export var hit_start: float = 0.15
@export var hit_end: float = 0.30
## Janela em que um input bufferizado dispara o próximo golpe do combo.
@export var chain_open: float = 0.25
@export var chain_close: float = 0.60

@export_group("Dano e força")
@export var hit_radius: float = 0.25
@export var damage: float = 10.0
@export var knockback_force: float = 6.0
## Componente vertical (uppercut > 0, golpe de cima pra baixo < 0).
@export var launch_force: float = 0.0
@export var stagger_time: float = 0.4

@export_group("Recoil (parede)")
## Bater numa parede/cenário durante a janela de dano faz a arma voltar e atordoa quem atacou.
@export var recoil_on_wall: bool = true
## Tempo atordoado depois de bater na parede (segundos).
@export var recoil_stun_time: float = 0.8

@export_group("Ângulo do golpe")
## Direção do golpe no espaço da CÂMERA: +X direita, +Y cima, -Z frente.
## Jab reto = (0,0,-1) | gancho direito→esquerda = (-1,0,-0.3) | uppercut = (0,1,-0.5)
## Com `direction` definida e este valor no padrão (0,0,-1), usa o vetor da direção automaticamente.
@export var swing_direction: Vector3 = Vector3(0, 0, -1)
## 0 = usa só swing_direction, 1 = usa só o movimento real da mão.
@export_range(0.0, 1.0) var motion_influence: float = 1.0
## Multiplicador quando o golpe pega de raspão (ângulo ruim na superfície).
@export_range(0.0, 1.0) var glancing_multiplier: float = 0.4
@export var backstab_multiplier: float = 1.5

@export_group("Golpe carregado (segurar o botão)")
## Quanto o golpe fica MAIS forte com a carga completa: 1.0 = +100% de dano e empurrão.
## Soltar antes dá só parte: de 10% do extra (carga mínima) até 100% (barra toda consumida).
@export var heavy_extra: float = .5
## Segundos segurando para consumir UMA barra de estamina inteira (= carga completa). Maior = precisa segurar mais.
@export var charge_time: float = 1.5
## Tremor da arma enquanto carrega: metros e graus, no máximo da carga.
@export var tremble_position: float = 0.002
@export var tremble_rotation_deg: float = 1.0

@export_group("Feedback")
@export var hitstop: float = 0.06            # segundos reais
@export var camera_kick: Vector2 = Vector2(0.8, 1.2) # graus (pitch, yaw)
@export var tags: PackedStringArray = []     # "blunt", "slash", "heavy"... p/ som e partículas


@export_group("Sons deste golpe (opcional)")
## Regra de prioridade de cada lista: o golpe (AttackData) > a arma (WeaponData) > o padrão do MeleeFeedback.
## Lista vazia = passa para o próximo nível. Um som é sorteado por vez (sem repetir o anterior) com pitch variando.
## Preencha só o que quiser diferente da arma. Vazio = usa o da WeaponData.
@export var hit_sounds: Array[AudioStream] = []
@export var heavy_hit_sounds: Array[AudioStream] = []
@export var swing_sounds: Array[AudioStream] = []
@export var charge_sounds: Array[AudioStream] = []
@export var release_sounds: Array[AudioStream] = []


func _validate_property(property: Dictionary) -> void:
	var pname := String(property.name)
	if pname == "weapon_type":
		property.usage |= PROPERTY_USAGE_READ_ONLY   # quem manda é o WeaponData
	elif pname == "animation" and WeaponAnimCatalog.active():
		WeaponAnimCatalog.apply_enum(property, weapon_type, animation)


## Direção do golpe no espaço da câmera, considerando `direction` (veja swing_direction).
func get_swing_direction() -> Vector3:
	if swing_direction != Vector3(0, 0, -1):
		return swing_direction
	match direction:
		Direction.LEFT: return Vector3(1, 0, -0.3)        # da esquerda para a direita
		Direction.RIGHT: return Vector3(-1, 0, -0.3)
		Direction.OVERHEAD: return Vector3(0, -1, -0.3)   # de cima para baixo
		Direction.UNDERHAND: return Vector3(0, 1, -0.3)
	return swing_direction
