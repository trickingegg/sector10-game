class_name IntroComic
extends CanvasLayer

## Интро-комикс: 4 страницы × 2 кадра, непрозрачный оверлей поверх всей игры.
##
## Тексты кадров берутся из res://data/narrative/comic.json (см. NarrativeData).
## Если в res://assets/comic/ лежат panel_01.png … panel_08.png, они подхватываются
## автоматически, иначе рисуется процедурная заглушка — комикс работает из коробки.
##
## КАРТИНКА — ГЛАВНОЕ. Арт занимает всю карточку по ширине в пропорции 16:9
## и никогда не обрезается (`STRETCH_KEEP_ASPECT_CENTERED`). Поле `description`
## в JSON остаётся справочным (ТЗ для художника) и на экран не выводится.
##
## РЕЧЬ — ОБЛАЧКАМИ ПОВЕРХ КАРТИНКИ. Реплики (`kind: line`) рисуются речевым
## облачком с треугольным хвостом, указывающим на говорящего; координата рта
## задаётся в JSON полем `tail: [x, y]` — в долях от размера арта.
## Мысли курьера (`kind: thought`) и голос из динамика (`kind: speaker`)
## облачка не получают: это прямоугольная подложка с затемнением и слабой
## рамкой, без хвоста.
##
## Каждый шаг текста испускает `step_started`, поэтому озвучка и звуковые
## акценты цепляются без правок сцены:
##
##   comic.step_started.connect(func(page, panel, step, data): ...)
##   data.voice_id  — путь к аудиофайлу реплики (пусто по умолчанию)
##   data.sfx_id    — идентификатор звукового акцента (пусто по умолчанию)

## Комикс закончен. `skipped` = игрок нажал Esc/Start.
signal finished(skipped: bool)
## Начался новый шаг текста. `data` — снимок шага (voice_id, sfx_id, text, who…).
signal step_started(page: int, panel: int, step: int, data: Dictionary)
## Открылся новый кадр (до первого шага этого кадра).
signal panel_started(page: int, panel: int, title: String)
## Открылась новая страница (удобная точка старта фоновой музыки страницы).
signal page_started(page: int, title: String)

const COMIC_PATH := "res://data/narrative/comic.json"
const ART_DIR := "res://assets/comic/"
## Дизайн-пространство страницы: растягивается/центрируется под окно целиком,
## поэтому вёрстка не разваливается на любом разрешении.
const DESIGN_SIZE := Vector2(1600.0, 900.0)
## Пропорции кадра комикса. Арт всегда вписывается целиком, без обрезки.
const ART_ASPECT := 16.0 / 9.0
const ART_WIDTH := 480
const ART_HEIGHT := 270
## Отступ от рамки кадра до содержимого.
const FRAME_PADDING := 8
## Отступ страницы от её собственных краёв.
const PAGE_PADDING := 10
const GRID_GAP := 18
const FADE_OUT := 0.3
const FADE_OUT_SKIP := 0.16
const PANEL_FADE := 0.22
const STEP_FADE := 0.18
const PAGE_SLIDE := 0.35
const HINT_TEXT := "[Space / Enter / ЛКМ / A] Далее • [Esc / Start] Пропустить"
## Боковые отступы PageHost (offset_left/offset_right в intro_comic.tscn).
const PAGE_SIDE_MARGIN := 40.0
## content_margin у StyleBoxFlat рамки кадра.
const FRAME_STYLE_MARGIN := 4.0
## Ширина одной колонки: (1500 − 18) / 2 − 8 − 16 = 735.
const COLUMN_WIDTH := ((DESIGN_SIZE.x - 2.0 * PAGE_SIDE_MARGIN - 2.0 * PAGE_PADDING - GRID_GAP) * 0.5 - 2.0 * FRAME_STYLE_MARGIN - 2.0 * FRAME_PADDING)
## Высота области арта — ровно 16:9 от ширины колонки.
const ART_VIEW_HEIGHT := COLUMN_WIDTH / ART_ASPECT
## Высота карточки: арт + внутренние отступы рамки.
const FRAME_HEIGHT := ART_VIEW_HEIGHT + 2.0 * FRAME_PADDING + 2.0 * FRAME_STYLE_MARGIN
## Ширина речевого облачка от ширины арта. Шире — значит ниже, а нам нужно
## влезть в область арта по высоте.
const BUBBLE_WIDTH_RATIO := 0.52
## Отступ облачка от края арта.
const BUBBLE_MARGIN := 12.0
## Высота строки имени говорящего с межстрочным интервалом.
const NAME_BLOCK_H := 17.0
## Вертикальные внутренние отступы плашки (margin_top + margin_bottom + sep).
const MARGIN_V := 17.0
## Размеры шрифта текста реплики от большего к меньшему: если облачко не
## помещается в арт по высоте, шрифт понижается ступенью.
const BUBBLE_FONT_SIZES: Array[int] = [15, 14, 13, 12]
## Запас на межстрочный интервал Label при расчёте высоты облачка.
const TEXT_RESERVE_SLACK := 10.0

