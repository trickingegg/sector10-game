class_name IntroComic
extends CanvasLayer

## Интро-комикс: страницы с настраиваемой раскладкой кадров.
##
## ТЕКСТ РИСУЕТ ХУДОЖНИК. Внутри кадра — только арт: никаких UI-облачков
## поверх картинки. Фрейм поддерживает последовательность картинок
## (`panel_XX_base.png`, `panel_XX_1.png`, `panel_XX_2.png`…), каждая — шаг:
## Space/Enter/ЛКМ/A переключает картинку с мягким переходом, после последней
## шаг уходит в следующий кадр/страницу.
##
## РАСКЛАДКА ЗАДАЁТСЯ ДАННЫМИ. Поле `layout` у страницы в comic.json выбирает
## пресет в [member LAYOUTS]: два кадра друг над другом (`two_stacked`), два
## рядом (`two_split`), большой сверху + два под ним (`max_payne_mix`) или один
## кадр (`single`). Пресет — таблица «строки → доли», из неё строится сетка,
## поэтому новая композиция добавляется без правки плеера.
##
## ХУКИ ПОД ЗВУК: `page_started`, `panel_started`, `step_changed` (и его
## исторический алиас `step_started`). В данных шага лежат `voice_id` и
## `sfx_id`; на странице — `bgm_hint` для фоновой темы.

## Комикс закончен. `skipped` = игрок нажал Esc/Start.
signal finished(skipped: bool)
## Начался новый шаг: сменилась картинка кадра.
signal step_changed(page: int, panel: int, step: int, data: Dictionary)
## Историческое имя того же события: на него подписаны тесты и будущая озвучка.
signal step_started(page: int, panel: int, step: int, data: Dictionary)
## Открылся новый кадр.
signal panel_started(page: int, panel: int, title: String)
## Открылась новая страница. `bgm_hint` — тема музыки из JSON страницы.
signal page_started(page: int, title: String)

const COMIC_PATH := "res://data/narrative/comic.json"
const ART_DIR := "res://assets/comic/"
## Дизайн-пространство страницы: масштабируется под окно целиком.
const DESIGN_SIZE := Vector2(1600.0, 900.0)
const ART_WIDTH := 480
const ART_HEIGHT := 270
## Отступ от рамки кадра до арта и от страницы до её краёв.
const FRAME_PADDING := 8
const PAGE_PADDING := 12
## Зазор между кадрами внутри раскладки.
const FRAME_GAP := 16
const FADE_OUT := 0.3
const FADE_OUT_SKIP := 0.16
const PANEL_FADE := 0.22
const STEP_FADE := 0.20
const PAGE_SLIDE := 0.35
## Пауза перед открытием следующего кадра: после последней реплики кадра
## игрок либо нажимает «далее», либо ждёт пять секунд.
const PANEL_HOLD := 5.0
## Боковые отступы PageHost (offset_left/offset_right в intro_comic.tscn).
const PAGE_SIDE_MARGIN := 16.0
## Ширина речевого облачка от ширины арта и отступ от края.
const BUBBLE_WIDTH_RATIO := 0.52
const BUBBLE_MARGIN := 12.0
## Высота строки имени говорящего, внутренние отступы плашки и запас на
## межстрочный интервал при расчёте высоты облачка.
const NAME_BLOCK_H := 17.0
const MARGIN_V := 17.0
const TEXT_RESERVE_SLACK := 10.0
## Размеры шрифта реплики от большего к меньшему: если облачко не помещается
## по высоте, шрифт понижается ступенью.
const BUBBLE_FONT_SIZES: Array[int] = [15, 14, 13, 12]

## Пресеты раскладки: строки сверху вниз, в строке — доли ширины кадров.
## `two_stacked` — два горизонтальных кадра друг над другом, верхний крупнее.
## `max_payne_mix` — широкий кадр сверху, под ним два равных.
const LAYOUTS := {
	"single": {"rows": [[1.0]]},
	"two_stacked": {"rows": [[1.0], [1.0]], "row_ratios": [1.3, 1.0]},
	"two_split": {"rows": [[1.2, 1.0]]},
	## Два кадра во всю высоту, асимметрия 55 / 45.
	"side_by_side": {"rows": [[1.22, 1.0]]},
	"max_payne_mix": {"rows": [[1.0], [1.0, 1.0]], "row_ratios": [1.55, 1.0]},
}
const DEFAULT_LAYOUT := "two_stacked"

@onready var _root: Control = $Root
@onready var _stage: Control = $Root/Stage
@onready var _page_host: Control = $Root/Stage/PageHost

## Control-страницы.
var _pages: Array = []
## Заголовок, подсказка музыки и имя раскладки по странице.
var _titles: Array = []
var _bgm: Array = []
var _layouts: Array = []
## По странице: массив Control-кадров.
var _frames: Array = []
## По странице: по кадру — {picture, art, panel_index, steps}.
var _refs: Array = []
## По странице: по кадру — массив шагов {index, voice_id, sfx_id, text, bgm_hint}.
var _steps: Array = []

var _page_index := 0
var _local_panel := 0
var _step_index := 0
var _opened_panels := 0
var _steps_shown := 0
var _playing := false
var _finishing := false
var _tween: Tween = null
## Реплики кадра кончились: ждём клик или PANEL_HOLD секунд.
var _awaiting_panel := false
var _hold_tween: Tween = null


func _ready() -> void:
	_build()
	_root.visible = false
	_root.modulate.a = 0.0
	get_viewport().size_changed.connect(_layout_stage)
	_layout_stage()


func _layout_stage() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var factor := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)
	_stage.scale = Vector2(factor, factor)
	_stage.position = (viewport_size - DESIGN_SIZE * factor) * 0.5


