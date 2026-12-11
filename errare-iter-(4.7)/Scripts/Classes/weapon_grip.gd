@tool
class_name WeaponGrip extends Marker3D
## ONDE A MÃO SEGURA A ARMA. Coloque na CENA DA ARMA, no cabo.
## Orientação (mesma convenção do WeaponSocket da mão):
##   -Z = frente da arma (para a ponta / para onde ela aponta)
##    Y = cima (lado do fio, topo)
## O MeleeController encaixa a arma de modo que este marker caia exatamente no WeaponSocket.
## Só posição e orientação contam; a escala do marker é ignorada.
## Uma arma tem no máximo um WeaponGrip (se houver mais, vale o primeiro).


func _init() -> void:
	gizmo_extents = 0.08