@onready var _root: Control = $Root
@onready var _stage: Control = $Root/Stage
@onready var _page_host: Control = $Root/Stage/PageHost
@onready var _page_title: Label = $Root/Stage/PageTitle
@onready var _progress: Label = $Root/Stage/Progress
@onready var _hint: Label = $Root/Stage/Hint

## Control-страницы и Control-кадры внутри них.
var _pages: Array = []
var _titles: Array = []
var _frames: Array = []
## По странице: по кадру — словарь {bubbles, labels, art, tails}.
var _refs: Array = []
## По странице: по кадру — массив шагов {kind, text, new_text, plaque…}.
var _steps: Array = []
var _page_index := 0
var _local_panel := 0
var _step_index := 0
var _opened_panels := 0
var _steps_shown := 0
var _playing := false
var _finishing := false
var _tween: Tween = null


func _ready() -> void:
	_build()
	_hint.text = HINT_TEXT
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
	_page_index = 0
	_local_panel = 0
	_step_index = 0
	_opened_panels = 0
	_steps_shown = 0
	for i in range(_pages.size()):
		for frame in _frames[i]:
			# Кадр никогда не выключается из layout: `visible` у ребёнка
			# контейнера выбрасывает его из сетки, и ячейки пересчитываются.
			var node := frame as Control
			node.visible = true
			node.modulate.a = 0.0
		_reset_panel_text(i)
		var page := _pages[i] as Control
		page.visible = i == 0
		page.position = Vector2.ZERO
	_root.visible = true
	_root.modulate.a = 1.0
	_open_panel(0, 0, true)
	_update_header()


## Следующий шаг, следующий кадр, следующая страница или финиш.
func advance() -> void:
	if not _playing or _finishing:
		return
	var steps: Array = _steps[_page_index][_local_panel]
	if _step_index + 1 < steps.size():
		_step_index += 1
		_show_step()
		return
	var frames: Array = _frames[_page_index]
	if _local_panel + 1 < frames.size():
		_open_panel(_page_index, _local_panel + 1, true)
		return
	if _page_index + 1 < _pages.size():
		_go_to_page(_page_index + 1)
		return
	_finish(false)


## Пропустить весь комикс.
func skip() -> void:
	if not _playing or _finishing:
		return
	_finish(true)


func is_playing() -> bool:
	return _playing


func panel_count() -> int:
	var total := 0
	for frames in _frames:
		total += (frames as Array).size()
	return total


## Сколько кадров уже открыто (совместимый контракт stage4/test_narrative).
func visible_panels() -> int:
	return _opened_panels


## Сколько шагов текста уже раскрыто на весь комикс.
func steps_visible() -> int:
	return _steps_shown


## Сколько шагов текста всего (описания сцены больше нет — только реплики).
func step_count() -> int:
	var total := 0
	for page_steps in _steps:
		for panel_steps in page_steps:
			total += (panel_steps as Array).size()
	return total


## Индекс текущего кадра на его странице (0-based).
func current_panel() -> int:
	return _local_panel


## Номер текущего шага внутри кадра (1-based; 0 — шагов ещё нет).
func current_step() -> int:
	return _step_index + 1


## Сколько шагов в текущем кадре.
func current_panel_steps() -> int:
	if _page_index < 0 or _page_index >= _steps.size():
		return 0
	var frames: Array = _steps[_page_index]
	if _local_panel < 0 or _local_panel >= frames.size():
		return 0
	return (frames[_local_panel] as Array).size()


