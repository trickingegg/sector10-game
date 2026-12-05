extends Node3D

## Контроллер диорамы Этапа 2.
##
## АРХИТЕКТУРА: ни одной игровой формулы здесь нет. Любой вопрос «что будет,
## если рывок в эту сторону?» решается вызовом GridSimulator.simulate_move().
## Сцена только проигрывает то, что вернуло ядро.

const MOVE_ANIM := 0.15
## Страховка от зависания ввода, если колбэк анимации не сработал.
const BUSY_TIMEOUT := 1.2
## Диалоги показываем автоматически только для этих уровней.
const AUTO_DIALOGUES := ["level_01", "level_06"]
## Пауза сборки диорамы: в realtime-режиме таймер в это время не тикает.
const ASSEMBLY_GUARD := 0.62
## Уровни Этажа 1 с таймером: тёплая доставка на всех трёх открывает [1.5].
const FLOOR1_TIMED: Array[String] = ["level_03", "level_04", "level_05"]
## Основные температурные секторы для финального оверлея (III–X).
const MAIN_WARM: Array[String] = [
	"level_03", "level_04", "level_05", "level_06",
	"level_07", "level_08", "level_09", "level_10",
]
const ELEVATOR_AFTER := "level_05"
const FINAL_ID := "level_10"
const SECRET_ID := "level_1_5"
## Мёртвая зона левого стика для рывков (совпадает с deadzone Input Map).
const STICK_DEADZONE := 0.45

const REASON_VOID := "Провал в пустоту"
const REASON_FROZEN := "Пицца остыла: 0°C"
const REASON_LASER := "Разрезан лазером"

@onready var _board: Board3D = $Board3D
@onready var _platform: Platform3D = $Platform3D
@onready var _hud: GameHUD = $HUD
@onready var _dialogue: DialogueBox = $DialogueBox
@onready var _audio: AudioManager = $AudioManager
@onready var _start: StartScreen = $StartScreen

var _sim: GridSimulator = null
var _level_index := 0
var _busy := false
var _busy_elapsed := 0.0
var _aiming := false
var _aim_dir: Vector2i = GridSimulator.DIR_UP
## Направление, для которого сейчас нарисован предпросмотр (ZERO = нет превью).
var _preview_dir: Vector2i = Vector2i.ZERO
var _session_stars := 0
var _session_warm := 0
var _final_shown := false
## id уровня -> true, если доставка закончилась тёплой (>= 25°C).
var _warm_levels: Dictionary = {}
## Золотой пропуск 1.5 выдаётся за прохождение секретного Межэтажья.
var _golden_pass := false
## Остаток паузы сборки диорамы: realtime-таймер в это время стоит.
var _assembly_left := 0.0
## Диалоги, которые уже показывались автоматически (повтор — по клавише L).
var _shown_dialogues: Dictionary = {}
## Последнее применённое состояние DJ-фильтра, чтобы не дёргать Tween каждый кадр.
var _aim_filter_on := false
## Счётчики сессии для финального экрана (скриншот-статистика).
var _session_moves := 0
var _session_restarts := 0
var _session_undos := 0
## Геймпад: направление, удержанное стиком; латч не даёт дублировать рывки,
## пока стик не вернётся в центр (ниже deadzone).
var _stick_dir: Vector2i = Vector2i.ZERO
## Игровой поток стартует только после «ИГРАТЬ» на стартовом экране.
var _gameplay_started := false


func _ready() -> void:
	if LevelRegistry.level_paths.is_empty():
		push_error("LevelRegistry не нашёл ни одного уровня в res://data/levels")
		return
	_hud.elevator_floor_selected.connect(_on_elevator_floor)
	_audio.start_music()
	_load_level(0)
	# Стартовый экран висит поверх живой диорамы level_01: ввод и автодиалог
	# заблокированы, пока игрок не нажмёт «ИГРАТЬ».
	_start.started.connect(_on_start_pressed)
	_start.camera_toggled.connect(_on_start_camera_toggled)
	if _board.is_iso() != _start.is_camera_iso():
		_board.toggle_camera_angle()
	_gameplay_started = false


