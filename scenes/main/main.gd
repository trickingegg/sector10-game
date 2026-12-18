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
@onready var _narration: NarrationBox = $NarrationBox
@onready var _toast: CornerToast = $CornerToast
@onready var _bark_toast: CornerToast = $BarkToast
@onready var _comic: ComicPlayer = $ComicPlayer

var _sim: GridSimulator = null
var _level_index := 0
var _busy := false
var _busy_elapsed := 0.0
var _aiming := false
var _aim_dir: Vector2i = GridSimulator.DIR_UP
## Направление, для которого сейчас нарисован предпросмотр (ZERO = нет превью).
var _preview_dir: Vector2i = Vector2i.ZERO
## id уровня -> звёзды за прохождение. Суммы считаются отсюда, поэтому
## повторная победа после Z не накручивает счётчик.
var _level_stars: Dictionary = {}
var _final_shown := false
## Стыковые комиксы показываются один раз за сессию.
var _floor2_shown := false
var _finale_shown := false
## Что сделать после закрытия текущего комикса (переход по сюжету).
var _after_comic: Callable = Callable()
## id уровня -> true, если доставка закончилась тёплой (>= 25°C).
var _warm_levels: Dictionary = {}
## Золотой пропуск 1.5 выдаётся за прохождение секретного Межэтажья.
var _golden_pass := false
## Остаток паузы сборки диорамы: realtime-таймер в это время стоит.
var _assembly_left := 0.0
## Диалоги, которые уже показывались автоматически (повтор — по клавише L).
var _shown_dialogues: Dictionary = {}
## Вступления, которые уже проиграны в этой сессии.
var _shown_intros: Dictionary = {}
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
## Рестарты подряд в одной комнате: третий — повод для радиобарка.
var _room_restarts := 0
## Барки из res://data/narrative/barks.json.
var _barks: Dictionary = {}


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
	_comic.finished.connect(_on_comic_finished)
	_comic.page_started.connect(_on_comic_page_started)
	_comic.step_started.connect(_on_comic_step_started)
	_narration.narration_opened.connect(_on_narration_opened)
	_narration.narration_closed.connect(_on_narration_closed)
	_barks = NarrativeData.load_json(NarrativeData.BARKS_PATH)
	# Тост и барк не лезут поверх пауз: спрашивают у main, свободен ли экран.
	_toast.is_blocked = _is_overlay_open
	_bark_toast.is_blocked = _is_overlay_open
	if _board.is_iso() != _start.is_camera_iso():
		_board.toggle_camera_angle()
	_gameplay_started = false


## Любой модальный оверлей, кроме самих тостов.
func _is_overlay_open() -> bool:
	if _dialogue != null and _dialogue.is_open():
		return true
	if _narration != null and _narration.is_open():
		return true
	if _comic != null and _comic.is_playing():
		return true
	return false


func _on_narration_opened(mode: String, _level_id: String) -> void:
	# Интерком приглушает музыку мягко; вступительный диалог — нет.
	_audio.set_intercom_filter(mode == NarrationBox.MODE_INTERCOM)
	_toast.hide_now()
	_bark_toast.hide_now()


func _on_narration_closed(_mode: String, _level_id: String) -> void:
	_audio.set_intercom_filter(false)


## Звуковые хуки комикса: смена страницы даёт тему, шаг — SFX.
func _on_comic_page_started(_page: int, bgm_hint: String) -> void:
	if bgm_hint.is_empty() or _audio == null:
		return
	_audio.play_sfx(bgm_hint)


func _on_comic_step_started(_page: int, _panel: int, _step: int,
		data: Dictionary) -> void:
	var sfx_id := str(data.get("sfx_id", ""))
	if sfx_id.is_empty() or _audio == null:
		return
	_audio.play_sfx(sfx_id)


## Комикс закончился (досмотрен или пропущен). Если после него запланирован
## переход (лифт/финал) — выполняем; для интро под ним уже открыт диалог.
func _on_comic_finished(_skipped: bool) -> void:
	if _after_comic.is_valid():
		var callback := _after_comic
		_after_comic = Callable()
		callback.call()


## Реактивный радиобарк: одна реплика из barks.json, без паузы.
func _bark(key: String) -> void:
	if key.is_empty() or _barks.is_empty():
		return
	var line := NarrativeData.pick(_barks.get(key, []))
	if line.is_empty():
		return
	_bark_toast.show_line(CornerToast.KIND_BARK, line)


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
	# Комикс тоже пауза: иначе таймер 1.5 шёл бы под непрозрачным оверлеем.
	if _is_overlay_open():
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

	# Любой модальный оверлей (радиодиалог, интро/интерком, комикс) забирает
	# ввод целиком — листает его сама панель.
	if _is_overlay_open():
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
	if not _gameplay_started or _is_overlay_open() or _hud.is_elevator_visible() \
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
	if not _gameplay_started or _hud.is_elevator_visible() or _is_overlay_open() \
			or _sim == null or _final_shown or _busy \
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


