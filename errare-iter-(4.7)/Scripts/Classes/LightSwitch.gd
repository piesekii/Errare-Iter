extends StaticBody3D
## Interruptor de luz. Estrutura da cena:
##   Interruptor (StaticBody3D, este script)
##   |- CollisionShape3D
##   |- MeshInstance3D (o modelo do interruptor)
##   |- InteractableComponent (filho DIRETO, é ele que faz a mira acender)
##   `- AudioStreamPlayer3D (opcional, som do clique)
##
## Vínculo automático: "I_L_LightSwitch_Kitchen_01" liga TODA luz (Light3D)
## cujo nome termina em "_Kitchen_01" (ex.: "Light_AP_Kitchen_01" ou "Lamp_AP_Kitchen_01").
## Não depende de prefixo: só do final do nome.
## Se a lista "luzes" for preenchida no Inspetor, ela tem prioridade.

@export var luzes: Array[Light3D]
@export var ligada := true
@export var duracao := 0.15            # fade da luz (0 = instantâneo)
@export var som: AudioStreamPlayer3D   # opcional
@export var chave := ""                # opcional: força a chave (ex.: "Kitchen_01"). Deixe vazio para usar o nome.

var componente: InteractableComponent
var energias := {}   # energia original de cada luz (a que vale quando está ligada)
var tw: Tween

func _ready():
	var achados := find_children("*", "InteractableComponent", true, false)
	if achados.is_empty():
		push_warning("%s: nenhum InteractableComponent encontrado." % name)
		return
	componente = achados[0]
	componente.interacted.connect(_alternar)

	# Remove referências quebradas da lista manual
	var validas: Array[Light3D] = []
	for l in luzes:
		if is_instance_valid(l):
			validas.append(l)
	luzes = validas

	# Sem luzes manuais: procura pelo nome
	if luzes.is_empty():
		luzes = _achar_luzes_por_nome()

	if luzes.is_empty():
		push_warning("%s: nenhuma luz (Light3D) com nome terminando em '_%s'." % [name, _pegar_chave()])
		return

	for l in luzes:
		energias[l] = l.light_energy
	_aplicar(true)

func _pegar_chave() -> String:
	if chave != "":
		return chave
	var n := String(name)
	var marcador := "LightSwitch_"
	var i := n.find(marcador)
	if i != -1:
		return n.substr(i + marcador.length())
	# Fallback: tira só o prefixo "I_L_"
	if n.begins_with("I_L_"):
		return n.substr(4)
	return n

func _achar_luzes_por_nome() -> Array[Light3D]:
	var resultado: Array[Light3D] = []
	var k := _pegar_chave()
	if k == "":
		return resultado

	# Raiz da busca: a cena do modelo (owner) ou a cena atual
	var raiz: Node = owner if owner else get_tree().current_scene
	if raiz == null:
		return resultado

	var sufixo := "_" + k
	for no in raiz.find_children("*", "Light3D", true, false):
		if String(no.name).ends_with(sufixo):
			resultado.append(no as Light3D)
	return resultado

func _alternar():
	ligada = not ligada
	if som:
		som.play()
	_aplicar(false)

func _aplicar(imediato: bool):
	if tw and tw.is_valid():
		tw.kill()
	if luzes.is_empty():
		return
	if imediato or duracao <= 0.0:
		for l in luzes:
			l.light_energy = energias[l] if ligada else 0.0
		return
	tw = create_tween().set_parallel(true)
	for l in luzes:
		var alvo: float = energias[l] if ligada else 0.0
		tw.tween_property(l, "light_energy", alvo, duracao)
