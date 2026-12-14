class_name DialogueLayout
extends RefCounted

## Единая геометрия диалоговых панелей (DialogueBox и NarrationBox).
##
## Обе панели считаются одним кодом, поэтому реплики любого уровня и размера
## окна выглядят одинаково: высота панели берётся по фактическому тексту,
## портреты — квадратные блоки внутри панели, а текст не вылезает за рамку.

## Поля панели от краёв окна.
const SIDE_MARGIN := 96.0
const BOTTOM_MARGIN := 64.0
const TOP_MARGIN := 48.0
const MIN_PANEL_HEIGHT := 180.0
## Боковой блок портрета: доля ширины содержимого с пределами в пикселях.
const BLOCK_RATIO := 0.18
const BLOCK_MAX := 176.0
const BLOCK_MIN := 48.0
## Строки внутри панели: имя говорящего сверху, подсказка снизу, зазор.
const NAME_LINE_H := 34.0
const HINT_LINE_H := 28.0
const GAP := 6.0
## Поля текста по бокам: не уже блока портрета, в широкой панели — по центру.
const TEXT_SIDE_MAX := 196.0
const TEXT_SIDE_MIN := 48.0
const PORTRAIT_TEXT_GAP := 20.0
## Запас на межстрочный интервал темы и высота «пустой» строки.
const LINE_SLACK := 1.15
const TEXT_EXTRA := 6.0
const DEFAULT_TEXT_H := 30.0


## Отступы стиля панели по вертикали (48 у StyleBoxFlat с полем 24).
static func style_pad(panel: Control) -> float:
	var style := panel.get_theme_stylebox("panel")
	if style == null:
		return 48.0
	return maxf(style.get_minimum_size().y, 0.0)


## Сторона блока портрета при заданной ширине содержимого.
static func block_side(content_width: float) -> float:
	return maxf(minf(BLOCK_MAX, content_width * BLOCK_RATIO), BLOCK_MIN)


## Боковое поле текста: шире портрета и симметричное в широкой панели.
static func text_margin(content_width: float, block_width: float) -> float:
	return minf(TEXT_SIDE_MAX, maxf(block_width + PORTRAIT_TEXT_GAP,
		maxf(TEXT_SIDE_MIN, (content_width - 80.0) * 0.5)))


## Высота текста реплики при заданной ширине — только по метрикам шрифта.
## Пробный Label не годится: до layout-прохода autowrap оценивает себя по одной
## букве на строку и возвращает километровую высоту.
static func text_height(text: String, width: float, font_size: int) -> float:
	if text.is_empty():
		return DEFAULT_TEXT_H
	var font := ThemeDB.fallback_font
	var line_h := maxf(font.get_height(font_size), 1.0)
	var span := font.get_multiline_string_size(
		text, HORIZONTAL_ALIGNMENT_LEFT, maxf(width, 40.0), font_size).y
	var lines := maxi(1, int(ceilf(span / line_h)))
	return float(lines) * line_h * LINE_SLACK + TEXT_EXTRA


## Растянуть панель под текст и вернуть размер её содержимого.
static func apply(panel: PanelContainer, viewport_size: Vector2, text: String,
		font_size: int) -> Vector2:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Vector2.ZERO
	var side := minf(SIDE_MARGIN, viewport_size.x * 0.05)
	var bottom := minf(BOTTOM_MARGIN, viewport_size.y * 0.06)
	var top := minf(TOP_MARGIN, viewport_size.y * 0.04)
	var available := maxf(viewport_size.y - bottom - top, MIN_PANEL_HEIGHT)
	var pad := style_pad(panel)
	var content_w := maxf(viewport_size.x - 2.0 * side - pad, 160.0)
	var block := block_side(content_w)
	var margin := text_margin(content_w, block)
	var inner_w := maxf(content_w - 2.0 * margin, 80.0)
	var needed := pad + NAME_LINE_H + GAP \
		+ text_height(text, inner_w, font_size) + HINT_LINE_H
	# Портрет — квадрат внутри панели: панель не ниже него.
	var floor_h := pad + block
	var panel_h := clampf(maxf(needed, floor_h), MIN_PANEL_HEIGHT, available)
	panel.offset_left = side
	panel.offset_right = -side
	panel.offset_top = -(bottom + panel_h)
	panel.offset_bottom = -bottom
	return Vector2(content_w, maxf(panel_h - pad, 1.0))


## Достоверный размер содержимого панели: offsets выставлены нами самими,
## поэтому считаем от них, а не от `panel.size`/`inner.size`, которые
## обновляются только на layout-проходе и на первом кадре ещё нулевые.
static func content_size(panel: Control, _inner: Control) -> Vector2:
	var parent_size := Vector2.ZERO
	var parent := panel.get_parent()
	if parent is Control:
		parent_size = (parent as Control).size
	var width := parent_size.x * (panel.anchor_right - panel.anchor_left) \
		+ panel.offset_right - panel.offset_left
	var height := parent_size.y * (panel.anchor_bottom - panel.anchor_top) \
		+ panel.offset_bottom - panel.offset_top
	var pad := style_pad(panel)
	return Vector2(maxf(width - pad, 1.0), maxf(height - pad, 1.0))


## Спрятать/показать HUD соседним слоем. HUD лежит в отдельном CanvasLayer и
## из-за порядка детей рисуется поверх панели: без этого портрет куратора и
## температура просвечивают прямо сквозь диалог. Состояние детей HUD не
## трогаем — после диалога он вернётся ровно таким, каким был.
static func set_hud_hidden(box: Node, hidden: bool) -> void:
	if box == null or box.get_parent() == null:
		return
	var hud := box.get_parent().get_node_or_null("HUD")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = not hidden


## Расставить боковые блоки портретов и поля текста внутри панели.
## Блок — квадрат во всю высоту портрета: подписей под фото нет ни на одном
## уровне, поэтому место под имя не резервируется и картинку не сжимает.
static func fit_blocks(content: Vector2, left_block: Control, right_block: Control,
		left_portrait: Control, right_portrait: Control, labels: Array) -> void:
	var block := maxf(minf(block_side(content.x), content.y), BLOCK_MIN)
	left_block.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left_block.position = Vector2.ZERO
	left_block.size = Vector2(block, block)
	right_block.set_anchors_preset(Control.PRESET_TOP_LEFT)
	right_block.position = Vector2(maxf(content.x - block, 0.0), 0.0)
	right_block.size = Vector2(block, block)
	# Портрет заполняет блок целиком: PNG квадратный, обрезки нет.
	left_portrait.offset_bottom = 0.0
	right_portrait.offset_bottom = 0.0
	var margin := text_margin(content.x, block)
	for raw in labels:
		var label := raw as Control
		if label == null:
			continue
		label.offset_left = margin
		label.offset_right = -margin
