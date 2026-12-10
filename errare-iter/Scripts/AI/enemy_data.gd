class_name EnemyData
extends Resource
## Os NÚMEROS de um inimigo. O mesmo cérebro (BehaviorTree) serve para vários inimigos: o que muda é este .tres.
## Ex.: "Soldado" e "Covarde" podem usar a mesma árvore de combate e se comportar diferente só com estes valores.

@export var id: StringName = &"enemy"
## Nome mostrado ao jogador (histórico de ações). Vazio = o id.
@export var display_name: String = ""

@export_group("Movimento")
@export var walk_speed: float = 1.8
@export var run_speed: float = 4.2
## Velocidade de quem anda desconfiado/devagar (investigar, manter distância).
@export var cautious_speed: float = 1.2
@export var acceleration: float = 14.0
## Velocidade MÁXIMA de giro (graus por segundo).
@export var turn_speed_deg: float = 300.0
## Aceleração do giro (graus por segundo²): quanto menor, mais "pesado" para começar e parar de virar.
## 0 = sem aceleração (gira sempre na velocidade máxima, como antes).
@export var turn_acceleration_deg: float = 720.0
@export var gravity: float = 20.0
@export var knockback_friction: float = 14.0

@export_group("Combate")
@export var attacks: Array[EnemyAttackData] = []
## Distância em que ele para de se aproximar do alvo (deve ser menor que o max_range dos golpes).
@export var engage_distance: float = 1.4
@export var damage_multiplier: float = 1.0
## Multiplica o tempo de stagger recebido (0 = imune, 2 = dobro).
@export var stagger_multiplier: float = 1.0

@export_group("Medo e distância")
## Abaixo desta fração de vida ele foge.
@export_range(0.0, 1.0) var flee_health_ratio: float = 0.25
## Para de fugir ao chegar a esta distância do perigo.
@export var flee_safe_distance: float = 9.0
@export var keep_distance_min: float = 4.0
@export var keep_distance_max: float = 6.5

@export_group("Patrulha")
## Raio em volta do ponto inicial onde ele escolhe para onde andar.
@export var patrol_radius: float = 8.0
@export var idle_time_min: float = 1.5
@export var idle_time_max: float = 3.5

@export_group("Animações")
@export var anim_idle: StringName = &"Idle"
@export var anim_walk: StringName = &"Walk"
@export var anim_run: StringName = &"Run"
@export var anim_hit: StringName = &"Hit"
## Golpe aparado pelo escudo do jogador. Vazio = usa anim_hit.
@export var anim_parried: StringName = &""
## Atordoado (parry, recoil na parede...). Vazio = usa anim_parried, depois anim_hit.
@export var anim_stunned: StringName = &""
## Altura das estrelinhas de atordoado acima da origem do inimigo.
@export var stun_stars_height: float = 1.8
@export var anim_death: StringName = &"Death"
@export var anim_look_around: StringName = &""

@export_group("Sons")
## Sorteado a cada golpe que o inimigo leva (incluindo o que mata). Sai do corpo dele (som 3D),
## junto com o impacto da arma. Não repete o último sorteado.
@export var hurt_sounds: Array[AudioStream] = []
@export var hurt_volume_db: float = 0.0
## Variação aleatória de pitch (±).
@export_range(0.0, 0.5) var hurt_pitch_variation: float = 0.1
## Acerto num ponto CRÍTICO (HurtboxPart com is_critical). Toca JUNTO com o hurt_sounds.
## Vazio = sem som extra.
@export var critical_hurt_sounds: Array[AudioStream] = []
@export var critical_volume_db: float = 0.0

@export_group("Morte")
## Segundos que o corpo fica na cena antes de sumir (0 = some na hora).
@export var corpse_time: float = 3.0

@export_group("Navegação")
## Segundos entre recalcular o caminho até um alvo que se mexe.
@export var repath_interval: float = 0.3
## Sem NavigationRegion3D no nível, anda em linha reta (útil para testar). Desligue para exigir navmesh.
@export var straight_line_fallback: bool = true


func get_display_name() -> String:
	return display_name if not display_name.is_empty() else String(id).capitalize()