func _process(delta: float) -> void:
	if _busy:
		_busy_elapsed += delta
		if _busy_elapsed > BUSY_TIMEOUT:
			# Анимация потеряла колбэк — не оставляем игрока без управления.
			_busy = false
			_busy_elapsed = 0.0
	_update_realtime(delta)
	_process_stick(delta)
	_update_aim()


## Тикающий таймер Межэтажья 1.5. Стоит во время сборки диорамы, диалога,
## оверлеев и финала — крутится только когда игрок реально управляет доской.
func _update_realtime(delta: float) -> void:
	if _sim == null or not _sim.is_realtime():
		return
	if _assembly_left > 0.0:
		_assembly_left = maxf(_assembly_left - delta, 0.0)
		return
	if _final_shown or _hud.is_elevator_visible() or _hud.is_complete_visible():
		return
	if _dialogue != null and _dialogue.is_open():
		return
	if not _gameplay_started:
		return
	if _sim.status != GridSimulator.Status.PLAYING:
		return
	var before := _sim.current_temp_float
	var status := _sim.tick_realtime(delta)
	if status == GridSimulator.Status.DEFEAT_FROZEN:
		_sync_temp()
		_on_defeat(REASON_FROZEN)
		return
	if not is_equal_approx(_sim.current_temp_float, before):
		_sync_temp()


# ------------------------------------------------------------------ управление

func _unhandled_input(event: InputEvent) -> void:
	# Стартовый экран забирает весь ввод (кроме самого себя).
	if not _gameplay_started:
		return

	# Пока открыт радиодиалог, игровой ввод полностью заблокирован:
	# реплики листает сам DialogueBox.
	if _dialogue != null and _dialogue.is_open():
		return

	# Оверлей лифта забирает ввод: выбор этажа мышью или клавишами [1] / [2],
	# геймпадом — A/Cross по кнопке в фокусе. B/Circle закрывает оверлей.
	# Ключи уровня [1]/[2] работают всегда, чтобы выбор этажа не зависел от фокуса.
	if _hud != null and _hud.is_elevator_visible():
		if event.is_action_pressed("ui_cancel"):
			_hud.hide_elevator()
			return
		if event is InputEventKey and event.pressed and not event.echo:
			var floor_key: int = event.keycode if event.keycode != 0 else event.physical_keycode
			if floor_key == KEY_2:
				_on_elevator_floor("level_06")
			elif floor_key == KEY_1 and _hud.is_secret_unlocked():
				_on_elevator_floor(SECRET_ID)
		return

	# Z и R отзывчивы всегда: и во время анимации, и на экране поражения.
	if event.is_action_pressed("undo"):
		_do_undo()
		return
	if event.is_action_pressed("restart"):
		_do_restart()
		return
	if event.is_action_pressed("toggle_camera"):
		_board.toggle_camera_angle()
		return

	# Select / Back на геймпаде = клавиша L (повтор журнала связи).
	if _is_joy_button(event, JOY_BUTTON_BACK) and event.is_pressed() and not event.is_echo():
		_show_dialogue_for_current()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
		# Клавиш L и M нет в Input Map — читаем коды напрямую, не трогая project.godot.
		if key == KEY_L:
			_show_dialogue_for_current()
			return
		if key == KEY_M:
			_toggle_mute()
			return
		# Debug-переключение уровней: только в debug-сборке (или Ctrl + [ / ]),
		# чтобы в релизном билде друзья не листали комнаты случайно.
		if _debug_switch_allowed(event, key):
			if key == KEY_BRACKETLEFT:
				_load_level(wrapi(_level_index - 1, 0, LevelRegistry.level_paths.size()))
				return
			if key == KEY_BRACKETRIGHT:
				_load_level(wrapi(_level_index + 1, 0, LevelRegistry.level_paths.size()))
				return
		if _final_shown and (key == KEY_ENTER or key == KEY_KP_ENTER):
			_restart_session()
			return

	if _final_shown or _busy or _aiming or _sim == null:
		return
	if _sim.status != GridSimulator.Status.PLAYING:
		return

	var dir := _event_move_dir(event)
	if dir != Vector2i.ZERO:
		_do_move(dir)


