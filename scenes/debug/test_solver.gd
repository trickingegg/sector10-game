extends Node

## Этап 1: смоук-проверка ядра симуляции без графики.
## Запуск:
##   <godot> --headless --path <проект> res://scenes/debug/test_solver.tscn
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

## Синтетический turn-уровень: подогреватель на пути вправо.
const HEATER_LEVEL := {
	"id": "test_heater",
	"grid": { "width": 5, "height": 4 },
	"entry": { "side": "bottom", "new_act": true },
	"temp": { "start": 60, "step_cost": 5, "warm_threshold": 25, "enabled": true },
	"platform_start": { "cells": [[0, 2], [1, 2]] },
	"portal": { "cells": [[1, 0], [2, 0]], "side": "top", "active": true },
	"tiles": [{ "pos": [2, 2], "type": "heater", "bonus": 15 }],
	"walls": [],
	"buttons": [],
	"lasers": [],
}

## Синтетический realtime-уровень: таймер 2 °C/с, подогреватель рядом со стартом.
const REALTIME_LEVEL := {
	"id": "test_rt",
	"grid": { "width": 5, "height": 4 },
	"entry": { "side": "bottom", "new_act": true },
	"temp": {
		"start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": true,
		"mode": "realtime", "drain_per_sec": 2.0,
	},
	"platform_start": { "cells": [[0, 2], [1, 2]] },
	"portal": { "cells": [[1, 0], [2, 0]], "side": "top", "active": true },
	"tiles": [{ "pos": [2, 2], "type": "heater", "bonus": 15 }],
	"walls": [],
	"buttons": [],
	"lasers": [],
}

## Синтетический уровень: платформа упирается в пустоту при движении вправо.
const VOID_LEVEL := {
	"id": "test_void",
	"grid": { "width": 5, "height": 5 },
	"entry": { "side": "left", "new_act": true },
	"temp": { "start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": false },
	"platform_start": { "cells": [[0, 2], [1, 2]] },
	"portal": { "cells": [], "side": "top", "active": false },
	"tiles": [{ "pos": [4, 2], "type": "void" }],
	"walls": [],
	"buttons": [],
	"lasers": [],
}

var _failures := 0


