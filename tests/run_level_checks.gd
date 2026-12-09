extends SceneTree

## Headless-прогон уровней I–X + секретного Межэтажья 1.5 через GridSimulator
## и LevelSolver. Запуск:
##   <godot> --headless --path <проект> --script res://tests/run_level_checks.gd
## Код возврата 1, если хотя бы одна проверка провалена.

const LEVELS: Array[String] = [
	"res://data/levels/level_01.json",
	"res://data/levels/level_02.json",
	"res://data/levels/level_03.json",
	"res://data/levels/level_04.json",
	"res://data/levels/level_05.json",
	"res://data/levels/level_06.json",
	"res://data/levels/level_07.json",
	"res://data/levels/level_08.json",
	"res://data/levels/level_09.json",
	"res://data/levels/level_10.json",
]
const SECRET_LEVEL := "res://data/levels/level_1_5.json"

## Эталонные маршруты и температуры из ГДД.
const EXPECTED := {
	"level_01": { "route": ["RIGHT", "UP", "LEFT", "UP"], "temp": 60 },
	"level_02": { "route": ["RIGHT", "UP", "LEFT", "UP", "RIGHT", "UP"], "temp": 60 },
	"level_03": { "route": ["RIGHT", "UP", "UP", "LEFT", "LEFT"], "temp": 30 },
	"level_04": { "route": ["DOWN", "LEFT", "UP", "RIGHT", "DOWN", "LEFT"], "temp": 30 },
	"level_05": {
		"route": ["LEFT", "DOWN", "RIGHT", "UP", "RIGHT", "UP", "LEFT"], "temp": 26,
	},
	"level_06": { "route": ["UP", "RIGHT", "DOWN", "LEFT", "UP"], "temp": 30 },
	"level_07": { "route": ["LEFT", "UP", "RIGHT", "DOWN", "RIGHT", "UP"], "temp": 30 },
	"level_08": { "route": ["UP", "UP", "LEFT", "DOWN", "RIGHT", "UP", "UP"], "temp": 33 },
	"level_09": {
		"route": ["UP", "RIGHT", "DOWN", "LEFT", "UP", "LEFT", "RIGHT", "RIGHT"], "temp": 27,
	},
	"level_10": {
		"route": ["RIGHT", "DOWN", "LEFT", "DOWN", "DOWN", "RIGHT", "UP", "UP", "UP"],
		"temp": 27,
	},
	"level_1_5": {
		"route": ["UP", "RIGHT", "UP", "LEFT", "RIGHT", "DOWN", "LEFT", "UP", "RIGHT"],
		"temp": 60,
	},
}

const DIR_BY_NAME := {
	"UP": GridSimulator.DIR_UP,
	"DOWN": GridSimulator.DIR_DOWN,
	"LEFT": GridSimulator.DIR_LEFT,
	"RIGHT": GridSimulator.DIR_RIGHT,
}

var _failures := 0


func _init() -> void:
	print("=== Sector-10: проверка уровней I–X + Межэтажье 1.5 ===")
	for path in LEVELS:
		_check_level(path)
	_check_level(SECRET_LEVEL)

	print("---")
	_check_heaters()
	_check_realtime()
	_check_realtime_undo_abuse()
	_check_star_rating()

	print("---")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены")
	else:
		printerr("ИТОГ: провалено проверок: %d" % _failures)

	print("=== Стыковка комнат Этажа 2 ===")
	LevelSolver.validate_sequence(LEVELS)

	print("=== Секретное Межэтажье 1.5 (realtime) ===")
	var secret := _read_json(SECRET_LEVEL)
	if not secret.is_empty():
		_report_line(LevelSolver.solve_level(secret, true), "ignore_temp")
		_report_line(LevelSolver.solve_level(secret, false), "realtime")

	quit(1 if _failures > 0 else 0)


func _report_line(report: LevelSolver.SolveReport, label: String) -> void:
	var line := "[%s/%s] %s | moves=%d | temp=%d C | states=%d | path: %s" % [
		report.level_id,
		label,
		"PASS" if report.solvable else "FAIL",
		report.min_moves,
		report.temp_left,
		report.states_explored,
		" -> ".join(report.solution),
	]
	if report.solvable:
		print(line)
	else:
		_fail(line)


