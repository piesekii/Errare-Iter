@tool
class_name ActionLog
extends VBoxContainer
## Histórico curto de ações no canto da tela: pegou, largou, equipou, segurou, acertou...
##
## Aparência: edite o filho "LinhaModelo" (qualquer Control com um Label dentro — ex.: PanelContainer
## com StyleBoxTexture, que estica a moldura conforme o texto). No jogo o modelo fica escondido e é
## duplicado para cada linha nova. Sem modelo, as linhas são Labels simples.
##
## Quem usa só chama `add_entry(texto)`. No texto dá para usar:
##   {amount} → soma dos valores das repetições (ex.: dano total)
##   {count}  → " x3" quando a mesma ação se repetiu (sem {count}, vai no fim do texto)
##
## Cor: cada linha tem uma categoria (pegou, largou, dano...) e a MOLDURA ganha a cor dela
## (`category_colors`, via self_modulate: o texto não muda). A cor se multiplica com o Modulate
## do StyleBox da LinhaModelo — deixe esse Modulate branco para as cores saírem exatas.

const TEMPLATE_NAME := "LinhaModelo"

## Máximo de linhas na tela. Passou disso, a mais velha sai.
@export_range(1, 20) var max_lines: int = 5
## Tempo (s) que cada linha fica visível antes de sumir.
@export var line_duration: float = 4.0
@export var fade_in_time: float = 0.12
@export var fade_out_time: float = 0.6
## A mesma ação repetida enquanto a linha ainda está na tela soma na mesma linha ("x2").
@export var group_repeats: bool = true
## Categorias que nunca agrupam: cada ação vira uma linha nova (ex.: cada acerto separado).
@export var ungrouped_categories: Array[StringName] = [&"hit", &"killed"]
## Camada de desenho própria (CanvasLayer) no jogo, para ficar por cima da caixa de conversa (camada 10)
## e de outras telas. 0 = fica na camada do pai (InventoryUI).
@export var overlay_layer: int = 20

@export_group("Cores da moldura")
## Cor da moldura por categoria. Categoria vazia ou sem cor aqui = `default_color`.
@export var category_colors: Dictionary[StringName, Color] = {
	&"picked": Color(0.55, 1.0, 0.55),            # pegou (direto para a mão)
	&"stored": Color(0.55, 1.0, 0.55),            # guardou no inventário
	&"dropped": Color(1.0, 0.75, 0.45),           # largou
	&"equipped": Color(0.55, 0.8, 1.0),
	&"unequipped": Color(0.55, 0.8, 1.0),
	&"holding": Color(0.8, 0.8, 0.8),             # segurando objeto comum
	&"holding_storable": Color(0.336, 0.499, 1.0, 1.0),   # segurando algo que dá para guardar (E)
	&"released": Color(0.8, 0.8, 0.8),
	&"thrown": Color(0.8, 0.8, 0.8),
	&"hit": Color(1.0, 0.5, 0.4),
	&"killed": Color(1.0, 0.2, 0.2),
	&"warning": Color(1.0, 0.95, 0.4),
	&"blocked": Color(0.7, 0.7, 1.0),             # escudo: bloqueou
	&"parried": Color(1.0, 1.0, 0.5),             # escudo: parry
	&"guard_broken": Color(1.0, 0.35, 0.1),       # escudo: guarda quebrada            # "Sem espaço", "Não dá para equipar"...
}
@export var default_color: Color = Color.WHITE

var _template: Control
var _lines: Array[Control] = []   # mais velha primeiro


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS   # funciona com o inventário aberto (jogo pausado)
	if overlay_layer != 0:
		_move_to_overlay.call_deferred()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_template = get_node_or_null(TEMPLATE_NAME) as Control
	if _template != null:
		_template.visible = false


