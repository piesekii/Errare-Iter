class_name WeaponHitbox extends Area3D
## Área de acerto na CENA DA ARMA DO INIMIGO (cobre a lâmina, a cabeça do martelo...).
## Desenhe a forma com CollisionShape3D filhos (pode ter vários). O EnemyAttacker varre essas formas
## do frame anterior ao atual durante a janela de dano, então golpes rápidos não atravessam o alvo.
##
## Ela NÃO detecta nada sozinha: serve só de molde. Por isso fica fora de todas as camadas, para
## o golpe do jogador não "acertar o inimigo" ao bater na espada dele.
## Ajuste o TAMANHO pela forma (raio, altura...), não pelo scale do nó: consultas de física ignoram escala.
## Compatível com nome: Area3D chamada "weapon_hitbox*" também vale.

## Grupo desta área (ex.: "espada", "escudo", "pe_direito"). Cada golpe (EnemyAttackData.hitbox_groups)
## escolhe quais grupos usa. Vazio = só entra em golpes que usam todas as áreas.
@export var group: StringName = &""


func _ready() -> void:
	monitoring = false
	monitorable = false
	collision_layer = 0
	collision_mask = 0
