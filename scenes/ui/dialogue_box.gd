class_name DialogueBox
extends CanvasLayer

## Радиодиалог прототипа.
##
## Ничего не считает: берёт реплики из res://data/dialogues/proto_dialogues.json
## и показывает их поверх диорамы. Пока диалог открыт, он перехватывает ввод,
## а MainController дополнительно блокирует игровые действия по is_open().

signal dialogue_started(key: String)
signal dialogue_finished(key: String)

const DATA_PATH := "res://data/dialogues/proto_dialogues.json"
## Скорость печатной машинки, символов в секунду.
const TYPE_SPEED := 46.0
const HOP := 12.0
## Высота строки имени говорящего и подсказки управления внутри панели.
const NAME_LINE_H := 32.0
const NAME_GAP := 6.0
const HINT_LINE_H := 26.0
## Размер шрифта реплики — должен совпадать с theme_override в dialogue_box.tscn.
const TEXT_FONT_SIZE := 22
## Сколько места резервируем, когда текста ещё нет.
const DEFAULT_TEXT_H := 34.0
const COLOR_ACTIVE := Color(1, 1, 1, 1)
const COLOR_IDLE := Color(0.38, 0.43, 0.55, 0.9)
## Подсказка управления: клавиатура, мышь и геймпад одновременно.
const HINT_TEXT := "[Space / Enter / ЛКМ / A] Далее • [Esc / Start / B] Пропустить"

@onready var _root: Control = $Root
@onready var _panel: PanelContainer = $Root/Panel
@onready var _inner: Control = $Root/Panel/Inner
@onready var _left_block: Control = $Root/Panel/Inner/LeftBlock
@onready var _left_portrait: TextureRect = $Root/Panel/Inner/LeftBlock/Portrait
@onready var _right_block: Control = $Root/Panel/Inner/RightBlock
@onready var _right_portrait: TextureRect = $Root/Panel/Inner/RightBlock/Portrait
@onready var _speaker_label: Label = $Root/Panel/Inner/SpeakerLabel
@onready var _text_label: Label = $Root/Panel/Inner/TextLabel
@onready var _hint_label: Label = $Root/Panel/Inner/HintLabel

var _dialogues: Dictionary = {}
var _open := false
var _key := ""
var _lines: Array = []
var _index := 0
var _typed := 0.0
var _full_text := ""
var _left_base := Vector2.ZERO
var _right_base := Vector2.ZERO
var _hop_tween: Tween = null


func _ready() -> void:
	_dialogues = _load_dialogues()
	_left_base = _left_block.position
	_right_base = _right_block.position
	_hint_label.text = HINT_TEXT
	_root.visible = false
	set_process(false)
	get_viewport().size_changed.connect(_layout_dialogue)
	# Панель может получить настоящий размер уже после _ready(): как только
	# это случится, пересчитываем портреты от фактической геометрии.
	if not _inner.resized.is_connected(_fit_portrait_blocks):
		_inner.resized.connect(_fit_portrait_blocks)
	_layout_dialogue()
	# И ещё раз на следующем кадре — страховка для сцены, открытой в тесте.
	_fit_portrait_blocks.call_deferred()


## Держит панель в кадре и подгоняет её ВЫСОТУ под текущий текст.
##
## Панель не может иметь фиксированную высоту: реплика на 4 строки не влезает
## в прежние 256 px, и текст рисовался поверх имени говорящего и подсказки.
## Считаем нужную высоту по фактическому тексту и растягиваем панель вверх.
func _layout_dialogue() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var side_margin := minf(96.0, viewport_size.x * 0.05)
	var bottom_margin := minf(64.0, viewport_size.y * 0.06)
	var top_margin := minf(48.0, viewport_size.y * 0.04)
	var available_height := maxf(viewport_size.y - bottom_margin - top_margin, 0.0)
	var panel_height := clampf(_needed_panel_height(viewport_size.x - 2.0 * side_margin),
		180.0, available_height)
	_panel.offset_left = side_margin
	_panel.offset_right = -side_margin
	_panel.offset_top = -(bottom_margin + panel_height)
	_panel.offset_bottom = -bottom_margin
	call_deferred("_fit_portrait_blocks")


## Высота панели под текущий текст реплики.
##
## Слагаемые: отступы стиля сверху и снизу, строка имени, зазор, сам текст на
## `panel_width − 2 * text_margin` и подсказка управления снизу.
## Ограничение по портрету: панель не ниже блока портрета, иначе он обрежется.
func _needed_panel_height(panel_width: float) -> float:
	var style := _panel.get_theme_stylebox("panel") as StyleBox
	var pad_v := 48.0
	if style != null:
		pad_v = style.get_minimum_size().y
	var text_margin := _text_margin_for(panel_width)
	var inner_w := maxf(120.0, panel_width - 2.0 * text_margin)
	var text_h := _measure_text(inner_w)
	var needed := pad_v + NAME_LINE_H + NAME_GAP + text_h + HINT_LINE_H
	var block_h := minf(192.0, maxf(96.0, panel_width * 0.16))
	return maxf(needed, block_h + pad_v)


