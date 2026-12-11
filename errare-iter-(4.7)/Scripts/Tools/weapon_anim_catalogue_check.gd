@tool
extends EditorScript
## DIAGNÓSTICO do WeaponAnimCatalog.
## COMO RODAR: abra este arquivo no editor de scripts do Godot e use  Arquivo > Executar  (Ctrl+Shift+X).
## O resultado aparece na aba Output.
##
## Mostra: se a cena da mão foi achada, as animações lidas, quais pertencem a cada tipo, quais NÃO
## pertencem a nenhum, e se os dropdowns estão ativos nos seus scripts.


func _run() -> void:
	WeaponAnimCatalog.refresh()
	print("")
	print("=========== WeaponAnimCatalog ===========")

	# 1) cena da mão
	var path := WeaponAnimCatalog.HAND_SCENE_PATH
	if not ResourceLoader.exists(path):
		print("✗ Cena da mão NÃO encontrada: %s" % path)
		print("  -> ajuste HAND_SCENE_PATH em weapon_anim_catalog.gd")
		return
	print("✓ Cena da mão: %s" % path)

	# 2) animações lidas
	var all := WeaponAnimCatalog.hand_animations()
	if all.is_empty():
		print("✗ Nenhuma animação lida (a cena não tem AnimationPlayer com animações?).")
		return
	print("✓ %d animações lidas: %s" % [all.size(), ", ".join(all)])

	# 3) por tipo
	var covered := {}
	for type in WeaponAnimCatalog.WEAPON_TYPES:
		var list := WeaponAnimCatalog.matching(type)
		for n in list:
			covered[n] = true
		if list.is_empty():
			print("  ⚠ %s: NENHUMA animação casa (prefixos: %s). O dropdown vai mostrar todas." % [
					type, ", ".join(PackedStringArray(WeaponAnimCatalog.WEAPON_TYPES[type]))])
		else:
			print("  • %s (%d): %s" % [type, list.size(), ", ".join(list)])

	var orphans := PackedStringArray()
	for n in all:
		if not covered.has(n):
			orphans.append(n)
	if orphans.is_empty():
		print("✓ Toda animação pertence a algum tipo.")
	else:
		print("⚠ Sem tipo (só aparecem em '(todas)'): %s" % ", ".join(orphans))
		print("  -> renomeie com o prefixo do tipo ou adicione em WEAPON_TYPES.")

	# 4) os dropdowns estão ativos nos scripts?
	print("--- Dropdowns do inspetor ---")
	var w := WeaponData.new()
	var a := AttackData.new()
	var w_tool := (w.get_script() as Script).is_tool()
	var a_tool := (a.get_script() as Script).is_tool()
	print("%s weapon_data.gd é @tool" % ("✓" if w_tool else "✗"))
	print("%s attack_data.gd é @tool" % ("✓" if a_tool else "✗"))
	print("%s WeaponData.weapon_type é dropdown" % ("✓" if _is_enum(w, "weapon_type") else "✗"))
	print("%s WeaponData.idle_animation é dropdown" % ("✓" if _is_enum(w, "idle_animation") else "✗"))
	print("%s AttackData.animation é dropdown" % ("✓" if _is_enum(a, "animation") else "✗"))
	if not (w_tool and a_tool and _is_enum(w, "weapon_type") and _is_enum(a, "animation")):
		print("  -> Se algum ✗ acima: salve os 3 scripts, feche os .tres abertos e use")
		print("     Projeto > Recarregar projeto atual. Depois abra o WeaponData de novo.")
	else:
		print("  Scripts OK. Se um .tres antigo ainda mostra campo de texto, é instância velha:")
		print("  feche-o e reabra (ou Projeto > Recarregar projeto atual).")
	print("=========================================")


func _is_enum(obj: Object, property_name: String) -> bool:
	for p in obj.get_property_list():
		if p.name == property_name:
			return p.hint == PROPERTY_HINT_ENUM
	return false
