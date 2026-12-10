@tool
class_name HitReactionProfile
extends Resource
## Parâmetros de "feel" da reação ao hit + tabelas do esqueleto padrão (Auto-Rig Pro / Dummy.glb).
## Um único .tres serve para todos os inimigos humanoides.

@export_group("Impacto")
## Ângulo de pico (graus) no osso atingido para um golpe de força de referência.
@export_range(1.0, 60.0) var base_angle_deg: float = 14.0
## Limite do ângulo acumulado por osso (vários hits somam até aqui).
@export_range(5.0, 90.0) var max_angle_deg: float = 30.0
## Knockback "normal" do jogo (strength = 1). Golpes mais fortes reagem mais.
@export var reference_force: float = 6.0
@export var min_strength: float = 0.6
@export var max_strength: float = 1.8

@export_group("Mola")
## Velocidade da oscilação (Hz). Maior = mais "nervoso".
@export_range(0.5, 10.0) var frequency_hz: float = 4.0
## 1 = volta sem balançar, ~0.3 = balança bastante.
@export_range(0.1, 1.0) var damping_ratio: float = 0.35

@export_group("Propagação")
## Multiplica o peso dos ossos vizinhos (0 = só o osso atingido).
@export_range(0.0, 2.0) var propagation_strength: float = 1.0
## Multiplica os atrasos da tabela (0 = tudo ao mesmo tempo, 2 = onda mais lenta).
@export_range(0.0, 3.0) var propagation_delay: float = 1.0

@export_group("Intensidade por região")
@export var head_intensity: float = 1.3
@export var torso_intensity: float = 1.0
@export var arm_intensity: float = 1.2
@export var leg_intensity: float = 0.7


# ---------------------------------------------------------------- tabelas do rig
# "{s}" = lado do osso atingido ("l"/"r").

## Região de cada osso atingível.
const REGIONS := {
	"head.x": &"head", "neck.x": &"head",
	"spine_01.x": &"torso", "spine_02.x": &"torso", "spine_03.x": &"torso",
	"arm_stretch.{s}": &"arm", "forearm_stretch.{s}": &"arm", "hand.{s}": &"arm",
	"thigh_stretch.{s}": &"leg", "leg_stretch.{s}": &"leg", "foot.{s}": &"leg",
}

## Quando o osso X é atingido: [osso que recebe impulso, peso, atraso em segundos].
## O primeiro item é o próprio osso (peso 1). Os demais formam a "onda" que passa pelo corpo.
const CHAINS := {
	"head.x": [["head.x", 1.0, 0.0], ["neck.x", 0.55, 0.0], ["spine_03.x", 0.30, 0.035],
			["spine_02.x", 0.18, 0.06], ["spine_01.x", 0.10, 0.085]],
	"neck.x": [["neck.x", 1.0, 0.0], ["head.x", 0.8, 0.0], ["spine_03.x", 0.35, 0.03],
			["spine_02.x", 0.2, 0.055], ["spine_01.x", 0.1, 0.08]],
	"spine_03.x": [["spine_03.x", 1.0, 0.0], ["spine_02.x", 0.6, 0.03], ["spine_01.x", 0.35, 0.055],
			["neck.x", 0.5, 0.03], ["head.x", 0.6, 0.07]],
	"spine_02.x": [["spine_02.x", 1.0, 0.0], ["spine_03.x", 0.7, 0.025], ["spine_01.x", 0.6, 0.025],
			["neck.x", 0.4, 0.05], ["head.x", 0.5, 0.08]],
	"spine_01.x": [["spine_01.x", 1.0, 0.0], ["spine_02.x", 0.7, 0.025], ["spine_03.x", 0.5, 0.05],
			["neck.x", 0.3, 0.07], ["head.x", 0.35, 0.09]],
	"arm_stretch.{s}": [["arm_stretch.{s}", 1.0, 0.0], ["forearm_stretch.{s}", 0.6, 0.04],
			["hand.{s}", 0.3, 0.07], ["spine_03.x", 0.25, 0.03]],
	"forearm_stretch.{s}": [["forearm_stretch.{s}", 1.0, 0.0], ["hand.{s}", 0.6, 0.03],
			["arm_stretch.{s}", 0.45, 0.03], ["spine_03.x", 0.15, 0.05]],
	"hand.{s}": [["hand.{s}", 1.0, 0.0], ["forearm_stretch.{s}", 0.5, 0.03],
			["arm_stretch.{s}", 0.25, 0.05], ["spine_03.x", 0.1, 0.07]],
	"thigh_stretch.{s}": [["thigh_stretch.{s}", 1.0, 0.0], ["leg_stretch.{s}", 0.5, 0.04],
			["spine_01.x", 0.3, 0.03]],
	"leg_stretch.{s}": [["leg_stretch.{s}", 1.0, 0.0], ["thigh_stretch.{s}", 0.4, 0.03]],
	"foot.{s}": [["foot.{s}", 1.0, 0.0], ["leg_stretch.{s}", 0.4, 0.03]],
}

## O GLB exporta vários ossos "soltos" (sem hierarquia entre eles). Esta tabela recria a hierarquia
## que falta: quando um líder gira, o osso segue rigidamente, girando em torno do líder.
## Ordem: do mais próximo da raiz ao mais distante. Pé fica de fora de propósito (plantado no chão).
const LEADERS := {
	"spine_02.x": ["spine_01.x"],
	"spine_03.x": ["spine_01.x", "spine_02.x"],
	"head.x": ["spine_01.x", "spine_02.x", "spine_03.x", "neck.x"],
	"arm_stretch.{s}": ["spine_01.x", "spine_02.x", "spine_03.x"],
	"forearm_stretch.{s}": ["spine_01.x", "spine_02.x", "spine_03.x", "arm_stretch.{s}"],
	"hand.{s}": ["arm_stretch.{s}", "forearm_stretch.{s}"],
	"leg_stretch.{s}": ["thigh_stretch.{s}"],
}

## Ordem de processamento (líderes e pais antes dos seguidores).
const ORDER := [
	"spine_01.x", "spine_02.x", "spine_03.x", "neck.x", "head.x",
	"arm_stretch.{s}", "forearm_stretch.{s}", "hand.{s}",
	"thigh_stretch.{s}", "leg_stretch.{s}", "foot.{s}",
]


# ---------------------------------------------------------------- consultas

## "arm_stretch.l" -> ["arm_stretch.{s}", "l"] ; "head.x" -> ["head.x", ""]
static func split_side(bone: String) -> Array:
	if bone.ends_with(".l"):
		return [bone.trim_suffix(".l") + ".{s}", "l"]
	if bone.ends_with(".r"):
		return [bone.trim_suffix(".r") + ".{s}", "r"]
	return [bone, ""]


func get_chain(bone: String) -> Array:
	var sp := split_side(bone)
	var out: Array = []
	for e: Array in CHAINS.get(sp[0], []):
		out.append([String(e[0]).replace("{s}", sp[1]), e[1], e[2]])
	return out


func get_leaders(bone: String) -> Array[String]:
	var sp := split_side(bone)
	var out: Array[String] = []
	for n: String in LEADERS.get(sp[0], []):
		out.append(n.replace("{s}", sp[1]))
	return out


func get_region(bone: String) -> StringName:
	return REGIONS.get(split_side(bone)[0], &"torso")


func region_intensity(region: StringName) -> float:
	match region:
		&"head": return head_intensity
		&"arm": return arm_intensity
		&"leg": return leg_intensity
	return torso_intensity