# ---------------------------------------------------------------- публичный API

## Запуск с первой страницы и первого кадра.
func play() -> void:
	if _pages.is_empty():
		_finish(false, false)
		return
	_kill_tween()
	_playing = true
	_finishing = false
	_awaiting_panel = false
	_kill_hold()
	_page_index = 0
	_local_panel = 0
	_step_index = 0
	_opened_panels = 0
	_steps_shown = 0
	for i in range(_pages.size()):
		# Кадры появляются по очереди, но свои места в раскладке держат сразу:
		# `visible = false` выкинул бы кадр из контейнера и соседний растянулся
		# бы на всю ширину, а при появлении всё бы прыгнуло.
		for frame in _frames[i]:
			var node := frame as Control
			node.visible = true
			node.modulate.a = 0.0
		_reset_panel_text(i)
		var page := _pages[i] as Control
		page.visible = i == 0
		page.position = Vector2.ZERO
	_root.visible = true
	_root.modulate.a = 1.0
	page_started.emit(0, str(_bgm[0]) if not _bgm.is_empty() else "")
	_open_panel(0, 0, true)
	_update_header()


## Следующий шаг-картинка, следующий кадр, страница или финиш.
## После последней реплики кадра новый кадр не выезжает мгновенно:
## сначала PANEL_HOLD секунд покоя, которую прерывает нажатие.
func advance() -> void:
	if not _playing or _finishing:
		return
	if _awaiting_panel:
		_open_next_panel()
		return
	var steps: Array = _steps[_page_index][_local_panel]
	if _step_index + 1 < steps.size():
		_step_index += 1
		_show_step()
		return
	if _has_more_panels():
		_begin_panel_hold()
		return
	_finish(false)


## Признак, что за текущим кадром есть продолжение.
func _has_more_panels() -> bool:
	if _local_panel + 1 < (_frames[_page_index] as Array).size():
		return true
	return _page_index + 1 < _pages.size()


## Пауза перед следующим кадром. Tween умирает вместе со сценой, поэтому
## свободный экземпляр не «доживает» до открытия следующего кадра.
func _begin_panel_hold() -> void:
	if _awaiting_panel:
		return
	_awaiting_panel = true
	_kill_hold()
	_hold_tween = create_tween()
	_hold_tween.tween_interval(PANEL_HOLD)
	_hold_tween.tween_callback(_open_next_panel)


## Открыть следующий кадр или страницу. Сбрасывает ожидание и гасит таймер.
func _open_next_panel() -> void:
	_awaiting_panel = false
	_kill_hold()
	var frames: Array = _frames[_page_index]
	if _local_panel + 1 < frames.size():
		_open_panel(_page_index, _local_panel + 1, true)
		return
	if _page_index + 1 < _pages.size():
		_go_to_page(_page_index + 1)
		return
	_finish(false)


func _kill_hold() -> void:
	if _hold_tween != null and _hold_tween.is_valid():
		_hold_tween.kill()
	_hold_tween = null


## Пропустить весь комикс.
func skip() -> void:
	if not _playing or _finishing:
		return
	_finish(true)


func is_playing() -> bool:
	return _playing


## Реплики кадра кончились и ждём клик или PANEL_HOLD секунд.
func is_awaiting_panel() -> bool:
	return _awaiting_panel


func panel_count() -> int:
	var total := 0
	for frames in _frames:
		total += (frames as Array).size()
	return total


## Сколько кадров уже открыто.
func visible_panels() -> int:
	return _opened_panels


## Сколько шагов-картинок уже показано на весь комикс.
func steps_visible() -> int:
	return _steps_shown


func step_count() -> int:
	var total := 0
	for page_steps in _steps:
		for panel_steps in page_steps:
			total += (panel_steps as Array).size()
	return total


func current_panel() -> int:
	return _local_panel


## Номер текущего шага внутри кадра (1-based).
func current_step() -> int:
	return _step_index + 1


func current_panel_steps() -> int:
	if _page_index < 0 or _page_index >= _steps.size():
		return 0
	var frames: Array = _steps[_page_index]
	if _local_panel < 0 or _local_panel >= frames.size():
		return 0
	return (frames[_local_panel] as Array).size()


func panel_steps(page: int, panel: int) -> Array:
	if page < 0 or page >= _steps.size():
		return []
	var frames: Array = _steps[page]
	if panel < 0 or panel >= frames.size():
		return []
	return (frames[panel] as Array).duplicate(true)


func current_step_data() -> Dictionary:
	if _page_index < 0 or _page_index >= _steps.size():
		return {}
	var frames: Array = _steps[_page_index]
	if _local_panel < 0 or _local_panel >= frames.size():
		return {}
	var steps: Array = frames[_local_panel]
	if _step_index < 0 or _step_index >= steps.size():
		return {}
	return (steps[_step_index] as Dictionary).duplicate(true)


func page_index() -> int:
	return _page_index


func page_count() -> int:
	return _pages.size()


## Область арта текущего кадра — для тестов и отладки вёрстки.
func current_art_rect() -> Rect2:
	var art := _current_art()
	return art.get_global_rect() if art != null else Rect2()


## Раскладка страницы из JSON: `two_stacked`, `two_split`, `max_payne_mix`, `single`.
func page_layout(page: int = -1) -> String:
	var index := _page_index if page < 0 else page
	if index < 0 or index >= _layouts.size():
		return DEFAULT_LAYOUT
	return str(_layouts[index])


# ------------------------------------------------------------------- внутреннее

