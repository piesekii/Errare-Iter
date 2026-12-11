class_name HurtboxPart
extends Area3D

@export var hit_receiver: HitReceiver
@export var bone_name: StringName = &""
@export var damage_multiplier: float = 1.0
@export var stagger_multiplier: float = 1.0
@export_range(0.0, 1.0) var bonus_stun_chance: float = 0.0
@export var bonus_stun_duration: float = 1.2
## Ponto fraco (cabeça, núcleo...): o acerto conta como CRÍTICO e toca também os
## `critical_hurt_sounds` do inimigo (EnemyData).
@export var is_critical: bool = false

func _ready() -> void:
	if bone_name == null:
		var parent : BoneAttachment3D = get_parent()
		bone_name = parent.bone_name
		#print(bone_name)
func apply_part_modifiers(hit: HitData) -> void:
	hit.hit_bone = bone_name
	hit.critical = hit.critical or is_critical
	hit.damage *= damage_multiplier
	hit.stagger_time *= stagger_multiplier
	
	if bonus_stun_chance > 0.0 and randf() <= bonus_stun_chance:
		hit.stagger_time = maxf(hit.stagger_time, bonus_stun_duration)
	# Armadura nesta parte (ArmorPiece filho): ricocheteia, absorve e pode quebrar.
	var armor := ArmorPiece.find_on(self)
	if armor:
		armor.absorb(hit)
