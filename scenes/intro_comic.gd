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
const HINT_TEXT := "[Space / Enter / ЛКМ / A] Далее • [Esc / Start] Пропустить"
## Боковые отступы PageHost (offset_left/offset_right в intro_comic.tscn).
const PAGE_SIDE_MARGIN := 40.0

## Пресеты раскладки: строки сверху вниз, в строке — доли ширины кадров.
## `two_stacked` — два горизонтальных кадра друг над другом, верхний крупнее.
## `max_payne_mix` — широкий кадр сверху, под ним два равных.
const LAYOUTS := {
	"single": {"rows": [[1.0]]},
	"two_stacked": {"rows": [[1.0], [1.0]], "row_ratios": [1.3, 1.0]},
	"two_split": {"rows": [[1.2, 1.0]]},
	"max_payne_mix": {"rows": [[1.0], [1.0, 1.0]], "row_ratios": [1.55, 1.0]},
}
const DEFAULT_LAYOUT := "two_stacked"

@onready var _root: Control = $Root
@onready var _stage: Control = $Root/Stage
@onready var _page_host: Control = $Root/Stage/PageHost
@onready var _page_title: Label = $Root/Stage/PageTitle
@onready var _progress: Label = $Root/Stage/Progress
@onready var _hint: Label = $Root/Stage/Hint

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
			var node := frame as Control
			node.visible = true
			node.modulate.a = 1.0
		_reset_panel_picture(i)
		var page := _pages[i] as Control
		page.visible = i == 0
		page.position = Vector2.ZERO
	_root.visible = true
	_root.modulate.a = 1.0
	page_started.emit(0, str(_bgm[0]) if not _bgm.is_empty() else "")
	_open_panel(0, 0, true)
	_update_header()


## Следующий шаг-картинка, следующий кадр, страница или финиш.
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
	if layout == "two_split":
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

	# Арт — свободный слой на всю карточку. Никаких подписей и облачков:
	# текст рисует художник прямо на картинке.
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
	refs["picture"] = picture
	refs["panel_index"] = index
	refs["panel_title"] = str(panel.get("title", ""))
	return frame


## Шаги = последовательность картинок кадра. Считаем, сколько их есть на диске,
## и подмешиваем метаданные из JSON (`steps`), если художник их описал.
func _build_steps(panel: Dictionary) -> Array:
	var index := int(panel.get("index", 0))
	var count := maxi(1, _step_texture_count(index))
	var raw = panel.get("steps", [])
	var described: Array = raw if typeof(raw) == TYPE_ARRAY else []
	var out: Array = []
	for i in range(maxi(count, described.size())):
		var meta: Dictionary = {}
		if i < described.size() and typeof(described[i]) == TYPE_DICTIONARY:
			meta = described[i]
		out.append({
			"index": i,
			"kind": str(meta.get("kind", "panel")),
			"text": str(meta.get("text", "")),
			"voice_id": str(meta.get("voice_id", "")),
			"sfx_id": str(meta.get("sfx_id", "")),
			"bgm_hint": str(meta.get("bgm_hint", "")),
		})
	return out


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
	_set_picture(page_i, panel_i, 0)
	# Кадры страницы видны сразу и держат свои места: по шагам меняется
	# только картинка, поэтому сетка не «прыгает» и пустых провалов нет.
	for raw_frame in frames:
		_show_now(raw_frame as Control)
	panel_started.emit(page_i, panel_i, _panel_title(page_i, panel_i))
	_show_step(animate)
	_update_header()


## Показать шаг: сменить картинку кадра с мягким переходом.
func _show_step(animate: bool = true) -> void:
	var steps: Array = _steps[_page_index][_local_panel]
	if _step_index < 0 or _step_index >= steps.size():
		return
	var step: Dictionary = steps[_step_index]
	var art := _current_art()
	if art != null and animate:
		_fade_picture(art)
	_set_picture(_page_index, _local_panel, _step_index)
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


func _update_header() -> void:
	var title := ""
	if _page_index >= 0 and _page_index < _titles.size():
		title = str(_titles[_page_index])
	var layout := page_layout()
	_page_title.text = "СТРАНИЦА %d • %s · %s" % [
		_page_index + 1, title.to_upper(), layout.to_upper()]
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
