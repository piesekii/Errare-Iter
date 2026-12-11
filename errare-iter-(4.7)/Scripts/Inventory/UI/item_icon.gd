class_name ItemIcon
## Desenho de um item (ícone, ou um bloco com as iniciais se não houver ícone) + quantidade.
## O ícone vem de ItemData.get_icon(): o `icon` manual ou a foto gerada da mesh (ItemIconRenderer).
## Usado pelo grid, pelos slots e pela prévia do arrasto, para todos ficarem iguais.

const FONT_SIZE := 14
const BG := Color(0.16, 0.15, 0.14, 0.95)
const BORDER := Color(0.55, 0.47, 0.32)


## Desenha `data` dentro de `rect`. `rotated`: o ícone foi desenhado em pé e é girado 90°.
## `charges` >= 0 mostra "cargas/máximo" (itens com cargas, ex.: estus) no lugar da quantidade.
static func draw_item(canvas: CanvasItem, rect: Rect2, data: ItemData, count: int, rotated: bool, fit: bool = false, charges: int = -1) -> void:
	var r := rect.grow(-2.0)
	canvas.draw_rect(r, BG)
	canvas.draw_rect(r, BORDER, false, 1.0)
	var tex := data.get_icon()
	if tex != null:
		var area := r.grow(-3.0)
		if fit:
			area = _fit(area, Vector2(data.size.y, data.size.x) if rotated else Vector2(data.size))
		if rotated:
			# Gira em torno do centro: desenha com largura/altura trocadas e volta o transform.
			var c := area.get_center()
			canvas.draw_set_transform(c, PI * 0.5)
			var s := Vector2(area.size.y, area.size.x)
			canvas.draw_texture_rect(tex, Rect2(-s * 0.5, s), false)
			canvas.draw_set_transform(Vector2.ZERO)
		else:
			canvas.draw_texture_rect(tex, area, false)
	else:
		var font := ThemeDB.fallback_font
		var label := _initials(data.display_name)
		var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE + 4)
		canvas.draw_string(font, r.get_center() - Vector2(text_size.x * 0.5, -text_size.y * 0.3),
				label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE + 4, Color(0.85, 0.8, 0.7))
	if charges >= 0 and data.max_charges > 0:
		var font := ThemeDB.fallback_font
		var t := "%d/%d" % [charges, data.max_charges]
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		canvas.draw_string(font, r.end - Vector2(w + 4.0, 4.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE,
				Color.WHITE if charges > 0 else Color(0.8, 0.3, 0.3))
	elif count > 1:
		var font := ThemeDB.fallback_font
		var t := "x%d" % count
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		canvas.draw_string(font, r.end - Vector2(w + 4.0, 4.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color.WHITE)


## Maior retângulo com a proporção `aspect` dentro de `area` (centralizado).
static func _fit(area: Rect2, aspect: Vector2) -> Rect2:
	var k := minf(area.size.x / aspect.x, area.size.y / aspect.y)
	var s := aspect * k
	return Rect2(area.get_center() - s * 0.5, s)


static func _initials(text: String) -> String:
	var out := ""
	for word in text.split(" ", false):
		out += word.substr(0, 1).to_upper()
		if out.length() >= 2:
			break
	return out if out != "" else "?"