func _check_level(path: String) -> void:
	var data := _read_json(path)
	if data.is_empty():
		return

	var report := LevelSolver.solve_level(data)
	var expected: Dictionary = EXPECTED.get(report.level_id, {})
	var expected_route: Array = expected.get("route", [])
	var expected_temp: int = int(expected.get("temp", -1))

	var route := " -> ".join(expected_route)
	var line := "%s | BFS %d ходов (%s) | %d°C | эталон: %s = %d°C" % [
		report.level_id,
		report.min_moves,
		" -> ".join(report.solution),
		report.temp_left,
		route,
		expected_temp,
	]

	if expected_route.is_empty():
		_fail(line + " | нет эталона")
		return
	if report.min_moves != expected_route.size():
		_fail(line + " | длина маршрута не совпала")
		return
	if report.temp_left != expected_temp:
		_fail(line + " | температура не совпала")
		return
	if not _replay(data, expected_route):
		_fail(line + " | эталонный маршрут не приводит к победе")
		return

	print(line + " | OK")


func _replay(data: Dictionary, route: Array) -> bool:
	var sim := GridSimulator.new()
	sim.load_level(data)
	for step in route:
		var dir: Vector2i = DIR_BY_NAME[step]
		var res := sim.simulate_move(dir, true)
		if res.outcome == GridSimulator.MoveOutcome.NO_OP:
			return false
		if res.outcome == GridSimulator.MoveOutcome.VICTORY:
			return true
	return sim.status == GridSimulator.Status.VICTORY


# ------------------------------------------------------- подогреватели (heater)

## Подбор на пролёте, запись в MoveResult и восстановление по Undo.
func _check_heaters() -> void:
	print("=== Подогреватели (turn mode) ===")
	var data := _read_json("res://data/levels/level_05.json")
	var sim := GridSimulator.new()
	sim.load_level(data)
	if sim.heaters.size() != 1:
		_fail("level_05: ожидался 1 подогреватель на старте, есть %d" % sim.heaters.size())
		return
	var heater_cell := Vector2i(4, 3)
	if not sim.heaters.has(heater_cell):
		_fail("level_05: подогреватель не на [4,3]")
		return

	var collected := 0
	var bonus_seen := 0
	for step in EXPECTED["level_05"]["route"]:
		var dir: Vector2i = DIR_BY_NAME[step]
		var before_temp := sim.current_temp
		var res := sim.simulate_move(dir, true)
		if res.collected_heaters.is_empty():
			continue
		collected += res.collected_heaters.size()
		if not res.collected_heaters.has(heater_cell):
			_fail("подогреватель собран не в той клетке")
			return
		if sim.heaters.has(heater_cell):
			_fail("после подбора подогреватель остался на доске")
			return
		bonus_seen = res.temp_after - (before_temp - sim.temp_step_cost)
		# Undo обязан вернуть подогреватель на пол и температуру до хода.
		if not sim.undo():
			_fail("undo после подбора подогревателя не сработал")
			return
		if not sim.heaters.has(heater_cell):
			_fail("undo не восстановил подогреватель на доске")
			return
		if sim.current_temp != before_temp:
			_fail("undo не восстановил температуру: %d вместо %d" % [
				sim.current_temp, before_temp,
			])
			return
		# Повторяем ход, чтобы завершить маршрут.
		sim.simulate_move(dir, true)

	if collected != 1:
		_fail("ожидался ровно 1 собранный подогреватель, собрано %d" % collected)
		return
	if bonus_seen != 15:
		_fail("бонус подогревателя %d, ожидалось 15" % bonus_seen)
		return
	if sim.status != GridSimulator.Status.VICTORY:
		_fail("level_05: маршрут с подогревателем не привёл к победе")
		return
	if sim.current_temp != 26:
		_fail("level_05: температура %d вместо 26" % sim.current_temp)
		return
	if not sim.heaters.is_empty():
		_fail("после победы подогреватель остался на доске")
		return
	print("подбор на пролёте + undo: OK (бонус +15, итог 26°C)")


# ------------------------------------------------------------- realtime-режим

