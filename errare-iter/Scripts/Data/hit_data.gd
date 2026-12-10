class_name HitData extends RefCounted
## Pacote de informação de UM acerto. Criado pelo MeleeController,
## completado pelo HitReceiver e lido por quem quiser reagir (inimigo, UI, câmera, som).

var attacker: Node3D
var attack: AttackData
var collider: Node
var hit_bone: StringName = &""          # osso da HurtboxPart atingida (vazio = alvo sem hurtboxes por osso)
var critical: bool = false              # acertou uma HurtboxPart marcada como is_critical

var damage: float = 0.0
var knockback: Vector3 = Vector3.ZERO   # velocidade a aplicar no alvo (mundo)
var stagger_time: float = 0.0

var direction: Vector3 = Vector3.FORWARD # direção do golpe (mundo, normalizada)
var point: Vector3 = Vector3.ZERO        # ponto de impacto (mundo)
var normal: Vector3 = Vector3.UP         # normal da superfície atingida
var angle_factor: float = 1.0            # 1 = golpe de frente, <1 = de raspão

# Preenchidos pelo HitReceiver (dependem de como o alvo está virado)
var local_direction: Vector3 = Vector3.ZERO # direção do golpe no espaço do alvo
var from_behind: bool = false
var from_front: bool = false

# Preenchidos pelo MeleeController
var camera_kick: Vector2 = Vector2.ZERO   # graus (pitch, yaw)
var power: float = 1.0                    # 1 = golpe normal; >1 = golpe carregado (multiplica dano e empurrão)
var reactive: bool = false                # true se o alvo reage (inimigo/prop físico)

# Preenchidos por uma defesa (guard) do alvo, ex.: escudo erguido (veja HitReceiver.add_guard)
var blocked: bool = false                 # defendido: dano reduzido
var parried: bool = false                 # aparado: dano zero, nada chega ao alvo
var guard_broken: bool = false            # a defesa quebrou neste golpe (faltou estamina)
var blocked_damage: float = 0.0           # quanto de dano a defesa segurou
var deflected: bool = false               # a arma do atacante ricocheteia (armadura, guarda do inimigo)

# Armadura (ArmorPiece) e riposte
var armor_damage: float = 0.0             # dano que foi para a armadura
var armor_broken: bool = false            # este golpe quebrou uma peça de armadura
var riposte: bool = false                 # golpe num inimigo atordoado (dano de riposte)

# Preenchido pelo HealthComponent
var killed: bool = false                  # true se ESTE golpe zerou a vida (escolha a animação de morte)