## Все шаги кадра по индексам (page, panel). Пустой массив, если нет такого кадра.
func panel_steps(page: int, panel: int) -> Array:
	if page < 0 or page >= _steps.size():
		return []
	var frames: Array = _steps[page]
	if panel < 0 or panel >= frames.size():
		return []
	return (frames[panel] as Array).duplicate(true)


## Снимок текущего шага (удобно тестам и звуковым хукам).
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
	if _page_index < 0 or _page_index >= _refs.size():
		return Rect2()
	var page_refs: Array = _refs[_page_index]
	if _local_panel < 0 or _local_panel >= page_refs.size():
		return Rect2()
	var art := (page_refs[_local_panel] as Dictionary).get("art") as Control
	if art == null:
		return Rect2()
	return art.get_global_rect()


## Сколько речевых облачков с хвостом на текущем кадре.
func current_tail_count() -> int:
	if _page_index < 0 or _page_index >= _refs.size():
		return 0
	var page_refs: Array = _refs[_page_index]
	if _local_panel < 0 or _local_panel >= page_refs.size():
		return 0
	var tails = (page_refs[_local_panel] as Dictionary).get("tails")
	if tails == null:
		return 0
	return int((tails as Node).call("segment_count"))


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
		var page := _build_page(data)
		_page_host.add_child(page)
		_pages.append(page)


func _build_page(data: Dictionary) -> Control:
	_frames.append([])
	_steps.append([])
	_refs.append([])

	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.clip_contents = true
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.visible = false

	var padding := MarginContainer.new()
	padding.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	padding.add_theme_constant_override("margin_left", PAGE_PADDING)
	padding.add_theme_constant_override("margin_top", PAGE_PADDING)
	padding.add_theme_constant_override("margin_right", PAGE_PADDING)
	padding.add_theme_constant_override("margin_bottom", PAGE_PADDING)
	padding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(padding)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", GRID_GAP)
	grid.add_theme_constant_override("v_separation", GRID_GAP)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(grid)

	var raw = data.get("panels", [])
	var panels: Array = raw if typeof(raw) == TYPE_ARRAY else []
	var frames: Array = _frames[_frames.size() - 1]
	var page_steps: Array = _steps[_steps.size() - 1]
	var page_refs: Array = _refs[_refs.size() - 1]
	for j in range(panels.size()):
		var item = panels[j]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var panel_data: Dictionary = item
		var refs: Dictionary = {}
		var frame := _build_frame(panel_data, refs)
		# Кадр кладём прямо в GridContainer. Промежуточный Control-слот не умеет
		# сообщать контейнеру минимальный размер ребёнка.
		frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# По вертикали карточка ровно под арт 16:9 и центрируется в ячейке:
		# растягивать её на всю высоту незачем, иначе под картинкой пустота.
		frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		frame.clip_contents = true
		grid.add_child(frame)
		frame.visible = true
		frame.modulate.a = 0.0
		frames.append(frame)
		page_refs.append(refs)
		page_steps.append(_build_steps(panel_data))
	return page