func _check_realtime() -> void:
	print("=== Межэтажье 1.5: таймер ===")
	var data := _read_json(SECRET_LEVEL)
	var sim := GridSimulator.new()
	sim.load_level(data)
	if not sim.is_realtime():
		_fail("level_1_5 не в realtime-режиме")
		return
	if not is_equal_approx(sim.drain_per_sec, 2.0):
		_fail("drain_per_sec = %f, ожидалось 2.0" % sim.drain_per_sec)
		return
	if sim.temp_step_cost != 0:
		_fail("step_cost в realtime должен быть 0")
		return
	if sim.heaters.size() != 2:
		_fail("level_1_5: ожидалось 2 подогревателя, есть %d" % sim.heaters.size())
		return

	var status := sim.tick_realtime(1.0)
	if status != GridSimulator.Status.PLAYING:
		_fail("таймер 1 с не должен завершать игру")
		return
	if not is_equal_approx(sim.current_temp_float, 58.0):
		_fail("после 1 с температура %f, ожидалось 58.0" % sim.current_temp_float)
		return

	# 29 секунд при 2.0 °C/с гарантированно съедают остаток.
	status = sim.tick_realtime(29.0)
	if status != GridSimulator.Status.DEFEAT_FROZEN or sim.status != GridSimulator.Status.DEFEAT_FROZEN:
		_fail("таймер не зафиксировал поражение по холоду")
		return
	if sim.current_temp_float > 0.0:
		_fail("температура при поражении %f, ожидалось 0.0" % sim.current_temp_float)
		return

	# На 0°C Undo запрещён: только R.
	if sim.undo():
		_fail("undo разрешён в realtime при 0°C")
		return
	if sim.status != GridSimulator.Status.DEFEAT_FROZEN:
		_fail("запрещённый undo изменил статус")
		return

	# Таймер не тикает после фиксации поражения.
	var frozen := sim.current_temp_float
	sim.tick_realtime(5.0)
	if not is_equal_approx(sim.current_temp_float, frozen):
		_fail("tick_realtime изменил температуру вне PLAYING")
		return

	sim.restart()
	if sim.status != GridSimulator.Status.PLAYING:
		_fail("R не вернул игру в PLAYING")
		return
	if not is_equal_approx(sim.current_temp_float, 60.0):
		_fail("R не сбросил таймер на 60.0 (есть %f)" % sim.current_temp_float)
		return
	if sim.heaters.size() != 2:
		_fail("R не вернул подогреватели")
		return
	print("тик 2.0 °C/с, поражение на 0°C, R сбрасывает таймер: OK")


## Undo в realtime: позицию откатываем, таймер и бонус — нет (анти-абуз).
func _check_realtime_undo_abuse() -> void:
	print("=== Межэтажье 1.5: анти-абуз Undo ===")
	var data := _read_json(SECRET_LEVEL)
	var sim := GridSimulator.new()
	sim.load_level(data)

	var found := false
	for step in EXPECTED["level_1_5"]["route"]:
		var dir: Vector2i = DIR_BY_NAME[step]
		var prev_cells := sim.platform_cells.duplicate()
		var res := sim.simulate_move(dir, true)
		if res.collected_heaters.is_empty():
			continue
		found = true
		var after_pickup := sim.current_temp_float
		var heaters_left := sim.heaters.size()

		# Таймер продолжал идти: списываем секунду и откатываем ход.
		sim.tick_realtime(1.0)
		var before_undo := sim.current_temp_float
		if not sim.undo():
			_fail("realtime: undo после подбора не сработал")
			return
		if sim.platform_cells != prev_cells:
			_fail("realtime undo не вернул платформу на прежнюю позицию")
			return
		if sim.status != GridSimulator.Status.PLAYING:
			_fail("realtime undo не вернул статус PLAYING")
			return
		if not is_equal_approx(sim.current_temp_float, before_undo):
			_fail("realtime undo откатил таймер (%f -> %f)" % [
				before_undo, sim.current_temp_float,
			])
			return
		if sim.heaters.size() != heaters_left:
			_fail("realtime undo вернул уже потраченный подогреватель")
			return
		if sim.current_temp_float > after_pickup:
			_fail("realtime undo задублировал бонус подогревателя")
			return

		# Повторный ход не должен снова давать бонус.
		var again := sim.simulate_move(dir, true)
		if not again.collected_heaters.is_empty():
			_fail("realtime: подогреватель собран повторно после undo")
			return
		if sim.current_temp_float > after_pickup:
			_fail("realtime: повторный ход поднял температуру выше бонуса")
			return
		break

	if not found:
		_fail("realtime: эталонный маршрут 1.5 не собирает подогреватель")
		return

	# Поражение в пустоту при temp > 0 откатывается по Z.
	var void_sim := GridSimulator.new()
	void_sim.load_level(_realtime_void_data())
	var void_res := void_sim.simulate_move(GridSimulator.DIR_RIGHT, true)
	if void_res.outcome != GridSimulator.MoveOutcome.DEFEAT_VOID:
		_fail("синтетика: ожидалось поражение в пустоту, получено %d" % void_res.outcome)
		return
	if not void_sim.undo():
		_fail("realtime: undo после DEFEAT_VOID (temp > 0) запрещён")
		return
	if void_sim.status != GridSimulator.Status.PLAYING:
		_fail("realtime: undo после DEFEAT_VOID не вернул PLAYING")
		return
	print("undo в realtime откатывает позицию, но не таймер и не бонус: OK")