func _build() -> void:
	var db := NarrativeData.load_json(COMIC_PATH)
	var raw = db.get("pages", [])
	var pages: Array = raw if typeof(raw) == TYPE_ARRAY else []
	for i in range(pages.size()):
		var page_data = pages[i]
		if typeof(page_data) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = page_data
		_titles.append(str(data.get("title", "")))
		_bgm.append(str(data.get("bgm_hint", "")))
		var page := _build_page(data)
		_page_host.add_child(page)
		_pages.append(page)


func _build_page(data: Dictionary) -> Control:
	_frames.append([])
	_steps.append([])
	_refs.append([])
	_layouts.append(str(data.get("layout", DEFAULT_LAYOUT)))

	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.clip_contents = true
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.visible = false
	page.add_child(_build_page_background())

	var padding := MarginContainer.new()
	padding.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	padding.add_theme_constant_override("margin_left", PAGE_PADDING)
	padding.add_theme_constant_override("margin_top", PAGE_PADDING)
	padding.add_theme_constant_override("margin_right", PAGE_PADDING)
	padding.add_theme_constant_override("margin_bottom", PAGE_PADDING)
	padding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(padding)

	var raw = data.get("panels", [])
	var panels: Array = raw if typeof(raw) == TYPE_ARRAY else []
	var layout_name := str(data.get("layout", DEFAULT_LAYOUT))
	var spec: Dictionary = LAYOUTS.get(layout_name, LAYOUTS[DEFAULT_LAYOUT])
	var row_ratios: Array = spec.get("row_ratios", [])
	var role_rows := _layout_rows(layout_name, panels.size())
	var layout_root := _build_rows(role_rows, row_ratios)
	padding.add_child(layout_root)

	var frames: Array = _frames[_frames.size() - 1]
	var page_steps: Array = _steps[_steps.size() - 1]
	var page_refs: Array = _refs[_refs.size() - 1]
	var row_index := 0
	var col_index := 0
	for j in range(panels.size()):
		var item = panels[j]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		# Переходим на следующую строку, когда в текущей кончились места.
		while row_index < role_rows.size() \
				and col_index >= (role_rows[row_index] as Array).size():
			row_index += 1
			col_index = 0
		if row_index >= role_rows.size():
			break
		var panel_data: Dictionary = item
		var refs: Dictionary = {}
		var frame := _build_frame(panel_data, refs)
		# Кадр кладём прямо в строку: промежуточный Control не передаёт
		# контейнеру минимальный размер ребёнка.
		var row := layout_root.get_child(row_index) as Container
		frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		frame.size_flags_stretch_ratio = float(
			(role_rows[row_index] as Array)[col_index])
		row.add_child(frame)
		col_index += 1
		frames.append(frame)
		page_refs.append(refs)
		page_steps.append(_build_steps(panel_data))
	return page


## Строки раскладки: для каждой строки список долей ширины кадров.
## Пресет рассчитан на своё число кадров; если кадров меньше, лишние места
## убираются, чтобы вместо пустой ячейки кадр занимал её площадь.
func _layout_rows(layout: String, panels: int) -> Array:
	if panels <= 1:
		return [[1.0]]
	if layout == "max_payne_mix":
		# Широкий кадр + два под ним; при двух кадрах — верх и узкая подпись,
		# чтобы сохранить асимметрию пресета, а не две равные полосы.
		return [[1.0], [1.0, 1.0]] if panels >= 3 else [[1.0], [1.0]]
	if layout == "two_split" or layout == "side_by_side":
		return [[1.0, 1.0]]
	var spec: Dictionary = LAYOUTS.get(layout, LAYOUTS[DEFAULT_LAYOUT])
	var rows: Array = (spec["rows"] as Array).duplicate(true)
	var total := 0
	for row in rows:
		total += (row as Array).size()
	# Лишние места убираем из последней многокадровой строки.
	while total > panels:
		var trimmed := false
		for i in range(rows.size() - 1, -1, -1):
			var row: Array = rows[i]
			if row.size() > 1:
				row.remove_at(row.size() - 1)
				total -= 1
				trimmed = true
				break
		if not trimmed:
			break
	while total < panels:
		(rows[rows.size() - 1] as Array).append(1.0)
		total += 1
	return rows


## Строки страницы: по вертикали, кадры кладутся в них по горизонтали.
## `row_ratios` задаёт высоту строк (верхний кадр two_stacked крупнее).
func _build_rows(rows: Array, row_ratios: Array) -> VBoxContainer:
	var root := VBoxContainer.new()
	root.name = "Layout"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", FRAME_GAP)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for i in range(rows.size()):
		var row := HBoxContainer.new()
		row.name = "Row%d" % i
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", FRAME_GAP)
		if i < row_ratios.size():
			row.size_flags_stretch_ratio = float(row_ratios[i])
		root.add_child(row)
	return root


## Живой фон страницы: деликатная сетка и виньетка поверх заливки.
func _build_page_background() -> Control:
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var texture := TextureRect.new()
	texture.name = "PageTexture"
	texture.texture = _make_page_background()
	texture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture.stretch_mode = TextureRect.STRETCH_SCALE
	texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(texture)
	return layer