## Карточка кадра: рамка, внутри — арт 16:9 и слой облачков поверх него.
func _build_frame(panel: Dictionary, refs: Dictionary) -> PanelContainer:
	var index := int(panel.get("index", 0))
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.clip_contents = true
	frame.custom_minimum_size = Vector2(0.0, FRAME_HEIGHT)
	frame.add_theme_stylebox_override("panel", _frame_style())

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", FRAME_PADDING)
	margin.add_theme_constant_override("margin_top", FRAME_PADDING)
	margin.add_theme_constant_override("margin_right", FRAME_PADDING)
	margin.add_theme_constant_override("margin_bottom", FRAME_PADDING)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(margin)

	# Область арта — свободный слой фиксированной высоты 16:9. Именно поэтому
	# здесь НЕ AspectRatioContainer: его min-size зависит от детей, и карточка
	# «догоняла» бы layout после каждой смены текста.
	var art := Control.new()
	art.custom_minimum_size = Vector2(0.0, ART_VIEW_HEIGHT)
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art.size_flags_vertical = Control.SIZE_FILL
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(art)

	# Подложка: видна в полях, если картинка не ровно 16:9.
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color("#05070F")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(backdrop)

	# Режим «текст в арте» включается сам по наличию panel_XX_base.png: если
	# художник нарисовал облачко и текст прямо на картинке, оверлей из плашек
	# не нужен — он дал бы дубль текста.
	var text_in_art := _has_base_art(index)

	# Сама картинка — вписывается ЦЕЛИКОМ, без обрезки.
	var texture := TextureRect.new()
	texture.name = "Picture"
	texture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture.texture = _panel_texture(index)
	texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(texture)

	# Слой хвостов идёт ПЕРВЫМ среди плашек: все баблы, добавленные позже,
	# рисуются поверх него, и основание хвоста перекрывается их фоном.
	var tails := preload("res://scenes/ui/comic_bubble_tail.gd").new()
	tails.name = "Tails"
	art.add_child(tails)

	var chip := Label.new()
	chip.text = "%02d" % index
	chip.position = Vector2(12.0, 4.0)
	chip.add_theme_font_size_override("font_size", 26)
	chip.add_theme_color_override("font_color", Color("#00E5FF"))
	chip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	chip.add_theme_constant_override("outline_size", 6)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.add_child(chip)

	refs["art"] = art
	refs["tails"] = tails
	refs["picture"] = texture
	refs["panel_index"] = index
	refs["text_in_art"] = text_in_art
	if text_in_art:
		# Текст уже на картинке: плашки и хвосты не создаём вообще.
		refs["bubbles"] = []
		refs["labels"] = []
		refs["styles"] = []
		refs["boxes"] = []
		refs["anchors"] = []
		refs["full_texts"] = []
		return frame
	var built := _build_plaques(panel.get("plaques", []))
	refs["bubbles"] = built["nodes"]
	refs["labels"] = built["labels"]
	refs["styles"] = built["styles"]
	refs["boxes"] = built["boxes"]
	refs["anchors"] = built["anchors"]
	refs["full_texts"] = built["full_texts"]
	for node in (built["nodes"] as Array):
		art.add_child(node)
	return frame


## Есть ли базовый арт с текстом. Наличие `panel_XX_base.png` переключает кадр
## в режим «текст нарисован на картинке»: оверлей плашек отключается.
func _has_base_art(index: int) -> bool:
	return ResourceLoader.exists(ART_DIR + "panel_%02d_base.png" % index)


## Картинка кадра для конкретного шага. Шаг 1 — `panel_XX_1.png`, шаг 2 —
## `panel_XX_2.png` и так далее. Если файла шага нет, остаётся предыдущий,
## поэтому можно дорисовать не все шаги сразу.
func _panel_step_texture(index: int, step: int) -> Texture2D:
	if step <= 0:
		var base_path := ART_DIR + "panel_%02d_base.png" % index
		if ResourceLoader.exists(base_path):
			return load(base_path) as Texture2D
		return _panel_texture(index)
	var current := step
	while current >= 1:
		var path := ART_DIR + "panel_%02d_%d.png" % [index, current]
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is Texture2D:
				return res
		current -= 1
	return _panel_step_texture(index, 0)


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
		boxes.append(str(plaque.get("box", "")))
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


func _build_bubble(plaque: Dictionary, kind: String) -> Dictionary:
	var who := str(plaque.get("who", ""))
	var accent := _speaker_color(who)
	var is_speech := kind == "line" and _tail_anchor(plaque).x >= 0.0
	# Полный текст реплики: высота плашки считается по нему, а не по текущему
	# шагу. Иначе облачко и рамка мыслей росли с каждым новым предложением.
	var full_text := NarrativeData.line_text(plaque)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _bubble_style(kind, accent, is_speech))

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 9)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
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