## Клавиша L: повтор текущего диалога; если у комнаты диалога нет —
## открываем интерком (слот 1, при повторном нажатии — слот 2).
func _show_dialogue_for_current() -> void:
	var key := _level_key(_level_index)
	if key.is_empty():
		return
	if _dialogue.show_dialogue(key):
		_shown_dialogues[key] = true
		return
	_narration.toggle_intercom(key)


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
		_shown_dialogues[key] = true


## Вступительный диалог комнаты из narrative.json (2–4 реплики, с паузой).
## Показывается один раз за сессию, только когда игровой поток уже идёт.
func _maybe_show_intro(index: int) -> void:
	if not _gameplay_started:
		return
	var key := _level_key(index)
	if key.is_empty() or _shown_intros.has(key):
		return
	if not _narration.has_intro(key):
		return
	if _narration.show_intro(key):
		_shown_intros[key] = true


## Тост входа на уровень: угол экрана, без паузы, 3.5 с.
func _maybe_show_entry_toast(index: int) -> void:
	if not _gameplay_started:
		return
	var key := _level_key(index)
	if key.is_empty():
		return
	var lines := NarrativeData.level_lines(_narration.db(), key, "entry_toast")
	var line := NarrativeData.pick(lines)
	if line.is_empty():
		return
	_toast.show_line(CornerToast.KIND_TOAST, line)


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
		_audio.play_rhythm_sfx("bump", _session_moves)
		return

	_session_moves += 1
	_busy = true
	_busy_elapsed = 0.0
	_clear_preview()
	_apply_aim_filter(false)
	_audio.play_rhythm_sfx("magnet", _session_moves)
	_platform.highlight_coil(dir)
	_platform.spark(dir)
	_board.kick_camera(dir)
	# Удар по лабораторному пропсу: короткая пружинка у ближайших стен.
	_board.squash_props(_bumped_props(res, dir))
	_sync_temp()
	if not res.collected_heaters.is_empty():
		_board.apply_collected_heaters(res.collected_heaters)
		_audio.play_rhythm_sfx("heater", _session_moves)
		_bark("heater")
	if not res.destroyed_fragile.is_empty():
		_board.apply_destroyed(res.destroyed_fragile)
		_board.screen_shake(0.12)
		_audio.play_rhythm_sfx("crack", _session_moves)
		_bark("drywall")
	elif res.rotated:
		_board.flash_rotator(res.rotator_pivot)
		_audio.play_rhythm_sfx("rotator", _session_moves)
	elif res.rotation_jammed:
		_audio.play_rhythm_sfx("jam", _session_moves)
		_bark("jam")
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
		_audio.play_rhythm_sfx("bump", _session_moves)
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
	_audio.play_rhythm_sfx("defeat", _session_moves)
	_apply_aim_filter(false)


func _on_victory(res: GridSimulator.MoveResult) -> void:
	var warm := _sim.temp_enabled \
		and _sim.current_temp_float >= float(_sim.temp_warm_threshold)
	# Пишем по id уровня, а не инкрементом: Z на экране победы возвращает
	# PLAYING, и повторное прохождение не должно начислять звёзды дважды.
	_warm_levels[_sim.level_id] = warm
	_level_stars[_sim.level_id] = res.stars
	# Барк по итоговой температуре: 1–24 °C — холодная, 35 °C и выше — горячая.
	if _sim.temp_enabled:
		var temp := _sim.current_temp_float
		if temp >= 1.0 and temp <= 24.0:
			_bark("cold_delivery")
		elif temp >= 35.0:
			_bark("hot_delivery")

	_hud.show_victory_stars(res.stars)
	_busy = true
	_busy_elapsed = 0.0
	var exit_dir := _portal_exit_dir()
	_platform.highlight_coil(exit_dir)
	# Звук термо-шлюза: переход в новую комнату сбрасывает температуру на 60°C.
	_audio.play_rhythm_sfx("gate", _session_moves)
	# Вылет в портал, затем следующая комната с температурой 60°C.
	_platform.play_portal_exit(exit_dir, _advance_level)


## Порядок прохождения задаёт LevelRegistry: секретное Межэтажье 1.5
## в основную цепочку не входит и открывается только через лифт.
func _advance_level() -> void:
	var id := _sim.level_id if _sim != null else ""
	if id == ELEVATOR_AFTER:
		# После уровня V — стыковой комикс перед лифтом (один раз за сессию).
		if not _floor2_shown:
			_floor2_shown = true
			_play_story_comic("floor2", _show_elevator)
			return
		_show_elevator()
		return
	if id == SECRET_ID:
		_golden_pass = true
		_show_elevator()
		return
	if id == FINAL_ID:
		# После уровня X — финальный комикс перед экраном «Демо пройдено».
		if not _finale_shown:
			_finale_shown = true
			_play_story_comic("finale", _show_final)
			return
		_show_final()
		return
	var next_id := LevelRegistry.next_main_id(id)
	var index := LevelRegistry.index_of(next_id) if not next_id.is_empty() else -1
	if index < 0:
		_show_final()
		return
	_load_level(index)


