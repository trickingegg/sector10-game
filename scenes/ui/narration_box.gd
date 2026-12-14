class_name NarrationBox
extends CanvasLayer

## Нарративные вставки: вступительный диалог уровня и интерком [L].
##
## Источник текстов — res://data/narrative/narrative.json (см. NarrativeData).
## В отличие от DialogueBox (прототип, proto_dialogues.json) этот слой
## обслуживает все уровни и умеет циклически переключать интерком 1 → 2 → 1.
##
## Пока панель открыта, она перехватывает ввод, а MainController блокирует
## игровые действия по is_open(). Звук (low-pass музыки) включает сам main
## по сигналам narration_opened / narration_closed.

signal narration_opened(mode: String, level_id: String)
signal narration_closed(mode: String, level_id: String)

const TYPE_SPEED := 46.0
const HOP := 12.0
## Размер шрифта реплики — должен совпадать с theme_override в narration_box.tscn.
const TEXT_FONT_SIZE := 24
const COLOR_ACTIVE := Color(1, 1, 1, 1)
const COLOR_IDLE := Color(0.38, 0.43, 0.55, 0.9)
const HINT_INTRO := "[Space / Enter / ЛКМ / A] Далее • [Esc / Start / B] Закрыть"
const HINT_INTERCOM := "[Space / Enter / ЛКМ / A] Далее • [L / Back] Ещё • [Esc / Start / B] Закрыть"

const MODE_NONE := ""
const MODE_INTRO := "intro"
const MODE_INTERCOM := "intercom"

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

var _db: Dictionary = {}
var _open := false
var _mode := MODE_NONE
var _level_id := ""
var _slot := 0
var _lines: Array = []
var _index := 0
var _typed := 0.0
var _full_text := ""
var _left_base := Vector2.ZERO
var _right_base := Vector2.ZERO
var _hop_tween: Tween = null


func _ready() -> void:
	_db = NarrativeData.load_json(NarrativeData.NARRATIVE_PATH)
	_left_base = _left_block.position
	_right_base = _right_block.position
	_hint_label.text = HINT_INTRO
	_root.visible = false
	set_process(false)
	get_viewport().size_changed.connect(_layout_dialogue)
	# Контейнеры получают финальный размер только после первого layout-прохода,
	# поэтому пересчитываем блоки ещё и по факту изменения размера Inner.
	_inner.resized.connect(_fit_portrait_blocks)
	_layout_dialogue()


## Удерживает панель и портреты внутри кадра при любом размере окна.
## Высота берётся по фактическому тексту — общий модуль DialogueLayout,
## поэтому реплики на любом уровне выглядят одинаково.
func _layout_dialogue() -> void:
	var content := DialogueLayout.apply(_panel,
		get_viewport().get_visible_rect().size, _full_text, TEXT_FONT_SIZE)
	if content != Vector2.ZERO:
		call_deferred("_fit_portrait_blocks")


func _fit_portrait_blocks() -> void:
	if not is_inside_tree():
		return
	var content := DialogueLayout.content_size(_panel, _inner)
	if _hop_tween != null and _hop_tween.is_valid():
		_hop_tween.kill()
	_hop_tween = null

	_speaker_label.offset_top = 0.0
	_speaker_label.offset_bottom = DialogueLayout.NAME_LINE_H
	_text_label.offset_top = DialogueLayout.NAME_LINE_H + DialogueLayout.GAP
	_text_label.offset_bottom = -DialogueLayout.HINT_LINE_H
	_hint_label.offset_top = -DialogueLayout.HINT_LINE_H
	_hint_label.offset_bottom = -2.0
	DialogueLayout.fit_blocks(content, _left_block, _right_block,
		_left_portrait, _right_portrait,
		[_speaker_label, _text_label, _hint_label])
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

	# Пропуск/закрытие: Esc / Start / B (ui_cancel ловит Esc и Start по Input Map).
	if event.is_action_pressed("ui_cancel") or _is_joy_button(event, JOY_BUTTON_B) \
			or _is_joy_button(event, JOY_BUTTON_START):
		get_viewport().set_input_as_handled()
		close()
		return

	# Повторный вызов интеркома: L / Back.
	if _mode == MODE_INTERCOM and _is_intercom_key(event):
		get_viewport().set_input_as_handled()
		toggle_intercom(_level_id)
		return

	# Далее: Space / Enter (ui_accept) / A.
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
	if _is_joy_button(event, JOY_BUTTON_A):
		get_viewport().set_input_as_handled()
		advance()


func _is_joy_button(event: InputEvent, button: int) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == button
	return false


func _is_intercom_key(event: InputEvent) -> bool:
	if _is_joy_button(event, JOY_BUTTON_BACK):
		return true
	if event is InputEventKey:
		var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
		return key == KEY_L
	return false