## Шаги кадра: реплики по предложению. Описание сцены шагом больше не является.
func _build_steps(panel: Dictionary) -> Array:
	var steps: Array = []
	var raw = panel.get("plaques", [])
	if typeof(raw) != TYPE_ARRAY:
		return steps
	var plaques: Array = raw
	for i in range(plaques.size()):
		var item = plaques[i]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var plaque: Dictionary = item
		var sentences := _split_sentences(NarrativeData.line_text(plaque))
		var accumulated := ""
		for s in range(sentences.size()):
			accumulated = sentences[s] if accumulated.is_empty() \
				else accumulated + " " + sentences[s]
			var piece: String = sentences[s]
			steps.append(_make_step(
				str(plaque.get("kind", "line")),
				str(plaque.get("who", "")),
				NarrativeData.speaker_name(plaque),
				piece,
				accumulated,
				i,
				s,
				plaque))
	return steps


func _make_step(kind: String, who: String, speaker: String,
		new_text: String, visible_text: String, plaque: int, sentence: int,
		source: Dictionary) -> Dictionary:
	return {
		"kind": kind,
		"who": who,
		"speaker": speaker,
		"new_text": new_text,
		"text": visible_text,
		"plaque": plaque,
		"sentence": sentence,
		"voice_id": str(source.get("voice_id", "")),
		"sfx_id": str(source.get("sfx_id", "")),
	}


## Режем на предложения по . ! ? … с сохранением знаков препинания.
##
## Внутри парных кавычек («…» и „…“) НЕ рвём. Иначе реплика-цитата разваливается
## на шаги: `*ПШШШ* — «ЭЙ!` и `СТОЯТЬ!»` — первый шаг показывает обрубок с
## незакрытой цитатой, второй уже договаривает остаток.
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
			# Знак препинания внутри цитаты — часть реплики, а не граница шага.
			if quote_depth > 0:
				continue
			var next_index := i + 1
			var is_boundary := next_index >= length
			if not is_boundary:
				var next_char := text[next_index]
				is_boundary = next_char == " " or next_char == "\n" or next_char == "\t"
			# Не рвём составное многоточие «……».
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


## Открыть кадр: сбросить его текст, показать и раскрыть первый шаг.
## Состояние меняется синхронно, а анимация — после layout-прохода, чтобы
## прозрачность не спорила с расстановкой облачков.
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
	_reset_panel_text(page_i, panel_i)
	var frame := frames[panel_i] as Control
	frame.visible = true
	if animate:
		_fade_in_later(frame, 0.0, PANEL_FADE)
	else:
		_show_now(frame)
	panel_started.emit(page_i, panel_i, str(_titles[page_i]) if page_i < _titles.size() else "")
	_show_step(animate)
	_update_header()


## Показать один шаг: накопленный текст реплики и её облачко.
func _show_step(animate: bool = true) -> void:
	var steps: Array = _steps[_page_index][_local_panel]
	if _step_index < 0 or _step_index >= steps.size():
		return
	var step: Dictionary = steps[_step_index]
	var refs: Dictionary = _refs[_page_index][_local_panel]
	# Режим «текст в арте»: меняем картинку кадра на версию этого шага.
	if bool(refs.get("text_in_art", false)):
		var picture := refs.get("picture") as TextureRect
		var art_index := int(refs.get("panel_index", 0))
		if picture != null:
			picture.texture = _panel_step_texture(art_index, _step_index + 1)
		_steps_shown += 1
		step_started.emit(_page_index, _local_panel, _step_index,
			step.duplicate(true))
		return
	var plaques: Array = refs.get("bubbles", [])
	var labels: Array = refs.get("labels", [])
	var plaque_index := int(step.get("plaque", -1))
	if plaque_index >= 0 and plaque_index < plaques.size():
		var node := plaques[plaque_index] as Control
		var label := labels[plaque_index] as Label
		if node != null:
			if label != null:
				label.text = str(step.get("text", ""))
			_place_bubbles(refs)
			if animate and _is_hidden(node):
				_fade_in_later(node, 0.55, STEP_FADE, refs)
			else:
				_show_now(node)
	_steps_shown += 1
	step_started.emit(_page_index, _local_panel, _step_index, step.duplicate(true))


## Расставить облачка по области арта и пересобрать хвосты.
##
## Порядок важен: если `art.size` ещё нулевой (первый кадр сразу после play()),
## расчёт откладывается до layout-прохода. Без этого облачко получало
## минимальную ширину, вырастало в высоту на весь текст и накрывало картинку.
func _place_bubbles(refs: Dictionary) -> void:
	var art := refs.get("art") as Control
	if art == null:
		return
	if art.size.x <= 1.0 or art.size.y <= 1.0:
		_place_bubbles_later.call_deferred(refs)
		return
	_layout_bubbles(refs)


