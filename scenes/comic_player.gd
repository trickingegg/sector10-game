class_name ComicPlayer
extends CanvasLayer

## Универсальный проигрыватель комиксов по данным res://data/comics/<id>.json.
##
## ТЕКСТ И ОБЛАЧКА РИСУЕТ ХУДОЖНИК. Внутри кадра нет UI-облачков: кадр —
## это стопка картинок. Базовая картинка (`panel_XX_base`) показывается при
## открытии кадра, а пронумерованные слои (`panel_XX_1`, `panel_XX_2`…)
## проявляются поверх неё по шагам — визуально «облачко появляется на кадре».
## Если пронумерованных картинок нет, кадр живёт одним шагом с базовой.
##
## РАСКЛАДКА ЗАДАЁТСЯ ДАННЫМИ. Поле `layout` страницы выбирает пресет из
## [member LAYOUTS]: один кадр, два рядом, два друг над другом или большой
## сверху + два под ним.
##
## ХУКИ ПОД ЗВУК: `page_started`, `panel_started`, `step_changed` (алиас
## `step_started`). В данных шага лежат `voice_id`, `sfx_id`, `bgm_hint`.
## Имена файлов: `assets/comic/<id>/panel_XX_base.png` и `panel_XX_N.png`;
## поддерживаются .png/.jpg/.jpeg/.webp.

## Комикс закончен. `skipped` = игрок нажал Esc/Start.
signal finished(skipped: bool)
## Начался новый шаг: сменилась картинка-слой кадра.
signal step_changed(page: int, panel: int, step: int, data: Dictionary)
## Историческое имя того же события: на него подписаны тесты и озвучка.
signal step_started(page: int, panel: int, step: int, data: Dictionary)
## Открылся новый кадр.
signal panel_started(page: int, panel: int, title: String)
## Открылась новая страница. `bgm_hint` — тема музыки из JSON страницы.
signal page_started(page: int, bgm_hint: String)

const COMICS_DIR := "res://data/comics/"
const ART_DIR := "res://assets/comic/"
const IMG_EXTS: Array[String] = [".png", ".jpg", ".jpeg", ".webp"]
const DEFAULT_COMIC := "intro"
const MAX_LAYERS := 64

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
## Пауза перед открытием следующего кадра после последнего шага.
const PANEL_HOLD := 5.0
## Боковые отступы PageHost (offset_left/offset_right в comic_player.tscn).
const PAGE_SIDE_MARGIN := 16.0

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

## Какой комикс грузить в _ready() (для тестов и запуска по умолчанию).
@export var default_comic := DEFAULT_COMIC

@onready var _root: Control = $Root
@onready var _stage: Control = $Root/Stage
@onready var _page_host: Control = $Root/Stage/PageHost

## Control-страницы.
var _pages: Array = []
## Подсказка музыки и имя раскладки по странице.
var _bgm: Array = []
var _layouts: Array = []
## По странице: массив Control-кадров.
var _frames: Array = []
## По странице: по кадру — {art, base_picture, layer_pictures, textures, steps,
## active_layer, panel_index, panel_title}.
var _refs: Array = []
## По странице: по кадру — массив шагов {index, panel, title, image, voice_id,
## sfx_id, bgm_hint, …}.
var _steps: Array = []

var _comic_id := ""
var _art_dir := ""
var _panel_cursor := 0
var _page_index := 0
var _local_panel := 0
var _step_index := 0
var _opened_panels := 0
var _steps_shown := 0
var _playing := false
var _finishing := false
var _tween: Tween = null
var _layer_tween: Tween = null
## Реплики кадра кончились: ждём клик или PANEL_HOLD секунд.
var _awaiting_panel := false
var _hold_tween: Tween = null

## Фон страницы один на весь запуск: генерация 1600x900 попиксельно дорогая.
static var _page_bg_cache = null


func _ready() -> void:
	load_comic(default_comic)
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