## Направление из события движения. Для клавиш/D-pad — само событие, для
## стика — только если рывок начинается с нуля (лагч против дрожания).
func _event_move_dir(event: InputEvent) -> Vector2i:
	if event is InputEventJoypadMotion:
		return Vector2i.ZERO
	if event.is_action_pressed("move_up"):
		return GridSimulator.DIR_UP
	if event.is_action_pressed("move_down"):
		return GridSimulator.DIR_DOWN
	if event.is_action_pressed("move_left"):
		return GridSimulator.DIR_LEFT
	if event.is_action_pressed("move_right"):
		return GridSimulator.DIR_RIGHT
	return Vector2i.ZERO


## Защита от дублирования стиком: рывок стиком срабатывает только при переходе
## из центра к направлению; повторное нажатие — после возврата в центр.
func _process_stick(_delta: float) -> void:
	var axis := Vector2.ZERO
	var joypads: Array[int] = Input.get_connected_joypads()
	for device in joypads:
		var candidate := Vector2(
			Input.get_joy_axis(device, JOY_AXIS_LEFT_X),
			Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))
		if candidate.length_squared() > axis.length_squared():
			axis = candidate
	var dir := Vector2i.ZERO
	if axis.length() >= STICK_DEADZONE:
		if absf(axis.x) >= absf(axis.y):
			dir = GridSimulator.DIR_RIGHT if axis.x > 0.0 else GridSimulator.DIR_LEFT
		else:
			dir = GridSimulator.DIR_DOWN if axis.y > 0.0 else GridSimulator.DIR_UP
	if dir == Vector2i.ZERO:
		_stick_dir = Vector2i.ZERO
		return
	# Любое отклонение — один рывок. Другое направление тоже не срабатывает,
	# пока стик полностью не вернётся в deadzone.
	if _stick_dir != Vector2i.ZERO:
		return
	_stick_dir = dir
	if not _gameplay_started or _dialogue.is_open() or _hud.is_elevator_visible() \
			or _final_shown or _busy or _aiming or _sim == null:
		return
	if _sim.status != GridSimulator.Status.PLAYING:
		return
	_do_move(dir)


func _is_joy_button(event: InputEvent, button: int) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index == button
	return false


## Debug-переключение уровней доступно в отладочной сборке или через Ctrl + [ / ].
func _debug_switch_allowed(event: InputEventKey, key: int) -> bool:
	if key != KEY_BRACKETLEFT and key != KEY_BRACKETRIGHT:
		return false
	return OS.is_debug_build() or event.ctrl_pressed


## Прицел: пока aim_hold зажат, направление только рисует траекторию.
## Отпустили aim_hold — рывок в последнее выбранное направление.
func _update_aim() -> void:
	if not _gameplay_started or _hud.is_elevator_visible():
		if _aiming:
			_aiming = false
			_clear_preview()
		_apply_aim_filter(false)
		return
	if _dialogue != null and _dialogue.is_open():
		if _aiming:
			_aiming = false
			_clear_preview()
		_apply_aim_filter(false)
		return

	if _sim == null or _final_shown or _busy \
			or _sim.status != GridSimulator.Status.PLAYING:
		if _aiming:
			_aiming = false
			_clear_preview()
		_apply_aim_filter(false)
		return

	if not Input.is_action_pressed("aim_hold"):
		_apply_aim_filter(false)
		if _aiming:
			_aiming = false
			var dir := _aim_dir
			_clear_preview()
			_do_move(dir)
		return

	_aiming = true
	_apply_aim_filter(true)
	var held := _held_direction()
	if held != Vector2i.ZERO:
		_aim_dir = held
	_hud.set_aim_dir(_aim_dir)
	if _preview_dir != _aim_dir:
		_board.draw_preview(_sim.simulate_move(_aim_dir, false))
		_preview_dir = _aim_dir