func _place_bubbles_later(refs: Dictionary) -> void:
	await get_tree().process_frame
	_layout_bubbles(refs)


## Собственно расчёт позиций: ширина фиксирована долей арта, высота — по ПОЛНОМУ
## тексту реплики. Поэтому появление второго предложения не растягивает
## облачко и не сдвигает соседей.
##
## Рамка мыслей (`thought`) и голос из динамика получают всю ширину арта минус
## отступ: это подпись автора, а не реплика с конкретного места кадра.
func _layout_bubbles(refs: Dictionary) -> void:
	var art := refs.get("art") as Control
	if art == null:
		return
	var art_size := art.size
	if art_size.x <= 1.0 or art_size.y <= 1.0:
		return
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
		# Речь с хвостом — узкая колонка у говорящего. Мысли и динамик —
		# широкая подпись на всю картинку.
		var speech := kind == "line" and anchor.x >= 0.0
		var bubble_w := art_size.x * BUBBLE_WIDTH_RATIO if speech \
			else art_size.x - 2.0 * BUBBLE_MARGIN
		# Ширина текста внутри бабла: минус внутренние отступы (14 + 14).
		var inner_w := maxf(60.0, bubble_w - 28.0)
		# Высоту считаем по ПОЛНОМУ тексту реплики, а не по текущему шагу.
		# Берём именно возвращаемое значение: `custom_minimum_size` панели —
		# это её собственный минимум, он не обновляется сам от детей.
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
		# Хвост от облачка к рту персонажа.
		var tip := Vector2(anchor.x * art_size.x, anchor.y * art_size.y)
		segments.append({
			"anchor": tip,
			"rect": Rect2(pos, Vector2(bubble_w, bubble_h)),
			"color": _bubble_fill(kind),
		})
	var tails = refs.get("tails")
	if tails != null:
		(tails as Node).call("set_segments", segments)


## Понижаем шрифт реплики, пока облачко не влезет в `max_h`.
## Возвращает получившуюся высоту или -1, если даже минимальный шрифт велик.
##
## Здесь же выставляется `custom_minimum_size` самого Label: без этого
## `PanelContainer` растягивается по «минимуму» ребёнка, а Label с autowrap
## при нулевой ширине считает себя по одной букве на строку и выдаёт высоту
## в километр — облачко накрывало весь кадр.
func _fit_bubble_font_for(label: Label, full_text: String, inner_w: float,
		max_h: float) -> float:
	# Строка имени, внутренние отступы плашки и запас на межстрочный интервал.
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
	# Даже минимальный шрифт не влез: отдаём остаток высоты, чтобы плашка
	# не раздувала область арта.
	var tight := maxf(1.0, max_h - chrome)
	label.custom_minimum_size = Vector2(inner_w, tight)
	return max_h


## Высота, которую займёт autowrap-Label с таким текстом при заданной ширине.
## Считаем по метрикам шрифта, не завязываясь на layout-проход.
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
	var lines := maxi(1, int(roundf(span / line_height)))
	return float(lines) * line_height


## Если облачко пересекается с уже поставленным, поднимаем его выше.
## Так две реплики на одной половине кадра не закрывают друг друга.
func _avoid_overlap(pos: Vector2, bubble: Vector2, placed: Array,
		art_size: Vector2) -> Vector2:
	var rect := Rect2(pos, bubble)
	for raw in placed:
		var other: Rect2 = raw
		if not rect.intersects(other, true):
			continue
		pos.y = other.position.y - bubble.y - 8.0
		pos.y = maxf(BUBBLE_MARGIN, pos.y)
		rect = Rect2(pos, bubble)
	return pos


## Позиция облачка по ключу `box` из JSON. Неизвестный ключ — низ слева.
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


## Узел считается непоказанным, пока его прозрачность не поднята.
func _is_hidden(node: Control) -> bool:
	return node.modulate.a <= 0.01


