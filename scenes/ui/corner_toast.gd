class_name CornerToast
extends CanvasLayer

## Компактная угловая плашка: тост входа на уровень (3.5 с) и реактивный барк радио (3.2 с).
##
## Один класс на два экземпляра в main.tscn: `CornerToast` (верх-право) и
## `BarkToast` (низ-лево). Ничего не считает по геймплею — только показывает
## одну строку и сам убирает её через Tween. Пока открыт диалог/интро/интерком,
## показ молча отменяется через `is_blocked`, чтобы не спорить с паузами.

const KIND_TOAST := "toast"
const KIND_BARK := "bark"

const TOAST_HOLD := 3.0
const TOAST_FADE_IN := 0.15
const TOAST_FADE_OUT := 0.25
const BARK_HOLD := 2.7
const BARK_FADE_IN := 0.12
const BARK_FADE_OUT := 0.3
## Глобальный кулдаун барков: не чаще одной реплики в 25 секунд.
const BARK_COOLDOWN_MSEC := 25000
## Минимальная высота плашки; выше неё она растёт по содержимому.
const HOLDER_MIN_HEIGHT := 84.0

## "toast" — верх-право, "bark" — низ-лево.
@export var placement: String = KIND_TOAST

@onready var _root: Control = $Root
@onready var _holder: PanelContainer = $Root/Holder
@onready var _accent: ColorRect = $Root/Holder/Row/Accent
@onready var _name_label: Label = $Root/Holder/Row/Column/Name
@onready var _text_label: Label = $Root/Holder/Row/Column/Text

## Необязательная проверка «какой-то оверлей открыт». Назначается из main.
var is_blocked: Callable = Callable()

var _tween: Tween = null
var _last_bark_msec := 0
## Базовые вертикальные offsets после раскладки — от них считается slide-in.
var _base_top := 0.0
var _base_bottom := 0.0


func _ready() -> void:
	root_hide()
	_apply_placement()
	get_viewport().size_changed.connect(_apply_placement)


func _apply_placement() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var margin := minf(48.0, viewport_size.x * 0.03)
	var width := minf(520.0, maxf(280.0, viewport_size.x * 0.34))
	_holder.custom_minimum_size = Vector2(0.0, HOLDER_MIN_HEIGHT)
	if placement == KIND_BARK:
		# Барк — низ-лево: держим левый нижний угол экрана, растём вверх.
		_holder.anchor_left = 0.0
		_holder.anchor_right = 0.0
		_holder.anchor_top = 1.0
		_holder.anchor_bottom = 1.0
		_holder.grow_horizontal = Control.GROW_DIRECTION_END
		_holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_holder.offset_left = margin
		_holder.offset_right = margin + width
		_holder.offset_top = -margin
		_holder.offset_bottom = -margin
	else:
		# Тост — верх-право: держим правый верхний угол экрана, растём вниз.
		_holder.anchor_left = 1.0
		_holder.anchor_right = 1.0
		_holder.anchor_top = 0.0
		_holder.anchor_bottom = 0.0
		_holder.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_holder.grow_vertical = Control.GROW_DIRECTION_END
		_holder.offset_left = -(margin + width)
		_holder.offset_right = -margin
		_holder.offset_top = margin
		_holder.offset_bottom = margin
	_base_top = _holder.offset_top
	_base_bottom = _holder.offset_bottom


# ---------------------------------------------------------------- публичный API

## Показать строку. Возвращает true, если плашка действительно появилась
## (не заблокирована оверлеем и не попала в кулдаун барков).
func show_line(kind: String, line: Dictionary) -> bool:
	if line.is_empty():
		return false
	if is_blocked.is_valid() and bool(is_blocked.call()):
		return false
	var bark := kind == KIND_BARK
	if bark:
		var now := Time.get_ticks_msec()
		if _last_bark_msec > 0 and now - _last_bark_msec < BARK_COOLDOWN_MSEC:
			return false
		_last_bark_msec = now

	var who := str(line.get("who", ""))
	_accent.color = NarrativeData.speaker_color(who)
	_name_label.text = NarrativeData.speaker_name(line)
	_name_label.add_theme_color_override("font_color", _text_color(who))
	_text_label.text = NarrativeData.line_text(line)

	var hold := BARK_HOLD if bark else TOAST_HOLD
	var fade_in := BARK_FADE_IN if bark else TOAST_FADE_IN
	var fade_out := BARK_FADE_OUT if bark else TOAST_FADE_OUT

	_kill_tween()
	_apply_placement()
	_root.visible = true
	_accent.color.a = 1.0
	_root.modulate.a = 0.0
	# Slide-in считаем по offsets: менять position нельзя, он пересчитывается анкорами.
	var slide := 10.0 if bark else -10.0
	_holder.offset_top = _base_top + slide
	_holder.offset_bottom = _base_bottom + slide
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_root, "modulate:a", 1.0, fade_in)
	_tween.tween_property(_holder, "offset_top", _base_top, fade_in) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_holder, "offset_bottom", _base_bottom, fade_in) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.set_parallel(false)
	_tween.tween_interval(hold)
	_tween.tween_property(_root, "modulate:a", 0.0, fade_out)
	_tween.tween_callback(root_hide)
	return true


## Спрятать немедленно (например, при загрузке уровня).
func hide_now() -> void:
	_kill_tween()
	root_hide()


func is_visible_now() -> bool:
	return _root.visible and _root.modulate.a > 0.01


## Сколько миллисекунд осталось до готовности следующего барка.
func bark_ready_in_msec() -> int:
	if _last_bark_msec <= 0:
		return 0
	var left := BARK_COOLDOWN_MSEC - (Time.get_ticks_msec() - _last_bark_msec)
	return maxi(left, 0)


func root_hide() -> void:
	_root.visible = false
	_root.modulate.a = 0.0


# ------------------------------------------------------------------- внутреннее

func _text_color(who: String) -> Color:
	if who == "courier":
		return Color("#FF6B7A")
	return NarrativeData.speaker_color(who)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