## Карточка кадра: толстая контрастная рамка с тенью, внутри — арт.
func _build_frame(panel: Dictionary, refs: Dictionary) -> PanelContainer:
	var index := int(panel.get("index", 0))
	var frame := PanelContainer.new()
	frame.add_to_group("comic_frame")
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.clip_contents = true
	frame.add_theme_stylebox_override("panel", _frame_style())

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", FRAME_PADDING)
	margin.add_theme_constant_override("margin_top", FRAME_PADDING)
	margin.add_theme_constant_override("margin_right", FRAME_PADDING)
	margin.add_theme_constant_override("margin_bottom", FRAME_PADDING)
	frame.add_child(margin)

	# Арт заполняет карточку, поверх него — плашки реплик. `clip_contents`
	# у арта держит облачка внутри кадра при любой раскладке.
	var art := Control.new()
	art.add_to_group("comic_art")
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(art)

	var picture := TextureRect.new()
	picture.name = "Picture"
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.texture = _panel_step_texture(index, 0)
	art.add_child(picture)

	# Слой хвостов идёт ПЕРВЫМ среди плашек: облачка, добавленные позже,
	# перекрывают основание хвоста своим фоном.
	var tails := preload("res://scenes/ui/comic_bubble_tail.gd").new()
	tails.name = "Tails"
	art.add_child(tails)

	var built: Dictionary = _build_plaques(panel.get("plaques", []))
	for node in (built["nodes"] as Array):
		art.add_child(node)

	refs["art"] = art
	refs["picture"] = picture
	refs["tails"] = tails
	refs["panel_index"] = index
	refs["panel_title"] = str(panel.get("title", ""))
	refs["bubbles"] = built["nodes"]
	refs["labels"] = built["labels"]
	refs["styles"] = built["styles"]
	refs["boxes"] = built["boxes"]
	refs["anchors"] = built["anchors"]
	refs["full_texts"] = built["full_texts"]
	return frame


## Шаги кадра — по одному предложению каждой плашки, в порядке `plaques`.
## Одно нажатие показывает ровно одно предложение: прежняя строка гаснет,
## новая появляется. Картинка шага берётся из `panel_XX_N.png`, если она есть;
## иначе кадр остаётся на базовом арте.
func _build_steps(panel: Dictionary) -> Array:
	var index := int(panel.get("index", 0))
	var picture_count := maxi(1, _step_texture_count(index))
	var raw_plaques = panel.get("plaques", [])
	if typeof(raw_plaques) != TYPE_ARRAY:
		return []
	var plaques: Array = raw_plaques
	var out: Array = []
	for i in range(plaques.size()):
		var item = plaques[i]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var plaque: Dictionary = item
		var sentences := _split_sentences(NarrativeData.line_text(plaque))
		# Текст накапливается: каждое нажатие дописывает предложение к уже
		# показанному, а не заменяет его. `new_text` — только новый фрагмент.
		var accumulated := ""
		for s in range(sentences.size()):
			var piece: String = sentences[s]
			accumulated = piece if accumulated.is_empty() else accumulated + " " + piece
			out.append({
				"index": out.size(),
				"kind": str(plaque.get("kind", "line")),
				"text": accumulated,
				"new_text": piece,
				"voice_id": str(plaque.get("voice_id", "")),
				"sfx_id": str(plaque.get("sfx_id", "")),
				"bgm_hint": "",
				"plaque": i,
				# Шаги-картинки подхватываются только при наличии extra PNG.
				"picture": mini(out.size(), picture_count - 1),
			})
	return out


## Режем на предложения по . ! ? … с сохранением знаков; внутри парных кавычек
## («…», „…“) не рвём, чтобы цитата не разваливалась на обрубки.
func _split_sentences(text: String) -> Array:
	var out: Array = []
	var current := ""
	var length := text.length()
	var quote_depth := 0
	for i in range(length):
		var ch := text[i]
		current += ch
		if ch == "«" or ch == "„":
			quote_depth += 1
		elif ch == "»" or ch == "“":
			quote_depth = maxi(0, quote_depth - 1)
		if ch == "." or ch == "!" or ch == "?" or ch == "…":
			if quote_depth > 0:
				continue
			var next_index := i + 1
			var is_boundary := next_index >= length
			if not is_boundary:
				var next_char := text[next_index]
				is_boundary = next_char == " " or next_char == "\n" or next_char == "\t"
			if is_boundary and next_index < length and text[next_index] == "…":
				is_boundary = false
			if is_boundary:
				var piece := current.strip_edges()
				if not piece.is_empty():
					out.append(piece)
				current = ""
	var tail := current.strip_edges()
	if not tail.is_empty():
		out.append(tail)
	if out.is_empty():
		out.append(text.strip_edges())
	return out


# ------------------------------------------------------------------- плашки

## Плашки кадра. Речевые реплики с координатой рта получают облачко и хвост;
## мысли и голос из динамика — прямоугольную подложку без хвоста.
func _build_plaques(raw) -> Dictionary:
	var nodes: Array = []
	var labels: Array = []
	var styles: Array = []
	var boxes: Array = []
	var anchors: Array = []
	var full_texts: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return {"nodes": nodes, "labels": labels, "styles": styles,
			"boxes": boxes, "anchors": anchors, "full_texts": full_texts}
	var plaques: Array = raw
	for i in range(plaques.size()):
		var item = plaques[i]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var plaque: Dictionary = item
		var kind := str(plaque.get("kind", "line"))
		var bubble := _build_bubble(plaque, kind)
		var node := bubble["node"] as Control
		node.modulate.a = 0.0
		nodes.append(node)
		labels.append(bubble["label"])
		styles.append(kind)
		boxes.append(str(plaque.get("box", "bottom-left")))
		anchors.append(_tail_anchor(plaque))
		full_texts.append(bubble["full_text"])
	return {"nodes": nodes, "labels": labels, "styles": styles,
		"boxes": boxes, "anchors": anchors, "full_texts": full_texts}