## Появление после layout-прохода: сначала контейнеры расставляют узлы,
## затем плавно поднимаем `modulate:a`. Если передан `refs` — перед показом
## пересчитываем облачка, чтобы они уже стояли на своём месте.
func _fade_in_later(node: Control, from_alpha: float, duration: float,
		refs: Dictionary = {}) -> void:
	if not is_instance_valid(node):
		return
	_kill_fade(node)
	node.modulate.a = from_alpha
	_fade_after_frame.call_deferred(node, duration, refs)


func _fade_after_frame(node: Control, duration: float,
		refs: Dictionary = {}) -> void:
	await get_tree().process_frame
	if not is_instance_valid(node):
		return
	if not refs.is_empty():
		_layout_bubbles(refs)
	var tween := create_tween()
	tween.tween_property(node, "modulate:a", 1.0, duration)
	node.set_meta("fade", tween)


## Показать узел без анимации (и погасить возможный незавершённый твин).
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


## Прячем все реплики кадра перед повторным показом: `visible` не трогаем,
## иначе облачка выпадут из layout и позиции соседей пересчитаются.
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
		# Режим «текст в арте»: возвращаем базовую картинку без реплик.
		if bool(refs.get("text_in_art", false)):
			var picture := refs.get("picture") as TextureRect
			if picture != null:
				picture.texture = _panel_step_texture(
					int(refs.get("panel_index", 0)), 0)
		for node in (refs.get("bubbles", []) as Array):
			var control := node as Control
			if control != null:
				_kill_fade(control)
				control.modulate.a = 0.0
		for label in (refs.get("labels", []) as Array):
			var text_label := label as Label
			if text_label != null:
				text_label.text = ""
		var tails = refs.get("tails")
		if tails != null:
			(tails as Node).call("clear_segments")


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
	for i in range(_refs[next_page].size()):
		_reset_panel_text(next_page, i)
	_page_index = next_page
	_local_panel = 0
	_step_index = 0
	_open_panel(next_page, 0, true)
	page_started.emit(next_page, str(_titles[next_page]) if next_page < _titles.size() else "")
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


func _update_header() -> void:
	var title := ""
	if _page_index >= 0 and _page_index < _titles.size():
		title = str(_titles[_page_index])
	_page_title.text = "СТРАНИЦА %d • %s" % [_page_index + 1, title.to_upper()]
	_progress.text = "%d / %d" % [visible_panels(), panel_count()]


func _finish(skipped: bool, animate: bool = true) -> void:
	if _finishing:
		return
	_finishing = true
	_playing = false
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


func _is_joy_button(event: InputEvent, button: int) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == button
	return false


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

func _speaker_color(who: String) -> Color:
	if who == "courier":
		return Color("#FF6B7A")
	return NarrativeData.speaker_color(who)


## Фон облачка зависит от типа: речь светлее, мысль темнее и тише.
func _bubble_fill(kind: String) -> Color:
	if kind == "thought":
		return Color(0.031, 0.043, 0.078, 0.94)
	return Color(0.063, 0.082, 0.129, 0.97)


## Рамка карточки кадра: тонкая, чтобы не спорить с картинкой.
func _frame_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.031, 0.04, 0.07, 1.0)
	style.border_width_left = 3
	style.border_width_top = 3
	style.border_width_right = 3
	style.border_width_bottom = 3
	style.border_color = Color(0.9, 0.94, 1.0, 0.72)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = FRAME_STYLE_MARGIN
	style.content_margin_top = FRAME_STYLE_MARGIN
	style.content_margin_right = FRAME_STYLE_MARGIN
	style.content_margin_bottom = FRAME_STYLE_MARGIN
	return style


## Речевое облачко — скруглённый прямоугольник; мысль и динамик — почти
## прямоугольник со слабой рамкой и затемнением.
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
		# Мысль и голос из динамика — подпись БЕЗ обводки: только затемнение,
		# чтобы текст читался на любой картинке и не спорил с рисунком.
		style.set_corner_radius_all(0)
		style.border_width_left = 0
		style.border_width_top = 0
		style.border_width_right = 0
		style.border_width_bottom = 0
	return style


## Картинка кадра: PNG из assets/comic, иначе процедурная заглушка.
func _panel_texture(index: int) -> Texture2D:
	var path := ART_DIR + "panel_%02d.png" % index
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	return _make_placeholder(index)
