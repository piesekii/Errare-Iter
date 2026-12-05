@tool
class_name OffHandAction
extends Resource
## O que o botão da mão esquerda faz com um item (campo `offhand_action` do WeaponData do item).
##
## Esta classe base = os golpes da própria arma (ex.: adaga curta): repassa o botão para o
## MeleeController da mão esquerda (toque = golpe, segurar = carregar, se a arma tiver).
## Item sem `offhand_action` usa exatamente isto.
##
## Ação nova (arremesso, escudo, magia...): crie um script `extends OffHandAction` e sobrescreva
## os ganchos. As ações são COMPARTILHADAS entre itens: guarde estado em `ctrl.action_state`
## (um Dictionary que é limpo a cada troca de item), nunca em variáveis do recurso.
##
## Animações: todo campo StringName terminado em "_animation" vira uma lista no Inspector,
## filtrada pelo tipo da arma dona (igual aos golpes do AttackData).

## Tipo da arma dona desta ação. Preenchido pelo WeaponData (somente leitura): filtra as listas de animação.
@export var weapon_type: String = WeaponAnimCatalog.ALL:
	set(value):
		weapon_type = value
		notify_property_list_changed()


func _validate_property(property: Dictionary) -> void:
	var pname := String(property.name)
	if pname == "weapon_type":
		property.usage |= PROPERTY_USAGE_READ_ONLY   # quem manda é o WeaponData
	elif pname.ends_with("_animation") and property.type == TYPE_STRING_NAME and WeaponAnimCatalog.active():
		WeaponAnimCatalog.apply_enum(property, weapon_type, get(pname), true)


## O item foi colocado na mão esquerda (o modelo pode ainda estar sendo sacado).
func on_equip(_ctrl: OffHandController) -> void:
	pass


## O item saiu da mão (ou a mão foi guardada).
func on_unequip(_ctrl: OffHandController) -> void:
	pass


func on_press(ctrl: OffHandController) -> void:
	ctrl.melee.press_attack()


func on_release(ctrl: OffHandController) -> void:
	ctrl.melee.release_attack()


## Todo frame enquanto o item está na mão.
func process(_ctrl: OffHandController, _delta: float) -> void:
	pass


## A mão direita quer atacar enquanto esta ação ocupa a esquerda. Devolva true se a ação
## se desfez para liberar o golpe (ex.: o escudo abaixa). Padrão: não cede.
func yield_to_other_hand(_ctrl: OffHandController) -> bool:
	return false


## Ocupado por causa desta ação (além de golpes/trocas do MeleeController, que já contam).
## Usado pela regra "usable_while_other_busy" da outra mão.
func is_busy(_ctrl: OffHandController) -> bool:
	return false