## Координата острия хвоста в долях арта или Vector2(-1, -1), если хвоста нет.
func _tail_anchor(plaque: Dictionary) -> Vector2:
	var raw = plaque.get("tail", null)
	if typeof(raw) != TYPE_ARRAY:
		return Vector2(-1.0, -1.0)
	var arr: Array = raw
	if arr.size() < 2:
		return Vector2(-1.0, -1.0)
	var x = arr[0]
	var y = arr[1]
	if typeof(x) != TYPE_FLOAT and typeof(x) != TYPE_INT:
		return Vector2(-1.0, -1.0)
	if typeof(y) != TYPE_FLOAT and typeof(y) != TYPE_INT:
		return Vector2(-1.0, -1.0)
	return Vector2(clampf(float(x), 0.0, 1.0), clampf(float(y), 0.0, 1.0))


## Облачко реплики: рамка, имя говорящего и текст, который меняется по шагам.
func _build_bubble(plaque: Dictionary, kind: String) -> Dictionary:
	var who := str(plaque.get("who", ""))
	var accent := _speaker_color(who)
	var is_speech := kind == "line" and _tail_anchor(plaque).x >= 0.0
	var full_text := NarrativeData.line_text(plaque)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _bubble_style(kind, accent, is_speech))

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 9)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	margin.add_child(column)

	var name_label := Label.new()
	name_label.text = NarrativeData.speaker_name(plaque)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_color_override("font_color", accent)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(name_label)

	var text_label := Label.new()
	text_label.text = ""
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.add_theme_font_size_override("font_size", BUBBLE_FONT_SIZES[0])
	text_label.add_theme_color_override("font_color", Color(0.93, 0.96, 1.0))
	text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(text_label)
	return {"node": panel, "label": text_label, "full_text": full_text}


## Сбросить реплики кадра (или всей страницы): пустой текст, скрытые плашки.
## Вызывается при открытии кадра и на старте комикса — старые строки не «протекают».
func _reset_panel_text(page_i: int, panel_i: int = -1) -> void:
	if page_i < 0 or page_i >= _refs.size():
		return
	var page_refs: Array = _refs[page_i]
	var from_index := 0
	var to_index := page_refs.size()
	if panel_i >= 0:
		from_index = panel_i
		to_index = panel_i + 1
	for i in range(from_index, to_index):
		if i >= page_refs.size():
			continue
		var refs: Dictionary = page_refs[i]
		for label in (refs.get("labels", []) as Array):
			var text_label := label as Label
			if text_label != null:
				text_label.text = ""
		for node in (refs.get("bubbles", []) as Array):
			var control := node as Control
			if control != null:
				control.visible = false
				control.modulate.a = 0.0
		var tails = refs.get("tails")
		if tails != null:
			(tails as Node).call("clear_segments")


## Оставить видимой ровно одну плашку кадра и выставить ей текст шага.
## Реплики идут по одному предложению: прежняя строка гаснет, новая появляется.
func _show_only_plaque(refs: Dictionary, plaque_index: int, text: String) -> void:
	var bubbles: Array = refs.get("bubbles", [])
	var labels: Array = refs.get("labels", [])
	for i in range(bubbles.size()):
		var node := bubbles[i] as Control
		if node == null:
			continue
		var active := i == plaque_index
		node.visible = active
		node.modulate.a = 1.0 if active else 0.0
		if not active:
			continue
		var label := labels[i] as Label if i < labels.size() else null
		if label != null:
			label.text = text
	_layout_bubbles(refs)


## Расставить облачка по области арта и пересобрать хвосты. Высоту считаем по
## полному тексту реплики, поэтому появление второго предложения не меняет
## размер плашки и не сдвигает соседей.
##
## Первый кадр страницы ставится в том же кадре, что и сборка: контейнеры ещё
## не посчитали размер арта (`size` нулевой), поэтому расчёт откладывается на
## следующий кадр — иначе облачко остаётся нулевым и невидимым.
func _layout_bubbles(refs: Dictionary) -> void:
	var art := refs.get("art") as Control
	if art == null:
		return
	if art.size.x <= 1.0 or art.size.y <= 1.0:
		_layout_bubbles_later.call_deferred(refs)
		return
	var art_size := art.size
	var nodes: Array = refs.get("bubbles", [])
	var boxes: Array = refs.get("boxes", [])
	var anchors: Array = refs.get("anchors", [])
	var styles: Array = refs.get("styles", [])
	var labels: Array = refs.get("labels", [])
	var full_texts: Array = refs.get("full_texts", [])
	var segments: Array = []
	var placed: Array = []
	var max_h := art_size.y - 2.0 * BUBBLE_MARGIN
	for i in range(nodes.size()):
		var node := nodes[i] as Control
		if node == null:
			continue
		var label := labels[i] as Label if i < labels.size() else null
		var kind := str(styles[i]) if i < styles.size() else "line"
		var anchor: Vector2 = anchors[i]
		var speech := kind == "line" and anchor.x >= 0.0
		var bubble_w := art_size.x * BUBBLE_WIDTH_RATIO if speech \
			else art_size.x - 2.0 * BUBBLE_MARGIN
		# Плашка, получившая текст, должна быть видна: `modulate.a` снимаем
		# здесь же, чтобы первый шаг не остался прозрачным до layout-прохода.
		if label != null and not str(label.text).is_empty():
			node.modulate.a = 1.0
		var inner_w := maxf(60.0, bubble_w - 28.0)
		var source_text := str(full_texts[i]) if i < full_texts.size() else ""
		var bubble_h := max_h
		if label != null and not source_text.is_empty():
			bubble_h = _fit_bubble_font_for(label, source_text, inner_w, max_h)
		node.custom_minimum_size = Vector2(bubble_w, bubble_h)
		node.size = Vector2(bubble_w, bubble_h)
		var pos := _bubble_position(str(boxes[i]), art_size,
			Vector2(bubble_w, bubble_h))
		pos = _avoid_overlap(pos, Vector2(bubble_w, bubble_h), placed, art_size)
		placed.append(Rect2(pos, Vector2(bubble_w, bubble_h)))
		node.position = pos
		if anchor.x < 0.0:
			continue
		segments.append({
			"anchor": Vector2(anchor.x * art_size.x, anchor.y * art_size.y),
			"rect": Rect2(pos, Vector2(bubble_w, bubble_h)),
			"color": _bubble_fill(kind),
		})
	var tails = refs.get("tails")
	if tails != null:
		(tails as Node).call("set_segments", segments)


