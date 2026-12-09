extends Node

## Пользовательские настройки: разрешение окна, полноэкранный режим, mute.
##
## Автолоад `GameSettings` (см. project.godot). Загружает настройки из
## user://settings.cfg при старте и сразу применяет их, поэтому выбор игрока
## переживает перезапуск игры.
##
## ВАЖНО про масштабирование: в project.godot стоит
## stretch/mode="canvas_items" + aspect="expand". Значит `content_scale_size`
## задаёт логическое разрешение 2D. Мы держим его равным реальному размеру
## окна — так 2D рисуется 1:1 без апскейла и мыла на 2K/4K.
##
## В headless-режиме (тесты) DisplayServer недоступен — все вызовы окна
## пропускаются, но значения сохраняются, чтобы UI и тесты могли их читать.

signal changed

const CONFIG_PATH := "user://settings.cfg"
const SECTION := "display"
const KEY_RESOLUTION := "resolution_index"
const KEY_FULLSCREEN := "fullscreen"

## Пресеты оконного режима. Все 16:9, чтобы вёрстка вела себя предсказуемо.
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]
## Ниже этого комикс и HUD начинают тесно — окно не даём сжать.
const MIN_SIZE := Vector2i(1024, 576)
const DEFAULT_INDEX := 1

var _resolution_index := DEFAULT_INDEX
var _fullscreen := false
var _config := ConfigFile.new()


func _ready() -> void:
	_load()
	_apply_window()
	# Имя окна и иконка в заголовке — мелочь, но заметная.
	if not _headless():
		DisplayServer.window_set_min_size(MIN_SIZE)


# ---------------------------------------------------------------- публичный API

func resolution_index() -> int:
	return _resolution_index


func resolution() -> Vector2i:
	return RESOLUTIONS[clampi(_resolution_index, 0, RESOLUTIONS.size() - 1)]


func resolution_count() -> int:
	return RESOLUTIONS.size()


func resolution_label(index: int) -> String:
	var res: Vector2i = RESOLUTIONS[clampi(index, 0, RESOLUTIONS.size() - 1)]
	return "%d × %d" % [res.x, res.y]


func is_fullscreen() -> bool:
	return _fullscreen


## Выбрать пресет по индексу. Применяется сразу и сохраняется.
func set_resolution_index(index: int) -> void:
	var clamped := clampi(index, 0, RESOLUTIONS.size() - 1)
	if clamped == _resolution_index:
		return
	_resolution_index = clamped
	_apply_window()
	_save()
	changed.emit()


func set_fullscreen(value: bool) -> void:
	if value == _fullscreen:
		return
	_fullscreen = value
	_apply_window()
	_save()
	changed.emit()


func toggle_fullscreen() -> void:
	set_fullscreen(not _fullscreen)


## Следующий пресет по кругу (для кнопки-переключателя).
func cycle_resolution() -> void:
	set_resolution_index((_resolution_index + 1) % RESOLUTIONS.size())


## Подпись для кнопки в меню.
func mode_label() -> String:
	if _fullscreen:
		return "Экран: Полный"
	return "Экран: %s" % resolution_label(_resolution_index)


func window_title() -> String:
	return "Срочная доставка в Сектор-10"


# ------------------------------------------------------------------- внутреннее

func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


## Применить размер окна, режим и логическое разрешение 2D.
func _apply_window() -> void:
	if _headless():
		return
	var res := resolution()
	if _fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		# В полноэкранном режиме логическое поле — размер самого экрана,
		# иначе 2D апскейлится с меньшего буфера.
		res = DisplayServer.screen_get_size()
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(res)
		_center_window(res)

	var tree := get_tree()
	if tree != null and tree.root != null:
		tree.root.content_scale_size = res


## Окно по центру текущего монитора с учётом рабочей области.
func _center_window(res: Vector2i) -> void:
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var pos := usable.position + (usable.size - res) / 2
	pos.x = maxi(pos.x, usable.position.x)
	pos.y = maxi(pos.y, usable.position.y)
	DisplayServer.window_set_position(pos)


func _load() -> void:
	if _config.load(CONFIG_PATH) != OK:
		return
	var raw = _config.get_value(SECTION, KEY_RESOLUTION, DEFAULT_INDEX)
	var index := DEFAULT_INDEX
	if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
		index = int(raw)
	_resolution_index = clampi(index, 0, RESOLUTIONS.size() - 1)
	_fullscreen = bool(_config.get_value(SECTION, KEY_FULLSCREEN, false))


func _save() -> void:
	_config.set_value(SECTION, KEY_RESOLUTION, _resolution_index)
	_config.set_value(SECTION, KEY_FULLSCREEN, _fullscreen)
	var err := _config.save(CONFIG_PATH)
	if err != OK:
		push_warning("GameSettings: не удалось сохранить %s (%d)" % [CONFIG_PATH, err])