## DJ low-pass на шине Music: прицел уводит трек в 700 Hz, отпускание — обратно.
## Одновременно включается «прищур»: затемнение кадра и комикс-вставка с лицом.
func _apply_aim_filter(active: bool) -> void:
	if _aim_filter_on == active:
		return
	_aim_filter_on = active
	_audio.set_aim_filter(active)
	_hud.set_aiming(active)
	if active:
		_hud.set_aim_dir(_aim_dir)


func _toggle_mute() -> void:
	_hud.set_muted(_audio.toggle_mute())


## Клавиша L: повтор текущего диалога (автопоказ был только на level_01/level_04).
func _show_dialogue_for_current() -> void:
	var key := _level_key(_level_index)
	if _dialogue.show_dialogue(key):
		_show_dialogue_once(key)


func _show_dialogue_once(key: String) -> void:
	_shown_dialogues[key] = true


func _level_key(index: int) -> String:
	if index < 0 or index >= LevelRegistry.level_paths.size():
		return ""
	var path: String = LevelRegistry.level_paths[index]
	return path.get_file().get_basename()


func _maybe_show_auto_dialogue(index: int) -> void:
	if not _gameplay_started:
		return
	var key := _level_key(index)
	if key == "" or not AUTO_DIALOGUES.has(key):
		return
	if _shown_dialogues.has(key) or not _dialogue.has_dialogue(key):
		return
	if _dialogue.show_dialogue(key):
		_show_dialogue_once(key)


func _held_direction() -> Vector2i:
	if Input.is_action_pressed("move_up"):
		return GridSimulator.DIR_UP
	if Input.is_action_pressed("move_down"):
		return GridSimulator.DIR_DOWN
	if Input.is_action_pressed("move_left"):
		return GridSimulator.DIR_LEFT
	if Input.is_action_pressed("move_right"):
		return GridSimulator.DIR_RIGHT
	return Vector2i.ZERO


# ---------------------------------------------------------------------- ходы

func _do_move(dir: Vector2i) -> void:
	if _sim == null or _busy or _sim.status != GridSimulator.Status.PLAYING:
		return

	var res := _sim.simulate_move(dir, true)
	if res.outcome == GridSimulator.MoveOutcome.NO_OP:
		# Упёрлись в стену вплотную: без хода, но с ударом.
		_platform.shake(0.1)
		_board.screen_shake(0.05)
		_audio.play_sfx("bump")
		return

	_session_moves += 1
	_busy = true
	_busy_elapsed = 0.0
	_clear_preview()
	_apply_aim_filter(false)
	_audio.play_sfx("magnet")
	_platform.highlight_coil(dir)
	_platform.spark(dir)
	_board.kick_camera(dir)
	# Удар по лабораторному пропсу: короткая пружинка у ближайших стен.
	_board.squash_props(_bumped_props(res, dir))
	_sync_temp()
	if not res.collected_heaters.is_empty():
		_board.apply_collected_heaters(res.collected_heaters)
		_audio.play_sfx("heater")
	if not res.destroyed_fragile.is_empty():
		_board.apply_destroyed(res.destroyed_fragile)
		_board.screen_shake(0.12)
		_audio.play_sfx("crack")
	elif res.rotated:
		_board.flash_rotator(res.rotator_pivot)
		_audio.play_sfx("rotator")
	elif res.rotation_jammed:
		_audio.play_sfx("jam")
	_platform.play_move(res, MOVE_ANIM, _on_move_finished.bind(res))


## Клетки solid-пропсов, в которые упирается платформа после рывка.
func _bumped_props(res: GridSimulator.MoveResult, dir: Vector2i) -> Array:
	var out: Array = []
	for cell in res.end_cells:
		var ahead: Vector2i = cell + dir
		if _sim.solid_walls.has(ahead):
			out.append(ahead)
	return out