## Понижаем шрифт реплики, пока облачко не влезет в `max_h`.
func _fit_bubble_font_for(label: Label, full_text: String, inner_w: float,
		max_h: float) -> float:
	var chrome := NAME_BLOCK_H + MARGIN_V + TEXT_RESERVE_SLACK
	for size in BUBBLE_FONT_SIZES:
		label.add_theme_font_size_override("font_size", size)
		var text_h := _text_height(label, full_text, inner_w)
		var total := chrome + text_h
		if total <= max_h:
			label.custom_minimum_size = Vector2(inner_w, text_h)
			return total
	label.add_theme_font_size_override(
		"font_size", BUBBLE_FONT_SIZES[BUBBLE_FONT_SIZES.size() - 1])
	var tight := maxf(1.0, max_h - chrome)
	label.custom_minimum_size = Vector2(inner_w, tight)
	return max_h


## Высота автопереносимого текста по метрикам шрифта.
func _text_height(label: Label, text: String, width: float) -> float:
	if text.is_empty():
		return 0.0
	var font := label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var font_size := label.get_theme_font_size("font_size")
	if font_size <= 0:
		font_size = ThemeDB.fallback_font_size
	var line_height := font.get_height(font_size)
	if line_height <= 0.0:
		return 0.0
	var span := font.get_multiline_string_size(
		text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size).y
	return float(maxi(1, int(roundf(span / line_height)))) * line_height


## Разводим облачка, которые иначе перекроют друг друга. Если над соседом
## места нет — уводим вниз, но не за нижний край кадра; в крайнем случае
## сдвигаем по горизонтали.
func _avoid_overlap(pos: Vector2, bubble: Vector2, placed: Array,
		art_size: Vector2) -> Vector2:
	var rect := Rect2(pos, bubble)
	for raw in placed:
		var other: Rect2 = raw
		if not rect.intersects(other, true):
			continue
		var above := other.position.y - bubble.y - 8.0
		var below := other.end.y + 8.0
		if above >= BUBBLE_MARGIN:
			pos.y = above
		elif below + bubble.y <= art_size.y - BUBBLE_MARGIN:
			pos.y = below
		else:
			pos.x = clampf(other.end.x + 8.0, BUBBLE_MARGIN,
				maxf(BUBBLE_MARGIN, art_size.x - bubble.x - BUBBLE_MARGIN))
		rect = Rect2(pos, bubble)
	return pos


func _bubble_position(box: String, art_size: Vector2, bubble: Vector2) -> Vector2:
	var left := BUBBLE_MARGIN
	var right := art_size.x - bubble.x - BUBBLE_MARGIN
	var bottom := art_size.y - bubble.y - BUBBLE_MARGIN
	var top := BUBBLE_MARGIN
	match box:
		"bottom-right":
			return Vector2(right, bottom)
		"top-left":
			return Vector2(left, top)
		"top-right":
			return Vector2(right, top)
		"center":
			return Vector2((art_size.x - bubble.x) * 0.5, (art_size.y - bubble.y) * 0.5)
		_:
			return Vector2(left, bottom)


func _speaker_color(who: String) -> Color:
	if who == "courier":
		return Color("#FF6B7A")
	return NarrativeData.speaker_color(who)


func _bubble_fill(kind: String) -> Color:
	if kind == "thought":
		return Color(0.031, 0.043, 0.078, 0.94)
	return Color(0.063, 0.082, 0.129, 0.97)