func _ready() -> void:
	print("=== test_solver: солвер по уровням I-X + Межэтажье 1.5 ===")
	LevelSolver.validate_sequence(LEVELS)

	print("")
	print("=== Межэтажье 1.5: BFS с таймером и без ===")
	var secret := _read_json(SECRET_LEVEL)
	if secret.is_empty():
		_failures += 1
	else:
		_expect_level(LevelSolver.solve_level(secret, true), 9, "1.5 без температуры")
		_expect_level(LevelSolver.solve_level(secret), 9, "1.5 с температурой")

	print("")
	print("=== undo после обычного хода (level_03) ===")
	_check_undo_after_move()

	print("")
	print("=== undo после поражения (пустота) ===")
	_check_undo_after_defeat()

	print("")
	print("=== подогреватель: подбор и откат (turn mode) ===")
	_check_heater_turn()

	print("")
	print("=== realtime: тик, R, запрет undo на 0 C ===")
	_check_realtime_timer()

	print("")
	print("=== realtime: undo не возвращает бонус ===")
	_check_realtime_undo()

	print("")
	if _failures == 0:
		print("ИТОГ: все проверки пройдены")
	else:
		printerr("ИТОГ: провалено проверок: %d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _expect_level(report: LevelSolver.SolveReport, moves: int, label: String) -> void:
	_expect(report.solvable, "%s решаем" % label, report.note)
	_expect(report.min_moves == moves, "%s: минимум %d ходов" % [label, moves], "%d" % report.min_moves)


func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_expect(false, "открыть %s" % path)
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if data is Dictionary:
		return data
	_expect(false, "разобрать %s" % path)
	return {}


## Подогреватель срабатывает на пролёте; в turn-режиме undo возвращает его на доску.
func _check_heater_turn() -> void:
	var sim := GridSimulator.new()
	sim.load_level(HEATER_LEVEL)
	_expect(sim.is_realtime() == false, "синтетика в пошаговом режиме")

	var cells_before := sim.platform_cells.duplicate()
	var temp_before := sim.current_temp
	_expect(sim.heaters.size() == 1, "на доске 1 подогреватель", "%d" % sim.heaters.size())

	var res := sim.simulate_move(GridSimulator.DIR_RIGHT)
	_expect(res.outcome == GridSimulator.MoveOutcome.MOVED, "ход RIGHT", _outcome_name(res.outcome))
	_expect(res.collected_heaters == [Vector2i(2, 2)], "подбор на пролёте через [2,2]",
		str(res.collected_heaters))
	_expect(sim.platform_cells.has(Vector2i(4, 2)) and not sim.platform_cells.has(Vector2i(2, 2)),
		"платформа пролетела подогреватель без остановки", str(sim.platform_cells))
	_expect(sim.heaters.is_empty(), "подогреватель снят с доски")
	_expect(sim.current_temp == temp_before - 5, "60 - 5 за ход, +15 за подогреватель зажаты в 60",
		"%d C" % sim.current_temp)

	_expect(sim.undo() == true, "undo после подбора возвращает true")
	_expect(sim.platform_cells == cells_before, "позиция откатилась")
	_expect(sim.heaters.size() == 1 and sim.heaters.has(Vector2i(2, 2)),
		"подогреватель вернулся на доску")
	_expect(sim.current_temp == temp_before, "температура откатилась", "%d C" % sim.current_temp)


## В realtime таймер тикает только в PLAYING; на 0 C undo запрещён, R сбрасывает всё.
func _check_realtime_timer() -> void:
	var sim := GridSimulator.new()
	sim.load_level(REALTIME_LEVEL)
	_expect(sim.is_realtime(), "режим realtime распознан")
	_expect(is_equal_approx(sim.current_temp_float, 60.0), "старт 60.0", "%f" % sim.current_temp_float)

	sim.tick_realtime(1.0)
	_expect(is_equal_approx(sim.current_temp_float, 58.0), "1 с = -2.0 C", "%f" % sim.current_temp_float)
	sim.tick_realtime(0.5)
	_expect(is_equal_approx(sim.current_temp_float, 57.0), "0.5 с = -1.0 C", "%f" % sim.current_temp_float)

	sim.tick_realtime(100.0)
	_expect(sim.status == GridSimulator.Status.DEFEAT_FROZEN, "на 0 C — DEFEAT_FROZEN",
		_status_name(sim.status))
	_expect(is_equal_approx(sim.current_temp_float, 0.0), "температура зажата на 0.0")

	var frozen := sim.current_temp_float
	sim.tick_realtime(3.0)
	_expect(is_equal_approx(sim.current_temp_float, frozen), "вне PLAYING таймер стоит")
	_expect(sim.undo() == false, "на 0 C undo запрещён")

	sim.restart()
	_expect(sim.status == GridSimulator.Status.PLAYING, "R вернул PLAYING")
	_expect(is_equal_approx(sim.current_temp_float, 60.0), "R сбросил таймер", "%f" % sim.current_temp_float)
	_expect(sim.heaters.size() == 1, "R вернул подогреватель")


## Undo в realtime откатывает позицию, но не таймер и не уже потраченный бонус.
func _check_realtime_undo() -> void:
	var sim := GridSimulator.new()
	sim.load_level(REALTIME_LEVEL)
	var start_cells := sim.platform_cells.duplicate()

	var res := sim.simulate_move(GridSimulator.DIR_RIGHT)
	_expect(res.outcome == GridSimulator.MoveOutcome.MOVED, "ход RIGHT", _outcome_name(res.outcome))
	_expect(res.collected_heaters.size() == 1, "подогреватель собран на пролёте",
		str(res.collected_heaters))
	_expect(is_equal_approx(sim.current_temp_float, 60.0), "бонус поднял до 60.0",
		"%f" % sim.current_temp_float)

	sim.tick_realtime(2.0)
	var before_undo := sim.current_temp_float
	_expect(sim.undo() == true, "undo в realtime возвращает true")
	_expect(sim.platform_cells == start_cells, "позиция откатилась на старт")
	_expect(sim.status == GridSimulator.Status.PLAYING, "статус PLAYING")
	_expect(is_equal_approx(sim.current_temp_float, before_undo), "таймер не откатился",
		"%f" % sim.current_temp_float)
	_expect(sim.heaters.size() == 0, "потраченный подогреватель не вернулся на доску")

	var again := sim.simulate_move(GridSimulator.DIR_RIGHT)
	_expect(again.collected_heaters.is_empty(), "повторный ход не даёт бонус снова")
	_expect(sim.current_temp_float <= before_undo, "бонус не задублирован",
		"%f" % sim.current_temp_float)

	sim.restart()
	_expect(sim.current_temp_float == 60.0 and sim.heaters.size() == 1, "R восстановил комнату и таймер")
	_expect(sim.platform_cells == start_cells, "R вернул платформу на старт")


func _check_undo_after_move() -> void:
	var sim := GridSimulator.new()
	if not sim.load_from_file("res://data/levels/level_03.json"):
		_expect(false, "загрузка level_03.json")
		return

	var cells_before := sim.platform_cells.duplicate()
	var temp_before := sim.current_temp
	_expect(sim.undo() == false, "undo на пустой истории возвращает false")

	var res := sim.simulate_move(GridSimulator.DIR_RIGHT)
	_expect(res.outcome == GridSimulator.MoveOutcome.MOVED, "ход RIGHT засчитан", _outcome_name(res.outcome))
	_expect(sim.platform_cells != cells_before, "платформа сдвинулась", str(sim.platform_cells))
	_expect(sim.current_temp < temp_before, "температура списалась", "%d -> %d C" % [temp_before, sim.current_temp])

	var cells_after := sim.platform_cells.duplicate()
	var temp_after := sim.current_temp

	_expect(sim.undo() == true, "undo после хода возвращает true")
	_expect(sim.platform_cells == cells_before, "клетки восстановлены", str(sim.platform_cells))
	_expect(sim.current_temp == temp_before, "температура восстановлена", "%d C" % sim.current_temp)
	_expect(sim.status == GridSimulator.Status.PLAYING, "статус PLAYING", _status_name(sim.status))
	_expect(sim.platform_cells != cells_after or sim.current_temp != temp_after, "состояние хода откатилось")
	_expect(sim.undo() == false, "история после отката пуста")


func _check_undo_after_defeat() -> void:
	var sim := GridSimulator.new()
	sim.load_level(VOID_LEVEL)

	var cells_before := sim.platform_cells.duplicate()
	var res := sim.simulate_move(GridSimulator.DIR_RIGHT)
	_expect(res.outcome == GridSimulator.MoveOutcome.DEFEAT_VOID, "ход в пустоту = поражение", _outcome_name(res.outcome))
	_expect(sim.status == GridSimulator.Status.DEFEAT_VOID, "статус DEFEAT_VOID", _status_name(sim.status))

	_expect(sim.undo() == true, "undo с экрана поражения возвращает true")
	_expect(sim.status == GridSimulator.Status.PLAYING, "статус снова PLAYING", _status_name(sim.status))
	_expect(sim.platform_cells == cells_before, "позиция до гибели восстановлена", str(sim.platform_cells))
	_expect(sim.undo() == false, "история после отката пуста")

	sim.restart()
	_expect(sim.status == GridSimulator.Status.PLAYING and sim.platform_cells == cells_before, "restart возвращает старт")


func _expect(cond: bool, label: String, detail: String = "") -> void:
	var suffix := "" if detail.is_empty() else " (%s)" % detail
	if cond:
		print("  OK   %s%s" % [label, suffix])
	else:
		_failures += 1
		printerr("  FAIL %s%s" % [label, suffix])


func _status_name(s: GridSimulator.Status) -> String:
	return GridSimulator.Status.keys()[s]


func _outcome_name(o: GridSimulator.MoveOutcome) -> String:
	return GridSimulator.MoveOutcome.keys()[o]