func _on_move_finished(res: GridSimulator.MoveResult) -> void:
	_busy = false
	_busy_elapsed = 0.0
	_platform.reset_coils()
	# Глухой удар о стену в конце разгона — платформа всегда встаёт «до упора».
	if res.outcome == GridSimulator.MoveOutcome.MOVED and res.steps_moved > 0 \
			and not res.rotated and res.destroyed_fragile.is_empty():
		_audio.play_sfx("bump")
	match res.outcome:
		GridSimulator.MoveOutcome.VICTORY:
			_on_victory(res)
		GridSimulator.MoveOutcome.DEFEAT_VOID:
			_on_defeat(REASON_VOID)
		GridSimulator.MoveOutcome.DEFEAT_FROZEN:
			_on_defeat(REASON_FROZEN)
		GridSimulator.MoveOutcome.DEFEAT_LASER:
			_on_defeat(REASON_LASER)
		_:
			pass


func _on_defeat(reason: String) -> void:
	_hud.show_defeat(reason)
	_platform.shake(0.14)
	_board.screen_shake(0.10)
	_audio.play_sfx("defeat")
	_apply_aim_filter(false)


func _on_victory(res: GridSimulator.MoveResult) -> void:
	_session_stars += res.stars
	var warm := _sim.temp_enabled \
		and _sim.current_temp_float >= float(_sim.temp_warm_threshold)
	if warm:
		_session_warm += 1
	_warm_levels[_sim.level_id] = warm

	_busy = true
	_busy_elapsed = 0.0
	var exit_dir := _portal_exit_dir()
	_platform.highlight_coil(exit_dir)
	# Звук термо-шлюза: переход в новую комнату сбрасывает температуру на 60°C.
	_audio.play_sfx("gate")
	# Вылет в портал, затем следующая комната с температурой 60°C.
	_platform.play_portal_exit(exit_dir, _advance_level)


## Порядок прохождения задаёт LevelRegistry: секретное Межэтажье 1.5
## в основную цепочку не входит и открывается только через лифт.
func _advance_level() -> void:
	var id := _sim.level_id if _sim != null else ""
	if id == ELEVATOR_AFTER:
		_show_elevator()
		return
	if id == SECRET_ID:
		_golden_pass = true
		_show_elevator()
		return
	if id == FINAL_ID:
		_show_final()
		return
	var next_id := LevelRegistry.next_main_id(id)
	var index := LevelRegistry.index_of(next_id) if not next_id.is_empty() else -1
	if index < 0:
		_show_final()
		return
	_load_level(index)


func _show_elevator() -> void:
	_busy = false
	_busy_elapsed = 0.0
	_hud.hide_defeat()
	_hud.hide_complete()
	_hud.show_elevator(_floor1_warm(), _golden_pass)


## Все температурные уровни Этажа 1 (III–V) пройдены тёплыми.
func _floor1_warm() -> bool:
	for id in FLOOR1_TIMED:
		if not bool(_warm_levels.get(id, false)):
			return false
	return true


func _warm_main_count() -> int:
	var count := 0
	for id in MAIN_WARM:
		if bool(_warm_levels.get(id, false)):
			count += 1
	return count


func _on_start_pressed(iso: bool) -> void:
	_gameplay_started = true
	if _board.is_iso() != iso:
		_board.toggle_camera_angle()
	# Стандартный поток: диалог Алисы на level_01 → игра.
	_maybe_show_auto_dialogue(_level_index)
	# Снимаем стартовый экран уже после старта, чтобы Enter/A, нажатые на нём,
	# не прошли в игру как ход.
	_start.finish()


func _on_start_camera_toggled(iso: bool) -> void:
	if _board.is_iso() != iso:
		_board.toggle_camera_angle()