## Речевое облачко — скруглённый прямоугольник; мысль и динамик — подложка
## без рамки, чтобы не спорить с рисунком.
func _bubble_style(kind: String, accent: Color, speech: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = _bubble_fill(kind)
	if speech:
		style.set_corner_radius_all(10)
		style.border_width_left = 2
		style.border_width_top = 2
		style.border_width_right = 2
		style.border_width_bottom = 2
		style.border_color = Color(0.94, 0.96, 1.0, 0.86)
	else:
		style.set_corner_radius_all(0)
		style.border_width_left = 0
		style.border_width_top = 0
		style.border_width_right = 0
		style.border_width_bottom = 0
	return style


## Сколько картинок-шагов у кадра: базовый + пронумерованные подряд.
func _step_texture_count(index: int) -> int:
	var count := 0
	if ResourceLoader.exists(ART_DIR + "panel_%02d_base.png" % index) \
			or ResourceLoader.exists(ART_DIR + "panel_%02d.png" % index):
		count = 1
	var step := 1
	while ResourceLoader.exists(ART_DIR + "panel_%02d_%d.png" % [index, step]):
		count = step + 1
		step += 1
	return count


## Открыть кадр: сбросить картинку на первый шаг, показать и проявить.
func _open_panel(page_i: int, panel_i: int, animate: bool) -> void:
	if page_i < 0 or page_i >= _frames.size():
		return
	var frames: Array = _frames[page_i]
	if panel_i < 0 or panel_i >= frames.size():
		return
	_page_index = page_i
	_local_panel = panel_i
	_step_index = 0
	_opened_panels += 1
	# Новый кадр пришёл — ожидание предыдущего больше не актуально.
	_awaiting_panel = false
	_kill_hold()
	# Кадр открывается в своей очереди: реплики предыдущего уже показаны,
	# поэтому страница заполняется постепенно, а не показывает всё сразу.
	_reset_panel_text(page_i, panel_i)
	_set_picture(page_i, panel_i, 0)
	var frame := frames[panel_i] as Control
	if animate:
		_fade_in_later(frame, 0.0, PANEL_FADE)
	else:
		_show_now(frame)
	panel_started.emit(page_i, panel_i, _panel_title(page_i, panel_i))
	_show_step(animate)
	_update_header()


func _layout_bubbles_later(refs: Dictionary) -> void:
	await get_tree().process_frame
	var art := refs.get("art") as Control
	if art == null or art.size.x <= 1.0 or art.size.y <= 1.0:
		return
	_layout_bubbles(refs)


## Показать шаг: одно предложение реплики. Видима только плашка этого шага —
## прежняя строка гаснет, новая появляется на её месте.
func _show_step(animate: bool = true) -> void:
	var steps: Array = _steps[_page_index][_local_panel]
	if _step_index < 0 or _step_index >= steps.size():
		return
	var step: Dictionary = steps[_step_index]
	var picture_index := int(step.get("picture", 0))
	var art := _current_art()
	if art != null and animate and picture_index > 0:
		_fade_picture(art)
	_set_picture(_page_index, _local_panel, picture_index)
	var page_refs: Array = _refs[_page_index]
	if _local_panel < page_refs.size():
		var refs: Dictionary = page_refs[_local_panel]
		_show_only_plaque(refs, int(step.get("plaque", -1)),
			str(step.get("text", "")))
		# Подстраховка: если плашку включили до layout-прохода, раскладка
		# повторится на следующем кадре.
		if (refs.get("art") as Control).size.x <= 1.0:
			_layout_bubbles_later.call_deferred(refs)
	_steps_shown += 1
	step_changed.emit(_page_index, _local_panel, _step_index, step.duplicate(true))
	step_started.emit(_page_index, _local_panel, _step_index, step.duplicate(true))


## Мягкий переход картинки: короткое затемнение кадра и обратно.
func _fade_picture(art: Control) -> void:
	var tween := create_tween()
	tween.tween_property(art, "modulate:a", 0.55, STEP_FADE * 0.35)
	tween.tween_property(art, "modulate:a", 1.0, STEP_FADE * 0.65)


func _set_picture(page_i: int, panel_i: int, step: int) -> void:
	if page_i < 0 or page_i >= _refs.size():
		return
	var page_refs: Array = _refs[page_i]
	if panel_i < 0 or panel_i >= page_refs.size():
		return
	var refs: Dictionary = page_refs[panel_i]
	var picture := refs.get("picture") as TextureRect
	if picture == null:
		return
	picture.texture = _panel_step_texture(int(refs.get("panel_index", 0)), step)


func _reset_panel_picture(page_i: int) -> void:
	if page_i < 0 or page_i >= _refs.size():
		return
	var page_refs: Array = _refs[page_i]
	for i in range(page_refs.size()):
		_set_picture(page_i, i, 0)


func _current_art() -> Control:
	if _page_index < 0 or _page_index >= _refs.size():
		return null
	var page_refs: Array = _refs[_page_index]
	if _local_panel < 0 or _local_panel >= page_refs.size():
		return null
	return (page_refs[_local_panel] as Dictionary).get("art") as Control


func _panel_title(page_i: int, panel_i: int) -> String:
	if page_i < 0 or page_i >= _refs.size():
		return ""
	var page_refs: Array = _refs[page_i]
	if panel_i < 0 or panel_i >= page_refs.size():
		return ""
	return str((page_refs[panel_i] as Dictionary).get("panel_title", ""))


## Картинка шага: сначала `_<step>`, затем откат к base и к обычному PNG.
func _panel_step_texture(index: int, step: int) -> Texture2D:
	var current := step + 1
	while current >= 1:
		var path := ART_DIR + "panel_%02d_%d.png" % [index, current]
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is Texture2D:
				return res
		current -= 1
	var base_path := ART_DIR + "panel_%02d_base.png" % index
	if ResourceLoader.exists(base_path):
		return load(base_path) as Texture2D
	return _panel_texture(index)


func _make_page_background() -> ImageTexture:
	var width := int(DESIGN_SIZE.x)
	var height := int(DESIGN_SIZE.y)
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	var base := Color("#05070F")
	var line := Color(0.0, 0.898, 1.0, 0.045)
	var warm := Color(1.0, 0.667, 0.0, 0.035)
	var cx := float(width) * 0.5
	var cy := float(height) * 0.5
	for y in range(height):
		for x in range(width):
			var color := base
			# Диагональная полутоновая сетка: две серии тонких линий.
			if (x + y) % 34 < 2 or (x - y + height) % 34 < 2:
				color = base.lerp(line, 0.55)
			# Виньетка: края чуть темнее центра.
			var dx := (float(x) - cx) / cx
			var dy := (float(y) - cy) / cy
			var vignette := clampf((sqrt(dx * dx + dy * dy) - 0.55) * 0.55, 0.0, 0.45)
			color = color.lerp(Color(0, 0, 0), vignette)
			image.set_pixel(x, y, color)
	# Тёплая полоса-акцент внизу, как «клей» страницы.
	for y in range(height - 3, height):
		for x in range(width):
			image.set_pixel(x, y, image.get_pixel(x, y).lerp(warm, 0.5))
	return ImageTexture.create_from_image(image)


func _goto_empty() -> void:
	pass


func _go_to_page(next_page: int) -> void:
	var current := _pages[_page_index] as Control
	var target := _pages[next_page] as Control
	var width := _page_host.size.x
	target.visible = true
	target.position = Vector2(width, 0.0)
	for frame in _frames[next_page]:
		var node := frame as Control
		node.visible = true
		node.modulate.a = 0.0
	_reset_panel_picture(next_page)
	_page_index = next_page
	_local_panel = 0
	_step_index = 0
	page_started.emit(next_page, str(_bgm[next_page]) if next_page < _bgm.size() else "")
	_open_panel(next_page, 0, true)
	_update_header()

	_kill_tween()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(current, "position:x", -width, PAGE_SLIDE) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(target, "position:x", 0.0, PAGE_SLIDE) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.chain().tween_callback(_hide_page.bind(current))


func _hide_page(page: Control) -> void:
	if is_instance_valid(page):
		page.visible = false
		page.position = Vector2.ZERO


## Служебных подписей в комиксе нет: страница — только кадры и реплики.
## Заголовок и счётчик остались в данных и сигналах, но не выводятся.
func _update_header() -> void:
	pass


func _finish(skipped: bool, animate: bool = true) -> void:
	if _finishing:
		return
	_finishing = true
	_playing = false
	_awaiting_panel = false
	_kill_hold()
	if not animate:
		_root.visible = false
		_root.modulate.a = 0.0
		_finishing = false
		finished.emit(skipped)
		return
	_kill_tween()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", 0.0, FADE_OUT_SKIP if skipped else FADE_OUT)
	_tween.tween_callback(_after_fade.bind(skipped))


func _after_fade(skipped: bool) -> void:
	_tween = null
	_finishing = false
	_root.visible = false
	_root.modulate.a = 0.0
	finished.emit(skipped)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


## Появление после layout-прохода: сначала контейнеры расставляют узлы,
## затем плавно поднимаем `modulate:a`.
func _fade_in_later(node: Control, from_alpha: float, duration: float) -> void:
	if not is_instance_valid(node):
		return
	_kill_fade(node)
	node.modulate.a = from_alpha
	_fade_after_frame.call_deferred(node, duration)


func _fade_after_frame(node: Control, duration: float) -> void:
	await get_tree().process_frame
	if not is_instance_valid(node):
		return
	var tween := create_tween()
	tween.tween_property(node, "modulate:a", 1.0, duration)
	node.set_meta("fade", tween)


func _show_now(node: Control) -> void:
	if not is_instance_valid(node):
		return
	_kill_fade(node)
	node.modulate.a = 1.0


func _kill_fade(node: Control) -> void:
	if not node.has_meta("fade"):
		return
	var tween = node.get_meta("fade")
	if tween is Tween and (tween as Tween).is_valid():
		(tween as Tween).kill()
	node.remove_meta("fade")


func _is_joy_button(event: InputEvent, button: int) -> bool:
	return event is InputEventJoypadButton \
		and (event as InputEventJoypadButton).button_index == button


func _unhandled_input(event: InputEvent) -> void:
	if not _playing or _finishing:
		return
	if not event.is_pressed() or event.is_echo():
		return

	if event.is_action_pressed("ui_cancel") or _is_joy_button(event, JOY_BUTTON_START) \
			or _is_joy_button(event, JOY_BUTTON_B):
		get_viewport().set_input_as_handled()
		skip()
		return
	if event.is_action_pressed("ui_accept") or _is_joy_button(event, JOY_BUTTON_A):
		get_viewport().set_input_as_handled()
		advance()
		return
	if event is InputEventKey:
		var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
		if key == KEY_SPACE or key == KEY_ENTER or key == KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			advance()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
			advance()


# ------------------------------------------------------------------- оформление

## Рамка карточки: толстая светлая обводка + тень, чтобы кадры читались
## как панели комикса, а не как «полосы на чёрном».
func _frame_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.031, 0.04, 0.07, 1.0)
	style.border_width_left = 5
	style.border_width_top = 5
	style.border_width_right = 5
	style.border_width_bottom = 5
	style.border_color = Color(0.93, 0.96, 1.0, 0.92)
	style.shadow_color = Color(0, 0, 0, 0.72)
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 5)
	style.content_margin_left = 0
	style.content_margin_top = 0
	style.content_margin_right = 0
	style.content_margin_bottom = 0
	return style