# ---------------------------------------------------------------- публичный API

func has_intro(level_id: String) -> bool:
	return NarrativeData.has_level_block(_db, level_id, "intro")


func has_intercom(level_id: String) -> bool:
	return NarrativeData.has_level_block(_db, level_id, "intercom_1") \
		or NarrativeData.has_level_block(_db, level_id, "intercom_2")


func is_open() -> bool:
	return _open


func mode() -> String:
	return _mode


func current_level() -> String:
	return _level_id


func line_count() -> int:
	return _lines.size()


func current_index() -> int:
	return _index


func current_line() -> Dictionary:
	if _index < 0 or _index >= _lines.size():
		return {}
	var line = _lines[_index]
	if typeof(line) == TYPE_DICTIONARY:
		return line
	return {}


## Доступ к загруженной базе текстов (нужен main для тостов/барков).
func db() -> Dictionary:
	return _db


## Вступительный диалог: пауза, 2–4 реплики. false, если текста нет.
func show_intro(level_id: String) -> bool:
	var block_lines := NarrativeData.level_lines(_db, level_id, "intro")
	if block_lines.is_empty():
		return false
	_open_with(MODE_INTRO, level_id, 0, block_lines)
	return true


## Открыть интерком слота 1 или 2. false, если слота нет.
func open_intercom(level_id: String, slot: int = 1) -> bool:
	var key := "intercom_%d" % maxi(slot, 1)
	var block_lines := NarrativeData.level_lines(_db, level_id, key)
	if block_lines.is_empty():
		return false
	_open_with(MODE_INTERCOM, level_id, maxi(slot, 1), block_lines)
	return true


## Цикл интеркома: 1 → 2 → 1. Если открыт intro — закрывает его и открывает слот 1.
func toggle_intercom(level_id: String) -> bool:
	var next_slot := 1
	if _open and _mode == MODE_INTERCOM and _level_id == level_id:
		next_slot = 2 if _slot == 1 else 1
		if not NarrativeData.has_level_block(_db, level_id, "intercom_%d" % next_slot):
			next_slot = 1
	return open_intercom(level_id, next_slot)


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


func close() -> void:
	if not _open:
		return
	var closed_mode := _mode
	var closed_level := _level_id
	_open = false
	_mode = MODE_NONE
	_slot = 0
	_lines = []
	_level_id = closed_level
	_root.visible = false
	set_process(false)
	DialogueLayout.set_hud_hidden(self, false)
	_reset_blocks()
	_text_label.text = ""
	_hint_label.text = HINT_INTRO
	narration_closed.emit(closed_mode, closed_level)


# ------------------------------------------------------------------- внутреннее

func _open_with(new_mode: String, level_id: String, slot: int, block_lines: Array) -> void:
	_mode = new_mode
	_level_id = level_id
	_slot = slot
	_lines = block_lines
	_index = 0
	_typed = 0.0
	_open = true
	_root.visible = true
	set_process(true)
	# HUD рисуется поверх панели из-за порядка слоёв и дублирует портрет
	# куратора/температуру — на время диалога он скрыт целиком.
	DialogueLayout.set_hud_hidden(self, true)
	_apply_sides()
	_fit_portrait_blocks()
	_hint_label.text = HINT_INTERCOM if new_mode == MODE_INTERCOM else HINT_INTRO
	_show_line(0)
	narration_opened.emit(new_mode, level_id)


## Левый портрет — курьер, правый — первый не-курьер из реплик.
## Подписей под фото нет: кто говорит, показывает `SpeakerLabel` над репликой.
func _apply_sides() -> void:
	_left_portrait.texture = Portraits.get_portrait("courier")
	var other := ""
	for line in _lines:
		var entry := line as Dictionary
		var who := str(entry.get("who", ""))
		if who != "" and who != "courier":
			other = who
			break
	if other.is_empty():
		_right_block.visible = false
		return
	_right_block.visible = true
	_right_portrait.texture = Portraits.get_portrait(other)


func _show_line(index: int) -> void:
	var line: Dictionary = _lines[index]
	var who := str(line.get("who", ""))
	_speaker_label.text = NarrativeData.speaker_name(line)
	_speaker_label.add_theme_color_override("font_color", _speaker_color(who))
	_full_text = NarrativeData.line_text(line)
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
	return NarrativeData.speaker_color(who)


func _update_active(who: String) -> void:
	if not _right_block.visible:
		_left_portrait.modulate = COLOR_ACTIVE
		return
	var courier_active := who == "courier"
	_left_portrait.modulate = COLOR_ACTIVE if courier_active else COLOR_IDLE
	_right_portrait.modulate = COLOR_IDLE if courier_active else COLOR_ACTIVE


func _hop(who: String) -> void:
	_reset_blocks()
	var is_left := who == "courier" or not _right_block.visible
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