func _on_elevator_floor(floor_id: String) -> void:
	_hud.hide_elevator()
	var index := LevelRegistry.index_of(floor_id)
	if index < 0:
		push_error("Лифт: неизвестный этаж %s" % floor_id)
		return
	_load_level(index)


func _do_undo() -> void:
	if _sim == null:
		return
	_kill_anims()
	if not _sim.undo():
		return
	_session_undos += 1
	_final_shown = false
	_sync_scene()


func _do_restart() -> void:
	if _sim == null:
		return
	_kill_anims()
	if _final_shown:
		_restart_session()
		return
	_session_restarts += 1
	_sim.restart()
	_sync_scene()


func _restart_session() -> void:
	_session_stars = 0
	_session_warm = 0
	_session_moves = 0
	_session_restarts = 0
	_session_undos = 0
	_warm_levels.clear()
	_golden_pass = false
	_final_shown = false
	_hud.hide_elevator()
	# Без анимации сборки: рестарт должен отвечать мгновенно.
	_load_level(0, false)


# --------------------------------------------------- загрузка и синхронизация

func _load_level(index: int, animate := true) -> void:
	if index < 0 or index >= LevelRegistry.level_paths.size():
		return

	_kill_anims()
	_level_index = index
	var path: String = LevelRegistry.level_paths[index]
	_sim = LevelRegistry.load_simulator(path)
	if _sim == null:
		push_error("Не удалось загрузить уровень: %s" % path)
		return

	_board.build(_sim)
	_platform.set_cells(_sim.platform_cells)
	# Пружинистая сборка комнаты из пустоты: только для новой комнаты,
	# при рестарте сессии — мгновенно (драйв > созерцание).
	if animate:
		_board.play_assembly()

	var meta := _read_meta(path)
	if _sim.level_id == SECRET_ID:
		_hud.set_secret_level(str(meta.get("curator", "")))
	else:
		_hud.set_level(index, str(meta.get("curator", "")))
	_sync_temp()
	_hud.hide_defeat()
	_hud.hide_complete()
	_hud.hide_elevator()

	_final_shown = false
	_busy = false
	_busy_elapsed = 0.0
	_aiming = false
	_preview_dir = Vector2i.ZERO
	_assembly_left = ASSEMBLY_GUARD if animate else 0.0
	_apply_aim_filter(false)
	_maybe_show_auto_dialogue(index)


## Мгновенная синхронизация сцены с ядром — после undo() и restart().
func _sync_scene() -> void:
	_platform.set_cells(_sim.platform_cells)
	_board.sync(_sim)
	_sync_temp()
	if _sim.status == GridSimulator.Status.PLAYING:
		_hud.hide_defeat()


## Температура: в realtime-режиме показываем десятые, иначе целые градусы.
func _sync_temp() -> void:
	if _sim == null:
		return
	if _sim.is_realtime():
		_hud.set_temp_precise(_sim.current_temp_float, _sim.temp_enabled, true,
			float(_sim.temp_start))
	else:
		_hud.set_temp(_sim.current_temp, _sim.temp_enabled)


func _kill_anims() -> void:
	_platform.kill_anims()
	_board.kill_anims()
	_clear_preview()
	_platform.scale = Vector3.ONE
	_busy = false
	_busy_elapsed = 0.0
	_aiming = false
	_apply_aim_filter(false)


func _clear_preview() -> void:
	_board.clear_preview()
	_preview_dir = Vector2i.ZERO


func _show_final() -> void:
	_final_shown = true
	_busy = false
	_busy_elapsed = 0.0
	_hud.hide_defeat()
	_hud.hide_elevator()
	_hud.show_complete(_session_stars, _warm_main_count(), MAIN_WARM.size(),
		_golden_pass, _session_moves, _session_restarts, _session_undos)


func _portal_exit_dir() -> Vector2i:
	var dir: Vector2i = GridSimulator.DIR_UP
	var found = GridSimulator.SIDE_TO_DIR.get(_sim.portal_side, null)
	if found is Vector2i:
		dir = found
	return dir


func _read_meta(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}
