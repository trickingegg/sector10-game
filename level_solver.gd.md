# **Godot 4 Level Solver & Validator**

`Техническая документация и исходный код ядра системы автоматического поиска решений (BFS) и валидации геометрии стыковки уровней.`

# **Исходный код ядра**

`res://scripts/core/level_solver.gd`

```
class_name LevelSolver
extends RefCounted

const DIR_NAMES := {
	GridSimulator.DIR_UP: "UP",
	GridSimulator.DIR_DOWN: "DOWN",
	GridSimulator.DIR_LEFT: "LEFT",
	GridSimulator.DIR_RIGHT: "RIGHT",
}

const OPPOSITE_SIDE := {
	"top": "bottom",
	"bottom": "top",
	"left": "right",
	"right": "left",
}


class SolveReport extends RefCounted:
	var level_id: String = ""
	var solvable: bool = false
	var solvable_without_temp: bool = false
	var min_moves: int = -1
	var solution: Array[String] = []
	var temp_left: int = 0
	var is_warm_delivery: bool = false
	var states_explored: int = 0
	var note: String = ""


static func solve_level(data: Dictionary, ignore_temp: bool = false) -> SolveReport:
	var report := SolveReport.new()
	var sim := GridSimulator.new()
	sim.load_level(data)
	report.level_id = sim.level_id

	if ignore_temp:
		sim.temp_enabled = false

	var start_snap := sim.create_snapshot()
	var start_key := sim.get_state_key()

	var queue: Array = [{
		"snap": start_snap,
		"path": [] as Array[String],
	}]
	var visited: Dictionary = { start_key: true }
	var head := 0

	while head < queue.size():
		var node: Dictionary = queue[head]
		head += 1
		report.states_explored += 1

		var cur_snap: GridSimulator.StateSnapshot = node["snap"]
		var cur_path: Array[String] = node["path"]

		for dir in GridSimulator.ALL_DIRS:
			sim.restore_snapshot(cur_snap)
			var res := sim.simulate_move(dir, true)

			if res.outcome == GridSimulator.MoveOutcome.NO_OP:
				continue

			var next_path: Array[String] = cur_path.duplicate()
			next_path.append(DIR_NAMES[dir])

			if res.outcome == GridSimulator.MoveOutcome.VICTORY:
				report.solvable = true
				report.solvable_without_temp = true
				report.min_moves = next_path.size()
				report.solution = next_path
				report.temp_left = res.temp_after
				report.is_warm_delivery = (not sim.temp_enabled) or (res.temp_after >= sim.temp_warm_threshold)
				report.note = "OK"
				return report

			if res.outcome == GridSimulator.MoveOutcome.MOVED:
				var next_key := sim.get_state_key()
				if not visited.has(next_key):
					visited[next_key] = true
					queue.append({
						"snap": sim.create_snapshot(),
						"path": next_path,
					})

	# Если не решилось с температурой — проверяем геометрическую проходимость без таймера
	if not ignore_temp and bool(data.get("temp", {}).get("enabled", false)):
		var geom_report := solve_level(data, true)
		if geom_report.solvable:
			report.solvable_without_temp = true
			report.min_moves = geom_report.min_moves
			report.solution = geom_report.solution
			report.note = "Не хватает температуры: геометрия решается за %d ходов (%s)" % [
				geom_report.min_moves, " -> ".join(geom_report.solution)
			]
			return report

	report.note = "Уровень непроходим!"
	return report


static func validate_sequence(level_paths: Array[String]) -> void:
	var prev_portal_side := ""
	var prev_id := ""

	for path in level_paths:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			push_error("LevelSolver: cannot open %s" % path)
			continue

		var data: Dictionary = JSON.parse_string(file.get_as_text())
		var report := solve_level(data)

		var status_str := "PASS" if report.solvable else "FAIL"
		var warm_str := "WARM" if report.is_warm_delivery else "COLD"

		print("[%s] %s | moves=%d | temp=%d°C (%s) | states=%d | path: %s | %s" % [
|---|---|---|---|
			report.level_id,
			report.min_moves,
			report.temp_left,
			warm_str,
			report.states_explored,
			" -> ".join(report.solution),
			report.note,
		])

		# Проверка пространственной стыковки комнат внутри одного акта
		var entry_cfg: Dictionary = data.get("entry", {})
		var cur_entry_side := str(entry_cfg.get("side", ""))
		var is_new_act := bool(entry_cfg.get("new_act", false))

		if prev_portal_side != "" and cur_entry_side != "" and not is_new_act:
			var expected_entry: String = OPPOSITE_SIDE.get(prev_portal_side, "")
			if cur_entry_side != expected_entry:
				push_warning("Стыковка %s -> %s: выход был '%s', ожидался вход '%s', а задан '%s'" % [
					prev_id, report.level_id, prev_portal_side, expected_entry, cur_entry_side
				])

		prev_portal_side = str(data.get("portal", {}).get("side", ""))
		prev_id = report.level_id
```

# **Пример запуска проверки**

`Пример создания тестового запуска в сценoвом узле Godot 4 (временная сцена с узлом Node, запуск по F6):`

```
extends Node

func _ready() -> void:
	LevelSolver.validate_sequence([
		"res://data/levels/level_01.json",
		"res://data/levels/level_02.json",
		"res://data/levels/level_03.json",
		"res://data/levels/level_04.json",
		"res://data/levels/level_05.json",
		"res://data/levels/level_06.json",
	])
```

