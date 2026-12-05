class_name StartScreen
extends CanvasLayer

## Стартовый экран прототипа поверх живой диорамы level_01.
##
## Ничего не считает: показывает название, кнопку «ИГРАТЬ» и переключатель
## стартового угла камеры. Пока экран открыт, MainController блокирует игровой
## ввод и автодиалог (см. is_open()). По нажатию «ИГРАТЬ» испускает started и
## скрывается.

signal started(iso: bool)
signal camera_toggled(iso: bool)

const TITLE_CAM_DIRECT := "Камера: Прямой 2.5D"
const TITLE_CAM_ISO := "Камера: Изометрия 45°"

@onready var _root: Control = $Root
@onready var _play_button: Button = $Root/Card/Box/PlayButton
@onready var _camera_button: Button = $Root/Card/Box/CameraButton

var _open := true
var _iso := false
var _started := false


func _ready() -> void:
	_play_button.pressed.connect(_on_play_pressed)
	_camera_button.pressed.connect(_toggle_camera)
	_play_button.grab_focus()
	_update_camera_label()


func _unhandled_input(event: InputEvent) -> void:
	if not _open or _started:
		return
	# «ИГРАТЬ»: Enter / Space / A. Отдельное действие позволяет стартовать,
	# даже если в фокусе нет кнопки.
	if event.is_action_pressed("ui_start_game"):
		get_viewport().set_input_as_handled()
		_on_play_pressed()
		return
	# A на геймпаде может не резолвиться в ui_start_game при другой раскладке —
	# ловим джойстик напрямую.
	if event is InputEventJoypadButton and event.pressed \
			and (event as InputEventJoypadButton).button_index == JOY_BUTTON_A:
		get_viewport().set_input_as_handled()
		_on_play_pressed()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			# ЛКМ по кнопкам обрабатывают сами Button; клик мимо — старт игры.
			if not _play_button.get_global_rect().has_point(mb.position) \
					and not _camera_button.get_global_rect().has_point(mb.position):
				get_viewport().set_input_as_handled()
				_on_play_pressed()


# ---------------------------------------------------------------- публичный API

func is_open() -> bool:
	return _open


func has_started() -> bool:
	return _started


func is_camera_iso() -> bool:
	return _iso


## Нажать «ИГРАТЬ» программно (из теста или по A на геймпаде).
func press_play() -> void:
	_on_play_pressed()


## Переключить угол камеры программно (из теста).
func toggle_camera() -> void:
	_toggle_camera()


func camera_label() -> String:
	return _camera_button.text


# ------------------------------------------------------------------- внутреннее

func _on_play_pressed() -> void:
	if not _open or _started:
		return
	_started = true
	# Экран остаётся «открытым», пока main не применит старт: это гарантирует,
	# что подтверждение Enter/A не проскочит в игровой ход. _finish() снимает его.
	_root.visible = false
	started.emit(_iso)


## Снимает стартовый экран окончательно. Зовёт main после применения старта.
func finish() -> void:
	_open = false
	_root.visible = false


func _toggle_camera() -> void:
	_iso = not _iso
	_update_camera_label()
	camera_toggled.emit(_iso)


func _update_camera_label() -> void:
	_camera_button.text = TITLE_CAM_ISO if _iso else TITLE_CAM_DIRECT