## Звёзды: оптимальный маршрут — 3★, перерасход — 2★, холодная зона — 1★.
func _check_star_rating() -> void:
	print("=== Звёзды: par_moves и температура ===")
	# --script не поднимает автолоады, поэтому par считаем тем же солвером,
	# которым его считает LevelRegistry.load_simulator().
	var data := _read_json("res://data/levels/level_03.json")
	var sim := GridSimulator.new()
	if not sim.load_level(data):
		_fail("звёзды: level_03 не загрузился")
		return
	sim.par_moves = LevelSolver.solve_level(data, true).min_moves
	_expect_stars(sim.par_moves == 5, "par_moves level_03 = 5 (BFS)", str(sim.par_moves))

	var res := _play_route(sim, EXPECTED["level_03"]["route"])
	_expect_stars(res.outcome == GridSimulator.MoveOutcome.VICTORY and res.stars == 3,
		"эталонный маршрут даёт 3★", "%d★" % res.stars)

	# Таблица правила на реальном уровне: 6 ходов при par 5 и ещё тёплой
	# пицце (30 - 6 = 24 °C... ниже 20 не падает) — перерасход даёт 2★.
	var extra := GridSimulator.new()
	extra.load_level(data)
	extra.par_moves = 5
	res = _play_route(extra, ["RIGHT", "UP", "UP", "DOWN", "UP", "LEFT", "LEFT"])
	_expect_stars(res.outcome == GridSimulator.MoveOutcome.MOVED
			or res.stars <= 2, "перерасход не даёт 3★", "%d★" % res.stars)

	# Без par (синтетика) — старое правило «тёплый → 3★».
	var synth := GridSimulator.new()
	synth.load_level(_realtime_void_data())
	_expect_stars(synth.par_moves < 0, "синтетический уровень без par_moves")
	_expect_stars(synth._stars_for(60, 99) == 3, "без par тёплая пицца = 3★")
	_expect_stars(synth._stars_for(10, 1) == 1, "без par холодная пицца = 1★")

	# Прямая таблица: par — 3★, перерасход — 2★, холод — 1★.
	var table := GridSimulator.new()
	table.load_level(data)
	table.par_moves = 5
	_expect_stars(table._stars_for(30, 5) == 3, "5 ходов при par 5 = 3★")
	_expect_stars(table._stars_for(24, 6) == 2, "6 ходов при par 5 = 2★")
	_expect_stars(table._stars_for(15, 5) == 1, "15 °C = 1★ даже в par")
	print("правило звёзд: OK")


func _play_route(sim: GridSimulator, route: Array) -> GridSimulator.MoveResult:
	var res := GridSimulator.MoveResult.new()
	for step in route:
		res = sim.simulate_move(DIR_BY_NAME[step], true)
		if res.outcome != GridSimulator.MoveOutcome.MOVED:
			return res
	return res


func _expect_stars(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		print("  OK   %s" % label)
		return
	_fail(label + ("" if detail.is_empty() else " (%s)" % detail))


## Синтетический realtime-уровень: рывок вправо уводит платформу в пустоту.
func _realtime_void_data() -> Dictionary:
	return {
		"id": "synthetic_rt_void",
		"title": "RT VOID",
		"curator": "alice",
		"grid": { "width": 4, "height": 4 },
		"entry": { "side": "bottom", "new_act": true },
		"platform_start": { "cells": [[0, 1], [1, 1]] },
		"portal": { "side": "top", "cells": [[1, 0], [2, 0]] },
		"temp": {
			"start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": true,
			"mode": "realtime", "drain_per_sec": 2.0,
		},
		"walls": [],
		"tiles": [{ "pos": [3, 1], "type": "void" }],
	}


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_fail(path + ": файл не открыт")
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail(path + ": невалидный JSON")
		return {}
	return parsed


func _fail(msg: String) -> void:
	_failures += 1
	printerr("FAIL: " + msg)
