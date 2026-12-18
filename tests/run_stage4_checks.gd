extends Node

## Headless-проверка интеграции основного экрана и Input Map (Этап 4).

const MAIN_SCENE := "res://scenes/main/main.tscn"
const MOVE_ACTIONS: Array[String] = [
	"move_up", "move_down", "move_left", "move_right",
]

var _checks := 0
var _failures := 0


func _ready() -> void:
	print("=== Sector-10: интеграция управления (Этап 4) ===")
	await _check_main_flow_and_counters()
	_check_input_map()
	print("---")
	if _failures == 0:
		print("ИТОГ: %d проверок пройдено" % _checks)
	else:
		printerr("ИТОГ: %d из %d проверок провалено" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _check_main_flow_and_counters() -> void:
	print("-- старт, блокировка ввода и счётчики --")
	var packed := load(MAIN_SCENE) as PackedScene
	_check("main: PackedScene загружена", packed != null)
	if packed == null:
		return

	var main := packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var start: StartScreen = main.get_node("StartScreen")
	var box: DialogueBox = main.get_node("DialogueBox")
	var sim: GridSimulator = main.get("_sim")
	_check("main: стартовый экран открыт", start.is_open())
	_check("main: при запуске диалог закрыт", not box.is_open())
	if sim == null:
		_fail("main: симулятор создан")
		main.queue_free()
		await get_tree().process_frame
		return

	var state_before_start := sim.get_state_key()
	main.call("_unhandled_input", _action_event("move_right"))
	_check("main: до старта move_right не меняет sim state",
		sim.get_state_key() == state_before_start)
	_check("main: до старта счётчик ходов равен нулю",
		int(main.get("_session_moves")) == 0)

	start.press_play()
	await get_tree().process_frame
	_check("main: press_play включает игровой поток",
		bool(main.get("_gameplay_started")))
	_check("main: press_play открывает диалог level_01",
		box.is_open() and box.current_key() == "level_01")
	await get_tree().process_frame
	var dialogue_panel := box.get_node("Root/Panel") as Control
	var left_portrait := box.get_node("Root/Panel/Inner/LeftBlock/Portrait") as Control
	var right_portrait := box.get_node("Root/Panel/Inner/RightBlock/Portrait") as Control
	var panel_rect := dialogue_panel.get_global_rect()
	_check("диалог: левый портрет не обрезается рамкой панели",
		panel_rect.encloses(left_portrait.get_global_rect()))
	_check("диалог: правый портрет не обрезается рамкой панели",
		panel_rect.encloses(right_portrait.get_global_rect()))
	_check("диалог: панель остаётся внутри игрового окна",
		box.get_viewport().get_visible_rect().encloses(panel_rect))
	box.skip()
	_check("main: skip закрывает стартовый диалог", not box.is_open())

	# Комикс непрозрачен и блокирует игру: ход под ним не проходит.
	var comic: ComicPlayer = main.get_node("ComicPlayer")
	_check("main: после ИГРАТЬ идёт интро-комикс", comic.is_playing())
	var state_under_comic := sim.get_state_key()
	main.call("_unhandled_input", _action_event("move_right"))
	await get_tree().process_frame
	_check("main: под комиксом ход не проходит",
		sim.get_state_key() == state_under_comic
			and int(main.get("_session_moves")) == 0)
	comic.skip()
	await get_tree().create_timer(0.35).timeout
	_check("main: комикс закрыт по skip", not comic.is_playing())

	var state_before_move := sim.get_state_key()
	main.call("_unhandled_input", _action_event("move_right"))
	await _wait_for_move(main)
	_check("main: ход после skip меняет sim state",
		sim.get_state_key() != state_before_move)
	_check("main: _unhandled_input увеличил счётчик ходов",
		int(main.get("_session_moves")) == 1)

	main.call("_do_restart")
	_check("main: _do_restart увеличил счётчик рестартов",
		int(main.get("_session_restarts")) == 1)
	_check("main: рестарт восстановил исходное состояние",
		sim.get_state_key() == state_before_move)

	main.call("_unhandled_input", _action_event("move_right"))
	await _wait_for_move(main)
	_check("main: второй ход увеличил счётчик до двух",
		int(main.get("_session_moves")) == 2)
	var state_before_undo := sim.get_state_key()
	main.call("_do_undo")
	_check("main: успешный _do_undo увеличил счётчик",
		int(main.get("_session_undos")) == 1)
	_check("main: undo восстановил состояние до хода",
		sim.get_state_key() == state_before_move and sim.get_state_key() != state_before_undo)

	main.call("_restart_session")
	_check("main: _restart_session обнулил счётчики",
		int(main.get("_session_moves")) == 0
		and int(main.get("_session_restarts")) == 0
		and int(main.get("_session_undos")) == 0)
	var hud: GameHUD = main.get_node("HUD")
	hud.show_complete(0, 3, 8, true, 12, 2, 1)
	var stats := hud.get("_complete_stats") as Label
	_check("финал: показывает тёплые доставки и пропуск",
		stats != null and stats.text.contains("3 из 8")
			and stats.text.contains("Золотой пропуск 1.5: ПОЛУЧЕН"))
	_check("финал: показывает ходы, рестарты и откаты",
		stats != null and stats.text.contains("Ходов: 12")
			and stats.text.contains("Рестартов: 2")
			and stats.text.contains("Откатов: 1"))
	main.queue_free()
	await get_tree().process_frame
	# Дать AudioServer завершить короткие процедурные эффекты перед quit.
	await get_tree().create_timer(0.2).timeout


func _wait_for_move(main: Node) -> void:
	var elapsed := 0.0
	while bool(main.get("_busy")) and elapsed < 2.0:
		await get_tree().create_timer(0.05).timeout
		elapsed += 0.05
	await get_tree().process_frame


func _check_input_map() -> void:
	print("-- Input Map: геймпад --")
	for action in MOVE_ACTIONS:
		var events := _events_for(action)
		var expected_button := _dpad_button(action)
		var expected_axis := _dpad_axis(action)
		var has_dpad := false
		var has_motion := false
		for event in events:
			if event is InputEventJoypadButton:
				has_dpad = has_dpad or (event as InputEventJoypadButton).button_index == expected_button
			elif event is InputEventJoypadMotion:
				var motion := event as InputEventJoypadMotion
				has_motion = has_motion or (motion.axis == expected_axis.axis
					and is_equal_approx(motion.axis_value, expected_axis.value))
		_check("%s: D-pad button" % action, has_dpad)
		_check("%s: joypad motion" % action, has_motion)
		_check("%s: deadzone около 0.45" % action,
			absf(InputMap.action_get_deadzone(action) - 0.45) <= 0.02)

	_check("aim_hold: L1 shoulder button",
		_has_joy_button("aim_hold", JOY_BUTTON_LEFT_SHOULDER))
	_check("aim_hold: L2 trigger motion",
		_has_joy_motion("aim_hold", JOY_AXIS_TRIGGER_LEFT, 1.0))
	_check("undo: кнопка B", _has_joy_button("undo", JOY_BUTTON_B))
	_check("restart: кнопка Y", _has_joy_button("restart", JOY_BUTTON_Y))
	_check("toggle_camera: кнопка R1",
		_has_joy_button("toggle_camera", JOY_BUTTON_RIGHT_SHOULDER))
	_check("ui_start_game: кнопка A", _has_joy_button("ui_start_game", JOY_BUTTON_A))


func _dpad_button(action: String) -> int:
	match action:
		"move_up":
			return JOY_BUTTON_DPAD_UP
		"move_down":
			return JOY_BUTTON_DPAD_DOWN
		"move_left":
			return JOY_BUTTON_DPAD_LEFT
		"move_right":
			return JOY_BUTTON_DPAD_RIGHT
	return -1


func _dpad_axis(action: String) -> Dictionary:
	match action:
		"move_up":
			return {"axis": JOY_AXIS_LEFT_Y, "value": -1.0}
		"move_down":
			return {"axis": JOY_AXIS_LEFT_Y, "value": 1.0}
		"move_left":
			return {"axis": JOY_AXIS_LEFT_X, "value": -1.0}
		"move_right":
			return {"axis": JOY_AXIS_LEFT_X, "value": 1.0}
	return {"axis": -1, "value": 0.0}


func _events_for(action: String) -> Array[InputEvent]:
	if not InputMap.has_action(action):
		_check("InputMap содержит %s" % action, false)
		return []
	return InputMap.action_get_events(action)


func _has_joy_button(action: String, button: int) -> bool:
	for event in _events_for(action):
		if event is InputEventJoypadButton \
				and (event as InputEventJoypadButton).button_index == button:
			return true
	return false


func _has_joy_motion(action: String, axis: int, value: float) -> bool:
	for event in _events_for(action):
		if event is InputEventJoypadMotion:
			var motion := event as InputEventJoypadMotion
			if motion.axis == axis and is_equal_approx(motion.axis_value, value):
				return true
	return false


func _action_event(action: String) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("PASS: %s" % label)
	else:
		_fail(label)


func _fail(label: String) -> void:
	_failures += 1
	printerr("FAIL: %s" % label)