## Боковой отступ текста с учётом ширины портрета.
func _text_margin_for(panel_width: float) -> float:
	var portrait_w := minf(176.0, panel_width * 0.18)
	return minf(196.0,
		maxf(portrait_w + 20.0, maxf(48.0, (panel_width - 80.0) * 0.5)))


## Высота, которую займёт текст реплики при заданной ширине.
##
## Считаем ТОЛЬКО по метрикам шрифта. Пробный Label здесь не годится: пока он
## не в дереве, autowrap при нулевой ширине оценивает себя по одной букве на
## строку и возвращает километровую высоту — панель раздувалась на пол-экрана.
func _measure_text(width: float) -> float:
	if _full_text.is_empty():
		return DEFAULT_TEXT_H
	var font := ThemeDB.fallback_font
	var line_h := maxf(font.get_height(TEXT_FONT_SIZE), 1.0)
	var span := font.get_multiline_string_size(
		_full_text, HORIZONTAL_ALIGNMENT_LEFT, maxf(width, 40.0),
		TEXT_FONT_SIZE).y
	var lines := maxi(1, int(ceilf(span / line_h)))
	# Межстрочный интервал темы добавлен запасом 15 %.
	return float(lines) * line_h * 1.15 + 4.0


## Внутреннее содержимое панели. `_inner.size` бывает нулевым в самом первом
## кадре (контейнеры получают размер только после layout-прохода), а любая
## арифметика от нуля даёт нулевые портреты и `text_margin = 48` — текст
## налезал на блоки. Поэтому считаем от размера панели минус её отступы.
func _content_size() -> Vector2:
	if _inner.size.x > 1.0 and _inner.size.y > 1.0:
		return _inner.size
	var fallback := _panel.size
	if fallback.x <= 1.0 or fallback.y <= 1.0:
		# Панель тоже ещё не посчитана — берём её offset-размер.
		fallback = Vector2(
			maxf(_panel.offset_right - _panel.offset_left, 1.0),
			maxf(_panel.offset_bottom - _panel.offset_top, 1.0))
	var style := _panel.get_theme_stylebox("panel") as StyleBox
	if style != null:
		fallback -= Vector2(
			style.get_minimum_size().x, style.get_minimum_size().y)
	return Vector2(maxf(fallback.x, 1.0), maxf(fallback.y, 1.0))


func _fit_portrait_blocks() -> void:
	if not is_inside_tree():
		return
	var content_size := _content_size()
	# Портрет — квадрат: ширина ограничена и долей панели, и её высотой.
	var portrait_width := minf(176.0, minf(content_size.x * 0.18, content_size.y))
	var block_height := minf(192.0, content_size.y)
	var text_margin := minf(196.0,
		maxf(portrait_width + 20.0, maxf(48.0, (content_size.x - 80.0) * 0.5)))
	if _hop_tween != null and _hop_tween.is_valid():
		_hop_tween.kill()
	_hop_tween = null

	_left_block.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_left_block.position = Vector2.ZERO
	_left_block.size = Vector2(portrait_width, block_height)
	_right_block.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_right_block.position = Vector2(maxf(content_size.x - portrait_width, 0.0), 0.0)
	_right_block.size = Vector2(portrait_width, block_height)
	_left_portrait.offset_bottom = -minf(24.0, block_height * 0.14)
	_right_portrait.offset_bottom = -minf(24.0, block_height * 0.14)

	_speaker_label.offset_left = text_margin
	_speaker_label.offset_right = -text_margin
	_text_label.offset_left = text_margin
	_text_label.offset_right = -text_margin
	_hint_label.offset_left = text_margin
	_hint_label.offset_right = -text_margin
	_left_base = _left_block.position
	_right_base = _right_block.position


func _process(delta: float) -> void:
	if not _open:
		return
	if _typed < float(_full_text.length()):
		_typed += TYPE_SPEED * delta
		var shown := mini(int(_typed), _full_text.length())
		_text_label.text = _full_text.substr(0, shown)


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if not event.is_pressed() or event.is_echo():
		return

	# Геймпад и клавиши действий обрабатываются единообразно, чтобы клавиатура
	# и джойстик работали без ручного переключения режимов.
	# Пропуск: Esc / Start (ui_cancel) / B (отдельный joypad-код).
	if event.is_action_pressed("ui_cancel") or _is_joy_button(event, JOY_BUTTON_B) \
			or _is_joy_button(event, JOY_BUTTON_START):
		get_viewport().set_input_as_handled()
		skip()
		return
	# Далее: Space / Enter (ui_accept) / A (ui_accept через геймпад).
	if event.is_action_pressed("ui_accept"):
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
			return
	# A на геймпаде может не резолвиться в ui_accept, если физическая раскладка
	# другая — ловим джойстик напрямую.
	if _is_joy_button(event, JOY_BUTTON_A):
		get_viewport().set_input_as_handled()
		advance()