## Загрузить данные комикса: id из data/comics или полный res:// путь.
func load_comic(comic_id: String = "") -> bool:
	var id := comic_id if not comic_id.is_empty() else default_comic
	var path := id if id.begins_with("res://") else COMICS_DIR + id + ".json"
	var db := NarrativeData.load_json(path)
	_clear()
	_comic_id = id
	if db.is_empty():
		push_warning("ComicPlayer: комикс не найден — " + path)
		return false
	var raw_art = db.get("art_dir", "")
	if typeof(raw_art) == TYPE_STRING and not str(raw_art).is_empty():
		_art_dir = str(raw_art)
		if not _art_dir.ends_with("/"):
			_art_dir += "/"
	else:
		_art_dir = ART_DIR + id.get_file().get_basename() + "/"
	var raw_pages = db.get("pages", [])
	var pages: Array = raw_pages if typeof(raw_pages) == TYPE_ARRAY else []
	_panel_cursor = 0
	for i in range(pages.size()):
		var page_data = pages[i]
		if typeof(page_data) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = page_data
		_bgm.append(str(data.get("bgm_hint", "")))
		var page := _build_page(data)
		_page_host.add_child(page)
		_pages.append(page)
	return not _pages.is_empty()


func comic_id() -> String:
	return _comic_id


func art_dir() -> String:
	return _art_dir


## Запуск с первой страницы и первого кадра. С аргументом — сначала грузит
## указанный комикс (если он ещё не загружен).
func play(comic_id_override: String = "") -> void:
	if not comic_id_override.is_empty() and comic_id_override != _comic_id:
		load_comic(comic_id_override)
	elif _pages.is_empty():
		load_comic(default_comic)
	if _pages.is_empty():
		_finish(false, false)
		return
	_kill_tween()
	_kill_layer_tween()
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
		_reset_panel_layers(i)
		var page := _pages[i] as Control
		page.visible = i == 0
		page.position = Vector2.ZERO
	_root.visible = true
	_root.modulate.a = 1.0
	page_started.emit(0, str(_bgm[0]) if not _bgm.is_empty() else "")
	_open_panel(0, 0, true)


## Следующий шаг-слой, следующий кадр, страница или финиш.
## После последнего шага кадра новый кадр не выезжает мгновенно:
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


## Шаги кадра кончились и ждём клик или PANEL_HOLD секунд.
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


## Сколько шагов-слоёв уже показано на весь комикс.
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

func _clear() -> void:
	_kill_tween()
	_kill_hold()
	_kill_layer_tween()
	for page in _pages:
		var node = page as Node
		if node != null and is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
	_pages.clear()
	_bgm.clear()
	_layouts.clear()
	_frames.clear()
	_refs.clear()
	_steps.clear()
	_playing = false
	_finishing = false
	_awaiting_panel = false
	_page_index = 0
	_local_panel = 0
	_step_index = 0
	_opened_panels = 0
	_steps_shown = 0


func _build_page(data: Dictionary) -> Control:
	_frames.append([])
	_steps.append([])
	_refs.append([])
	var layout_name := str(data.get("layout", DEFAULT_LAYOUT))
	_layouts.append(layout_name)
	var bgm_hint := str(data.get("bgm_hint", ""))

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
		var panel_index := _resolve_panel_index(panel_data)
		var resolved := _resolve_panel_assets(panel_data, panel_index, bgm_hint)
		var frame := _build_frame(panel_data, panel_index, resolved, refs)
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
		page_steps.append(resolved["steps"])
	return page


## Номер кадра: явный `index` из JSON или следующий по порядку.
func _resolve_panel_index(panel: Dictionary) -> int:
	var index := int(panel.get("index", 0))
	if index <= 0:
		index = _panel_cursor + 1
	_panel_cursor = maxi(_panel_cursor, index)
	return index


