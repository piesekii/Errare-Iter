class_name ArmorPiece
extends Node
## Peça de armadura de um inimigo (capacete, ombreira, peitoral). Filho de uma HurtboxPart.
## Enquanto inteira: o golpe ricocheteia (a arma do player volta, sem atordoar), a maior parte do dano
## vai para a armadura e só `pass_through` chega à vida. Ao zerar os pontos, a peça quebra e cai.
## Tipo do golpe (tags do AttackData; sem tag: estocada = pierce, resto = slash):
##   blunt: quebra rápido e quase não ricocheteia | slash: quebra devagar | pierce: passa mais pela fresta

signal broken

@export var armor_points: float = 60.0
## Fração do dano que chega à vida enquanto a peça está inteira.
@export_range(0.0, 1.0) var pass_through: float = 0.2
## Golpes que não são blunt fazem a arma ricochetear.
@export var deflects := true

@export_group("Tipos de golpe")
@export var blunt_multiplier: float = 2.0
@export var slash_multiplier: float = 0.5
@export var pierce_multiplier: float = 0.5
## Estocada passa mais dano pela fresta (substitui pass_through).
@export_range(0.0, 1.0) var pierce_pass_through: float = 0.5

@export_group("Quebrar")
## Malha da peça: ao quebrar ela solta e cai (vira corpo físico). Vazio = só some o efeito.
@export var visual: Node3D
@export var break_sounds: Array[AudioStream] = []
## Depois de quebrada, a parte leva este multiplicador de dano (exposta).
@export var exposed_damage_multiplier: float = 1.25
@export var break_text := "Armadura de %s quebrou"

var points := 0.0
var is_broken := false


func _ready() -> void:
	points = armor_points


static func find_on(part: Node) -> ArmorPiece:
	if part == null:
		return null
	for c in part.get_children():
		if c is ArmorPiece:
			return c
	return null


static func kind_of(hit: HitData) -> StringName:
	var a := hit.attack
	if a != null:
		for t in a.tags:
			var tl := String(t).to_lower()
			if tl in ["blunt", "slash", "pierce"]:
				return StringName(tl)
		if a.direction == AttackData.Direction.STAB:
			return &"pierce"
	return &"slash"


## Chamado pela HurtboxPart antes do dano chegar ao alvo.
func absorb(hit: HitData) -> void:
	if is_broken:
		hit.damage *= exposed_damage_multiplier
		return
	var kind := kind_of(hit)
	var mult := slash_multiplier
	var through := pass_through
	match kind:
		&"blunt": mult = blunt_multiplier
		&"pierce":
			mult = pierce_multiplier
			through = pierce_pass_through
	var to_armor := hit.damage * mult
	points -= to_armor
	hit.armor_damage = to_armor
	hit.damage *= through
	hit.stagger_time *= through
	hit.deflected = deflects and kind != &"blunt" and points > 0.0
	if points <= 0.0:
		_break(hit)
	elif hit.deflected:
		StunFX.impact(self, hit.point, hit.normal)


func _break(hit: HitData) -> void:
	is_broken = true
	hit.armor_broken = true
	StunFX.impact(self, hit.point, hit.normal, break_sounds)
	if visual != null and is_instance_valid(visual):
		var xf := visual.global_transform
		var rb := RigidBody3D.new()
		var root := get_tree().current_scene
		root.add_child(rb)
		rb.global_transform = xf
		visual.reparent(rb, true)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		if visual is MeshInstance3D and (visual as MeshInstance3D).mesh:
			box.size = ((visual as MeshInstance3D).mesh.get_aabb().size * visual.scale.abs()).max(Vector3.ONE * 0.05)
		col.shape = box
		rb.add_child(col)
		rb.collision_layer = 0
		rb.collision_mask = 1
		rb.apply_central_impulse(hit.knockback.normalized() * 2.0 + Vector3.UP * 1.5)
		get_tree().create_timer(8.0).timeout.connect(rb.queue_free)
	var owner_name := ""
	var enemy := _find_enemy()
	if enemy and enemy.data:
		owner_name = enemy.data.get_display_name()
	if GlobalInventory.inventory and break_text != "":
		GlobalInventory.inventory.notify(break_text % owner_name if break_text.contains("%s") else break_text,
				"", 0.0, &"guard_broken")
	broken.emit()


func _find_enemy() -> Enemy:
	var n := get_parent()
	while n != null:
		if n is Enemy:
			return n
		n = n.get_parent()
	return null