## Запустить сюжетный комикс поверх игры; после закрытия — вызвать next.
func _play_story_comic(comic_id: String, next: Callable) -> void:
	_dialogue.close()
	_narration.close()
	_toast.hide_now()
	_bark_toast.hide_now()
	_busy = false
	_busy_elapsed = 0.0
	_hud.hide_defeat()
	_after_comic = next
	_comic.play(comic_id)


func _show_elevator() -> void:
	# Оверлей лифта сам живёт в HUD: незакрытый диалог скрыл бы его целиком.
	_dialogue.close()
	_narration.close()
	_toast.hide_now()
	_bark_toast.hide_now()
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


func _stars_total() -> int:
	var total := 0
	for raw in _level_stars.values():
		total += int(raw)
	return total


func _on_start_pressed(iso: bool) -> void:
	_gameplay_started = true
	if _board.is_iso() != iso:
		_board.toggle_camera_angle()
	# Интро-комикс идёт при каждом нажатии «ИГРАТЬ» и полностью перекрывает
	# экран. Диалог level_01 открывается синхронно под ним: после 8-го кадра
	# или Esc игрок сразу видит открытую панель Алисы.
	_comic.play("intro")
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
	# Сначала спрашиваем ядро: если откат запрещён (пустая история, заморозка),
	# анимации не трогаем — иначе платформа застынет на середине хода.
	if not _sim.undo():
		return
	_kill_anims()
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
	# Третий рестарт подряд в одной комнате — повод для реплики по радио.
	_room_restarts += 1
	if _room_restarts >= 3:
		_room_restarts = 0
		_bark(_restart_bark_key())


## Пол комнаты по её id: Секторы I–V и Межэтажье 1.5 — Этаж 1, VI–X — Этаж 2.
func _restart_bark_key() -> String:
	var id := _sim.level_id if _sim != null else ""
	if id == SECRET_ID or id == "level_01":
		return "restart_floor1"
	var number := id.trim_prefix("level_").to_int()
	if number >= 6:
		return "restart_floor2"
	if number >= 1:
		return "restart_floor1"
	return "restart_floor3"


func _restart_session() -> void:
	_session_moves = 0
	_session_restarts = 0
	_session_undos = 0
	_warm_levels.clear()
	_level_stars.clear()
	# Новая сессия — снова все вступления и автодиалоги.
	_shown_intros.clear()
	_shown_dialogues.clear()
	_golden_pass = false
	_final_shown = false
	_floor2_shown = false
	_finale_shown = false
	_after_comic = Callable()
	_room_restarts = 0
	_hud.hide_elevator()
	# Без анимации сборки: рестарт должен отвечать мгновенно.
	_load_level(0, false)


# --------------------------------------------------- загрузка и синхронизация

func _load_level(index: int, animate := true) -> void:
	if index < 0 or index >= LevelRegistry.level_paths.size():
		return

	_kill_anims()
	# Закрываем оба диалоговых слоя: они прячут HUD целиком, и незакрытый
	# диалог оставил бы новый уровень без интерфейса.
	_dialogue.close()
	_narration.close()
	_toast.hide_now()
	_bark_toast.hide_now()
	_room_restarts = 0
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

	if _sim.level_id == SECRET_ID:
		_hud.set_secret_level(_sim.curator)
	else:
		_hud.set_level(index, _sim.curator)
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
	_maybe_show_intro(index)
	_maybe_show_entry_toast(index)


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
	var warm := float(_sim.temp_warm_threshold)
	if _sim.is_realtime():
		_hud.set_temp_precise(_sim.current_temp_float, _sim.temp_enabled, true,
			float(_sim.temp_start), warm)
	else:
		_hud.set_temp_precise(float(_sim.current_temp), _sim.temp_enabled, false,
			float(_sim.temp_start), warm)


func _kill_anims() -> void:
	_platform.kill_anims()
	_board.kill_anims()
	_clear_preview()
	_platform.scale = Vector3.ONE
	_busy = false
	_busy_elapsed = 0.0
	_aiming = false
	_apply_aim_filter(false)
	# Low-pass интеркома не должен переживать смену комнаты.
	_audio.set_intercom_filter(false)


func _clear_preview() -> void:
	_board.clear_preview()
	_preview_dir = Vector2i.ZERO


func _show_final() -> void:
	_dialogue.close()
	_narration.close()
	_toast.hide_now()
	_bark_toast.hide_now()
	_final_shown = true
	_busy = false
	_busy_elapsed = 0.0
	_hud.hide_defeat()
	_hud.hide_elevator()
	_hud.show_complete(_stars_total(), _warm_main_count(), MAIN_WARM.size(),
		_golden_pass, _session_moves, _session_restarts, _session_undos)


func _portal_exit_dir() -> Vector2i:
	return GridSimulator.SIDE_TO_DIR.get(_sim.portal_side, GridSimulator.DIR_UP)