func _is_joy_button(event: InputEvent, button: int) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == button
	return false


# ---------------------------------------------------------------- публичный API

func has_dialogue(key: String) -> bool:
	return _dialogues.has(key)


func is_open() -> bool:
	return _open


func current_key() -> String:
	return _key


func line_count() -> int:
	return _lines.size()


func current_index() -> int:
	return _index


## Открыть диалог по ключу (имя файла уровня без расширения).
func show_dialogue(key: String) -> bool:
	if not _dialogues.has(key):
		return false
	var data: Dictionary = _dialogues[key]
	var lines = data.get("lines", [])
	if not (lines is Array) or (lines as Array).is_empty():
		return false

	_key = key
	_lines = lines
	_index = 0
	_open = true
	_root.visible = true
	set_process(true)
	_set_hud_hidden(true)
	_apply_sides(data)
	_show_line(0)
	dialogue_started.emit(key)
	return true


## Прячем элементы HUD, которые перекрываются с панелью диалога.
##
## HUD живёт в своём CanvasLayer, и хотя наш слой выше, его узлы рисуются
## поверх из-за порядка добавления в дерево — портрет куратора и подписи
## просвечивали сквозь панель. Прятать надёжнее, чем играть со слоями.
func _set_hud_hidden(hidden: bool) -> void:
	if not is_inside_tree():
		return
	var hud := get_tree().get_first_node_in_group("game_hud")
	if hud == null:
		hud = get_parent().get_node_or_null("HUD") if get_parent() != null else null
	if hud == null or not (hud is CanvasLayer):
		return
	var root := (hud as CanvasLayer).get_node_or_null("Root") as Control
	if root == null:
		return
	for child in root.get_children():
		var control := child as Control
		if control == null:
			continue
		# Overlay-узлы (оверлеи поражения/победы) не трогаем — они управляются
		# самим HUD и появляются только в своих состояниях.
		if String(control.name).ends_with("Overlay"):
			continue
		control.visible = not hidden


## Следующая реплика или мгновенная допечатка текущей.
func advance() -> void:
	if not _open:
		return
	if _typed < float(_full_text.length()):
		_finish_typing()
		return
	if _index + 1 < _lines.size():
		_index += 1
		_show_line(_index)
	else:
		close()


## Пропустить весь диалог.
func skip() -> void:
	if _open:
		close()


func close() -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	set_process(false)
	_set_hud_hidden(false)
	_reset_blocks()
	_text_label.text = ""
	dialogue_finished.emit(_key)


# ------------------------------------------------------------------- внутреннее

## Портреты сторон. Подписей под ними нет намеренно: кто говорит, показывает
## `SpeakerLabel` над репликой — дублировать имя под фото незачем.
func _apply_sides(data: Dictionary) -> void:
	_left_portrait.texture = Portraits.get_portrait("courier")
	var curator: String = str(data.get("curator", ""))
	_right_portrait.texture = Portraits.get_portrait(curator)


func _show_line(index: int) -> void:
	var line: Dictionary = _lines[index]
	var who := str(line.get("who", ""))
	_speaker_label.text = str(line.get("speaker", ""))
	_speaker_label.add_theme_color_override("font_color", _speaker_color(who))
	_full_text = str(line.get("text", ""))
	_typed = 0.0
	_text_label.text = ""
	# Панель пересчитывает высоту под длину реплики: иначе длинный текст
	# рисуется поверх имени говорящего и подсказки управления.
	_layout_dialogue()
	_update_active(who)
	_hop(who)


func _finish_typing() -> void:
	_typed = float(_full_text.length())
	_text_label.text = _full_text


func _speaker_color(who: String) -> Color:
	if who == "courier":
		return Color("#FF6B7A")
	var brand = Portraits.BRAND.get(who, Color("#FFAA00"))
	if brand is Color:
		return brand
	return Color("#FFAA00")


func _update_active(who: String) -> void:
	var courier_active := who == "courier"
	_left_portrait.modulate = COLOR_ACTIVE if courier_active else COLOR_IDLE
	_right_portrait.modulate = COLOR_IDLE if courier_active else COLOR_ACTIVE


func _hop(who: String) -> void:
	_reset_blocks()
	var is_left := who == "courier"
	var block: Control = _left_block if is_left else _right_block
	var base: Vector2 = _left_base if is_left else _right_base
	_hop_tween = create_tween()
	_hop_tween.tween_property(block, "position", base - Vector2(0.0, HOP), 0.09) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hop_tween.tween_property(block, "position", base, 0.18) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _reset_blocks() -> void:
	if _hop_tween != null and _hop_tween.is_valid():
		_hop_tween.kill()
	_hop_tween = null
	_left_block.position = _left_base
	_right_block.position = _right_base


func _load_dialogues() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("DialogueBox: не найден %s" % DATA_PATH)
		return {}
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		return parsed
	push_warning("DialogueBox: %s не является JSON-объектом" % DATA_PATH)
	return {}