## Adiciona uma linha. `key` agrupa repetições (vazio = o próprio texto); `amount` soma em {amount};
## `category` escolhe a cor da moldura (veja `category_colors`).
func add_entry(text: String, key: String = "", amount: float = 0.0, category: StringName = &"") -> void:
	if Engine.is_editor_hint() or text.is_empty():
		return
	var k := key if not key.is_empty() else text
	var line := _find_line(k) if group_repeats and not ungrouped_categories.has(category) else null
	if line != null:
		line.set_meta(&"count", int(line.get_meta(&"count")) + 1)
		line.set_meta(&"amount", float(line.get_meta(&"amount")) + amount)
		_lines.erase(line)
	else:
		line = _new_line()
		line.set_meta(&"key", k)
		line.set_meta(&"count", 1)
		line.set_meta(&"amount", amount)
		add_child(line)
		while _lines.size() >= max_lines:
			_remove(_lines[0])
	line.set_meta(&"text", text)
	line.self_modulate = category_colors.get(category, default_color)
	_lines.append(line)
	move_child(line, -1)   # a mais nova embaixo
	_render(line)
	_restart_timer(line)


## Passa o histórico para uma CanvasLayer só dele (filha do pai atual, então quem procura
## o "Historico" dentro do InventoryUI continua achando). Posição e âncoras não mudam.
func _move_to_overlay() -> void:
	var parent := get_parent()
	if parent == null or parent.name == "HistoricoLayer":
		return
	var layer := CanvasLayer.new()
	layer.name = "HistoricoLayer"
	layer.layer = overlay_layer
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(layer)
	reparent(layer, false)


func clear() -> void:
	for line in _lines.duplicate():
		_remove(line)


# ---------------------------------------------------------------- interno

func _find_line(key: String) -> Control:
	for line in _lines:
		if line.get_meta(&"key") == key:
			return line
	return null


func _new_line() -> Control:
	var line: Control
	if _template != null:
		line = _template.duplicate() as Control
		line.visible = true
	else:
		line = Label.new()
	line.name = "Linha"
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.modulate.a = 0.0
	return line


func _render(line: Control) -> void:
	var count := int(line.get_meta(&"count"))
	var text := String(line.get_meta(&"text"))
	text = text.replace("{amount}", str(roundi(float(line.get_meta(&"amount")))))
	var suffix := " x%d" % count if count > 1 else ""
	text = text.replace("{count}", suffix) if text.contains("{count}") else text + suffix
	var label := _label_of(line)
	if label != null:
		label.text = text


func _label_of(line: Control) -> Label:
	if line is Label:
		return line
	var found := line.find_children("*", "Label", true, false)
	return found[0] as Label if not found.is_empty() else null


func _restart_timer(line: Control) -> void:
	if line.has_meta(&"tween"):
		var old: Tween = line.get_meta(&"tween")
		if old != null and old.is_valid():
			old.kill()
	var t := line.create_tween()
	t.tween_property(line, "modulate:a", 1.0, fade_in_time)
	t.tween_interval(line_duration)
	t.tween_property(line, "modulate:a", 0.0, fade_out_time)
	t.tween_callback(_remove.bind(line))
	line.set_meta(&"tween", t)


func _remove(line: Control) -> void:
	_lines.erase(line)
	if is_instance_valid(line):
		line.queue_free()
		remove_child(line)   # sai do layout na hora (não empurra as outras linhas)


## Histórico padrão (canto inferior esquerdo, acima da estamina) com uma linha-modelo simples.
static func create_default() -> ActionLog:
	var node := ActionLog.new()
	node.name = "Historico"
	node.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	node.offset_left = 20
	node.offset_top = -330
	node.offset_right = 420
	node.offset_bottom = -130
	node.grow_vertical = Control.GROW_DIRECTION_BEGIN
	node.alignment = BoxContainer.ALIGNMENT_END
	node.add_theme_constant_override("separation", 4)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := PanelContainer.new()
	panel.name = TEMPLATE_NAME
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.6)
	style.set_content_margin_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.name = "Texto"
	label.text = "Pegou Rusted Mace"
	label.add_theme_font_size_override("font_size", 16)
	panel.add_child(label)
	node.add_child(panel)
	return node
