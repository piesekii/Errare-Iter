@tool
class_name ItemInfoPanel
extends PanelContainer
## Painel de informações do item (estilo Dark Souls): atributos, efeitos e comparação com o que
## está equipado. Clique no item alterna para a história (lore).
## O texto vai no primeiro RichTextLabel filho (criado sozinho se não existir) — edite fonte e
## tamanhos direto nele.

const GOOD := "#7fd47f"
const BAD := "#e06b5c"
const DIM := "#8a8378"
const GOLD := "#e8c77a"

var inventory: PlayerInventory
var _label: RichTextLabel


func bind(p_inventory: PlayerInventory) -> void:
	inventory = p_inventory
	_label = get_text_label()
	if _label == null:
		_label = create_text_label()
		add_child(_label)
	_label.bbcode_enabled = true
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	show_item(null, false)


func get_text_label() -> RichTextLabel:
	for c in get_children():
		if c is RichTextLabel:
			return c
	return null


## Label padrão (usado pelo gerador do editor e como reserva no jogo).
static func create_text_label() -> RichTextLabel:
	var l := RichTextLabel.new()
	l.name = "Texto"
	l.bbcode_enabled = true
	l.scroll_active = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("normal_font_size", 15)
	l.add_theme_font_size_override("bold_font_size", 18)
	return l


func show_item(item: InventoryItem, lore_mode: bool) -> void:
	if item == null:
		_label.text = "[color=%s]Passe o mouse sobre um item.\n\nClique: história do item\nArrastar: mover / equipar\nR (arrastando): girar\nBotão direito: ações[/color]" % DIM
		return
	var d := item.data
	var t := "[b][color=%s]%s[/color][/b]" % [GOLD, d.display_name]
	if item.count > 1:
		t += "  x%d" % item.count
	t += "\n[color=%s]%s  ·  %dx%d[/color]" % [DIM, d.get_type_label(), d.size.x, d.size.y]
	if inventory.is_equipped(item):
		t += "  [color=%s]· Equipado[/color]" % GOOD
	t += "\n\n"
	if lore_mode:
		t += "[i]%s[/i]" % (d.lore if d.lore != "" else "Nada se sabe sobre este item.")
		t += "\n\n[color=%s]Clique para ver os atributos.[/color]" % DIM
	else:
		if d.description != "":
			t += d.description + "\n\n"
		t += _stats_text(item)
		t += "\n[color=%s]Clique para ver a história.[/color]" % DIM
	_label.text = t


# ---------------------------------------------------------------- partes do texto

func _stats_text(item: InventoryItem) -> String:
	var d := item.data
	var t := ""
	var current := inventory.compare_target(item)
	if d is WeaponItemData:
		t += _weapon_text(d as WeaponItemData, current)
	if d is EquipmentData:
		t += _modifiers_text(d as EquipmentData)
		t += _effects_text("Efeitos", (d as EquipmentData).effects)
		if not inventory.is_equipped(item):
			t += _compare_text(item, current)
	t += _effects_text("Ao usar", d.use_effects)
	if d.max_stack > 1:
		t += "[color=%s]Pilha: até %d[/color]\n" % [DIM, d.max_stack]
	return t


func _weapon_text(w: WeaponItemData, current: InventoryItem) -> String:
	var damages := w.hit_damages()
	if damages.is_empty():
		return ""
	var parts := PackedStringArray()
	for v in damages:
		parts.append(str(roundi(v)))
	var t := "Dano por golpe: [b]%s[/b]" % " / ".join(parts)
	if current != null and current.data is WeaponItemData:
		var cur := (current.data as WeaponItemData).hit_damages()
		if not cur.is_empty():
			t += "  " + _delta(damages[0] - cur[0], false, 0)
	if w.two_handed:
		t += "\n[color=%s]Usa as duas mãos[/color]" % DIM
	return t + "\n\n"


func _modifiers_text(eq: EquipmentData) -> String:
	if eq.modifiers.is_empty():
		return ""
	var t := "[b]Bônus[/b]\n"
	for m in eq.modifiers:
		if m != null:
			t += "  %s\n" % m.describe()
	return t + "\n"


func _effects_text(title: String, effects: Array[ItemEffect]) -> String:
	var lines := PackedStringArray()
	for e in effects:
		if e != null and e.describe() != "":
			lines.append("  " + e.describe())
	if lines.is_empty():
		return ""
	return "[b]%s[/b]\n%s\n\n" % [title, "\n".join(lines)]


## "Se equipar": cada atributo afetado, valor atual -> valor novo (diferença colorida).
func _compare_text(item: InventoryItem, current: InventoryItem) -> String:
	var stats := inventory.stats
	var eq := item.data as EquipmentData
	var ids: Array[StringName] = []
	for m in eq.modifiers:
		if m != null and not ids.has(m.stat):
			ids.append(m.stat)
	if current != null and current.data is EquipmentData:
		for m in (current.data as EquipmentData).modifiers:
			if m != null and not ids.has(m.stat):
				ids.append(m.stat)
	if ids.is_empty():
		return ""
	var title := "Se equipar"
	if current != null:
		title += " (no lugar de %s)" % current.data.display_name
	var t := "[b]%s[/b]\n" % title
	for id in ids:
		var now := stats.get_value(id)
		var after := stats.preview_value(id, current, eq.modifiers)
		t += "  %s: %s → [b]%s[/b] %s\n" % [Stat.display_name(id), Stat.format_value(id, now),
				Stat.format_value(id, after), _delta(after - now, Stat.lower_is_better(id), 2 if Stat.is_multiplier(id) else 0, id)]
	return t + "\n"


## "(+15)" em verde, "(-3)" em vermelho (invertido se menor for melhor).
func _delta(diff: float, lower_is_better: bool, decimals: int, stat_id: StringName = &"") -> String:
	if is_zero_approx(diff):
		return ""
	var good := (diff < 0.0) if lower_is_better else (diff > 0.0)
	var text := ""
	if stat_id != &"" and Stat.is_multiplier(stat_id):
		text = "%+d%%" % roundi(diff * 100.0)
	elif decimals <= 0:
		text = "%+d" % roundi(diff)
	else:
		text = ("+" if diff > 0.0 else "") + String.num(diff, decimals)
	return "[color=%s](%s)[/color]" % [GOOD if good else BAD, text]