## Картинка кадра: PNG из assets/comic, иначе процедурная заглушка.
func _panel_texture(index: int) -> Texture2D:
	var path := ART_DIR + "panel_%02d.png" % index
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	return _make_placeholder(index)


func _make_placeholder(index: int) -> ImageTexture:
	var width := ART_WIDTH
	var height := ART_HEIGHT
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color("#05070F"))

	# Диагональная штриховка «печатной» подложки.
	var hatch := Color(0.0, 0.898, 1.0, 0.07)
	var offset := -height
	while offset < width:
		for y in range(height):
			var x := offset + y
			if x >= 0 and x < width:
				image.fill_rect(Rect2i(x, y, 1, 1), hatch)
			if x + 3 >= 0 and x + 3 < width:
				image.fill_rect(Rect2i(x + 3, y, 1, 1), hatch)
		offset += 16

	# Крупные геометрические блоки — у каждого кадра своя композиция.
	var step := index % 4
	image.fill_rect(Rect2i(width / 10 + step * 12, height / 4, width / 4, height / 3),
		Color(0.0, 0.898, 1.0, 0.10))
	image.fill_rect(Rect2i(width - width / 3 - step * 8, height / 2 + 10, width / 4, height / 5),
		Color(1.0, 0.667, 0.0, 0.12))
	# Акцентная полоса и неоновая кромка.
	image.fill_rect(Rect2i(0, height - 26, width, 3), Color("#FFAA00"))
	image.fill_rect(Rect2i(0, 0, 3, height), Color("#00E5FF"))
	return ImageTexture.create_from_image(image)