## Картинки кадра: база + слои-шаги. База ищется как `panel_XX_base`,
## затем `panel_XX`; слои — по `steps` из JSON либо авто `panel_XX_1…`.
func _resolve_panel_assets(panel: Dictionary, index: int,
		bgm_hint: String) -> Dictionary:
	var base_path := ""
	var explicit_base := str(panel.get("base", ""))
	if not explicit_base.is_empty():
		base_path = explicit_base if explicit_base.begins_with("res://") \
			else _art_dir + explicit_base
		if not ResourceLoader.exists(base_path):
			base_path = ""
	if base_path.is_empty():
		base_path = _find_art("panel_%02d_base" % index)
	if base_path.is_empty():
		base_path = _find_art("panel_%02d" % index)

	# Шаг 0 — всегда базовая картинка (кадр без текста). Шаги 1..N — слои
	# поверх неё. Явные `steps` из JSON задают слои и их метаданные; без них
	# слои — авто `panel_XX_1…`, найденные в папке арта.
	var layers: Array = []
	var raw_steps = panel.get("steps", null)
	if typeof(raw_steps) == TYPE_ARRAY and not (raw_steps as Array).is_empty():
		var step_list: Array = raw_steps
		for i in range(step_list.size()):
			if typeof(step_list[i]) == TYPE_DICTIONARY:
				layers.append({"data": step_list[i], "number": i + 1})
	else:
		var n := 1
		while n <= MAX_LAYERS and not _find_art("panel_%02d_%d" % [index, n]).is_empty():
			layers.append({"data": {}, "number": n})
			n += 1

	var base_tex := _load_texture(base_path)
	if base_tex == null:
		base_tex = _make_placeholder(index)

	var steps: Array = [_make_step_data(panel, 0, base_path, bgm_hint, {})]
	var textures: Array = [base_tex]
	for raw_layer in layers:
		var layer: Dictionary = raw_layer
		var number := int(layer.get("number", 1))
		var raw_data = layer.get("data", {})
		var override: Dictionary = raw_data if typeof(raw_data) == TYPE_DICTIONARY else {}
		var path := base_path
		var img := str(override.get("image", ""))
		if not img.is_empty():
			path = img if img.begins_with("res://") else _art_dir + img
			if not ResourceLoader.exists(path):
				path = base_path
		else:
			var auto := _find_art("panel_%02d_%d" % [index, number])
			if not auto.is_empty():
				path = auto
		var layer_tex := _load_texture(path)
		textures.append(layer_tex if layer_tex != null else textures[textures.size() - 1] as Texture2D)
		steps.append(_make_step_data(panel, steps.size(), path, bgm_hint, override))
	return {
		"base_path": base_path,
		"textures": textures,
		"steps": steps,
	}


func _make_step_data(panel: Dictionary, step_index: int, image_path: String,
		bgm_hint: String, override: Dictionary) -> Dictionary:
	var data := {
		"index": step_index,
		"panel": int(panel.get("index", 0)),
		"title": str(panel.get("title", "")),
		"image": image_path,
		"voice_id": str(override.get("voice_id", panel.get("voice_id", ""))),
		"sfx_id": str(override.get("sfx_id", panel.get("sfx_id", ""))),
		"bgm_hint": bgm_hint,
	}
	for raw_key in override.keys():
		var key := str(raw_key)
		if key == "image" or key == "voice_id" or key == "sfx_id":
			continue
		data[key] = override[raw_key]
	return data


## Первый найденный файл `<base_name>.<ext>` в папке арта комикса.
func _find_art(base_name: String) -> String:
	for ext in IMG_EXTS:
		var path := _art_dir + base_name + ext
		if ResourceLoader.exists(path):
			return path
	return ""


func _load_texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if res is Texture2D:
		return res as Texture2D
	return null


## Строки раскладки: для каждой строки список долей ширины кадров.
## Пресет рассчитан на своё число кадров; если кадров меньше, лишние места
## убираются, чтобы вместо пустой ячейки кадр занимал её площадь.
func _layout_rows(layout: String, panels: int) -> Array:
	if panels <= 1:
		return [[1.0]]
	if layout == "max_payne_mix":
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


## Карточка кадра: контрастная рамка с тенью, внутри — база и слои-картинки.
func _build_frame(panel: Dictionary, index: int, resolved: Dictionary,
		refs: Dictionary) -> PanelContainer:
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

	# Арт заполняет карточку. `clip_contents` держит слои внутри кадра.
	var art := Control.new()
	art.add_to_group("comic_art")
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(art)

	var base_picture := _make_picture("Base")
	var textures: Array = resolved.get("textures", [])
	if not textures.is_empty():
		base_picture.texture = textures[0] as Texture2D
	art.add_child(base_picture)

	# Два слоя-картинки для кроссфейда: пока один проявляется, другой держит
	# предыдущий кадр, поэтому облачко не мигает.
	var layers: Array = []
	for raw_name in ["LayerA", "LayerB"]:
		var layer_name: String = raw_name
		var picture := _make_picture(layer_name)
		picture.visible = false
		art.add_child(picture)
		layers.append(picture)

	refs["art"] = art
	refs["base_picture"] = base_picture
	refs["layer_pictures"] = layers
	refs["textures"] = textures
	refs["steps"] = resolved.get("steps", [])
	refs["active_layer"] = -1
	refs["panel_index"] = index
	refs["panel_title"] = str(panel.get("title", ""))
	return frame


func _make_picture(node_name: String) -> TextureRect:
	var picture := TextureRect.new()
	picture.name = node_name
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return picture


## Открыть кадр: сбросить картинку на базу, показать и проявить.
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
	_reset_panel_layers(page_i, panel_i)
	var frame := frames[panel_i] as Control
	if animate:
		_fade_in_later(frame, 0.0, PANEL_FADE)
	else:
		_show_now(frame)
	panel_started.emit(page_i, panel_i, _panel_title(page_i, panel_i))
	_show_step(animate)


## Сбросить слои кадра (или всей страницы): видна только базовая картинка.
func _reset_panel_layers(page_i: int, panel_i: int = -1) -> void:
	if page_i < 0 or page_i >= _refs.size():
		return
	if panel_i >= 0:
		_kill_layer_tween()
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
		var base_picture := refs.get("base_picture") as TextureRect
		var textures: Array = refs.get("textures", [])
		if base_picture != null and not textures.is_empty():
			base_picture.texture = textures[0] as Texture2D
		for pic in (refs.get("layer_pictures", []) as Array):
			var layer := pic as TextureRect
			if layer != null:
				layer.visible = false
				layer.modulate.a = 1.0
		refs["active_layer"] = -1


## Показать шаг: базовый кадр (step 0) или слой поверх него.
func _show_step(animate: bool = true) -> void:
	var steps: Array = _steps[_page_index][_local_panel]
	if _step_index < 0 or _step_index >= steps.size():
		return
	var step: Dictionary = steps[_step_index]
	var page_refs: Array = _refs[_page_index]
	if _local_panel < page_refs.size():
		var refs: Dictionary = page_refs[_local_panel]
		_show_layer(refs, _step_index, animate)
	_steps_shown += 1
	step_changed.emit(_page_index, _local_panel, _step_index, step.duplicate(true))
	step_started.emit(_page_index, _local_panel, _step_index, step.duplicate(true))


## Слой шага поверх базы. Кроссфейд: новый слой проявляется, старый держится
## под ним до конца анимации, поэтому облачко не мигает.
func _show_layer(refs: Dictionary, step: int, animate: bool) -> void:
	_kill_layer_tween()
	var pictures: Array = refs.get("layer_pictures", [])
	var textures: Array = refs.get("textures", [])
	var active := int(refs.get("active_layer", -1))
	# Согласовать слои после прерванного фейда: видим только активный.
	for i in range(pictures.size()):
		var pic := pictures[i] as TextureRect
		if pic == null:
			continue
		if i != active:
			pic.visible = false
		elif pic.visible:
			pic.modulate.a = 1.0
	if step <= 0 or step >= textures.size():
		for pic in pictures:
			var layer := pic as TextureRect
			if layer != null:
				layer.visible = false
		refs["active_layer"] = -1
		return
	var target_index := 0 if active != 0 else 1
	var target := pictures[target_index] as TextureRect
	var art := refs.get("art") as Control
	if art != null:
		art.move_child(target, art.get_child_count() - 1)
	target.texture = textures[step] as Texture2D
	target.visible = true
	if animate:
		target.modulate.a = 0.0
		_layer_tween = create_tween()
		_layer_tween.tween_property(target, "modulate:a", 1.0, STEP_FADE)
		_layer_tween.tween_callback(_finish_layer_fade.bind(refs, target_index))
	else:
		target.modulate.a = 1.0
		for i in range(pictures.size()):
			if i != target_index:
				(pictures[i] as TextureRect).visible = false
	refs["active_layer"] = target_index


func _finish_layer_fade(refs: Dictionary, target_index: int) -> void:
	_layer_tween = null
	var pictures: Array = refs.get("layer_pictures", [])
	for i in range(pictures.size()):
		var pic := pictures[i] as TextureRect
		if pic == null or not is_instance_valid(pic):
			continue
		if i == target_index:
			pic.modulate.a = 1.0
		else:
			pic.visible = false


func _kill_layer_tween() -> void:
	if _layer_tween != null and _layer_tween.is_valid():
		_layer_tween.kill()
	_layer_tween = null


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
	_reset_panel_layers(next_page)
	_page_index = next_page
	_local_panel = 0
	_step_index = 0
	page_started.emit(next_page, str(_bgm[next_page]) if next_page < _bgm.size() else "")
	_open_panel(next_page, 0, true)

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


## Фон страницы строится один раз за запуск и переиспользуется.
func _make_page_background() -> ImageTexture:
	if _page_bg_cache != null and _page_bg_cache is ImageTexture:
		return _page_bg_cache as ImageTexture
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
	_page_bg_cache = ImageTexture.create_from_image(image)
	return _page_bg_cache as ImageTexture


## Процедурная заглушка кадра, если картинка ещё не положена в папку.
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
