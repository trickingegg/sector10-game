# **Исходный код: Core Simulation Engine**

## **res://scripts/core/grid\_simulator.gd**

```
class_name GridSimulator
extends RefCounted

enum Status {
	PLAYING,
	VICTORY,
	DEFEAT_VOID,
	DEFEAT_LASER,
	DEFEAT_FROZEN,
}

enum MoveOutcome {
	NO_OP,
	MOVED,
	VICTORY,
	DEFEAT_VOID,
	DEFEAT_LASER,
	DEFEAT_FROZEN,
}

const DIR_UP := Vector2i(0, -1)
const DIR_DOWN := Vector2i(0, 1)
const DIR_LEFT := Vector2i(-1, 0)
const DIR_RIGHT := Vector2i(1, 0)

const ALL_DIRS: Array[Vector2i] = [DIR_UP, DIR_DOWN, DIR_LEFT, DIR_RIGHT]

const SIDE_TO_DIR := {
	"top": DIR_UP,
	"bottom": DIR_DOWN,
	"left": DIR_LEFT,
	"right": DIR_RIGHT,
}


class StateSnapshot extends RefCounted:
	var cells: Array[Vector2i] = []
	var temp: int = 60
	var fragile_walls: Dictionary = {} # Vector2i -> true
	var pressed_buttons: Dictionary = {} # Vector2i -> true
	var lasers_active: bool = true
	var portal_active: bool = true
	var status: Status = Status.PLAYING


class MoveResult extends RefCounted:
	var outcome: MoveOutcome = MoveOutcome.NO_OP
	var dir: Vector2i = Vector2i.ZERO
	var start_cells: Array[Vector2i] = []
	var end_cells: Array[Vector2i] = []
	var path: Array = [] # Array of Array[Vector2i] — промежуточные позиции для анимации
	var steps_moved: int = 0
	var destroyed_fragile: Array[Vector2i] = []
	var triggered_buttons: Array[Vector2i] = []
	var rotated: bool = false
	var rotation_jammed: bool = false
	var rotator_pivot: Vector2i = Vector2i(-1, -1)
	var rotator_dir: String = "" # "cw" | "ccw"
	var entered_portal: bool = false
	var temp_after: int = 60
	var stars: int = 0


# Метаданные и статическая геометрия уровня
var level_id: String = ""
var width: int = 6
var height: int = 6
var entry_side: String = ""

var temp_enabled: bool = false
var temp_start: int = 60
var temp_step_cost: int = 0
var temp_warm_threshold: int = 25

var start_cells: Array[Vector2i] = []
var solid_walls: Dictionary = {} # Vector2i -> true
var initial_fragile_walls: Dictionary = {} # Vector2i -> true
var voids: Dictionary = {} # Vector2i -> true
var rotators: Dictionary = {} # Vector2i -> "cw" | "ccw"
var buttons: Dictionary = {} # Vector2i -> true
var lasers: Dictionary = {} # Vector2i -> true

var portal_cells: Dictionary = {} # Vector2i -> true
var portal_side: String = "top"
var portal_initial_active: bool = true

# Изменяемое состояние комнаты
var platform_cells: Array[Vector2i] = []
var current_temp: int = 60
var fragile_walls: Dictionary = {}
var pressed_buttons: Dictionary = {}
var lasers_active: bool = true
var portal_active: bool = true
var status: Status = Status.PLAYING
var undo_stack: Array[StateSnapshot] = []


func load_from_file(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("GridSimulator: cannot open %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GridSimulator: invalid JSON in %s" % path)
		return false
	load_level(parsed)
	return true


func load_level(data: Dictionary) -> void:
	level_id = str(data.get("id", "unknown"))
	var grid_cfg: Dictionary = data.get("grid", {})
	width = int(grid_cfg.get("width", 6))
	height = int(grid_cfg.get("height", 6))

	var entry_cfg: Dictionary = data.get("entry", {})
	entry_side = str(entry_cfg.get("side", ""))

	var temp_cfg: Dictionary = data.get("temp", {})
	temp_enabled = bool(temp_cfg.get("enabled", false))
	temp_start = int(temp_cfg.get("start", 60))
	temp_step_cost = int(temp_cfg.get("step_cost", 0))
	temp_warm_threshold = int(temp_cfg.get("warm_threshold", 25))

	start_cells.clear()
	var start_cfg: Dictionary = data.get("platform_start", {})
	for raw_cell in start_cfg.get("cells", []):
		start_cells.append(_to_vec2i(raw_cell))
	start_cells = canonical_cells(start_cells)

	solid_walls.clear()
	initial_fragile_walls.clear()
	for w in data.get("walls", []):
		var pos := _to_vec2i(w["pos"])
		var w_type := str(w.get("type", "solid"))
		if w_type == "fragile" or w_type == "drywall":
			initial_fragile_walls[pos] = true
		else:
			solid_walls[pos] = true

	voids.clear()
	rotators.clear()
	for t in data.get("tiles", []):
		var pos := _to_vec2i(t["pos"])
		var t_type := str(t.get("type", ""))
		if t_type == "void":
			voids[pos] = true
		elif t_type == "rotator":
			rotators[pos] = str(t.get("direction", "cw"))

	buttons.clear()
	for b in data.get("buttons", []):
		var pos := _to_vec2i(b["pos"] if typeof(b) == TYPE_DICTIONARY else b)
		buttons[pos] = true

	lasers.clear()
	for l in data.get("lasers", []):
		var pos := _to_vec2i(l["pos"] if typeof(l) == TYPE_DICTIONARY else l)
		lasers[pos] = true

	portal_cells.clear()
	var portal_cfg: Dictionary = data.get("portal", {})
	portal_side = str(portal_cfg.get("side", "top"))
	portal_initial_active = bool(portal_cfg.get("active", true))
	for raw_cell in portal_cfg.get("cells", []):
		portal_cells[_to_vec2i(raw_cell)] = true

	restart()


func restart() -> void:
	platform_cells = _copy_cells(start_cells)
	current_temp = temp_start
	fragile_walls = initial_fragile_walls.duplicate()
	pressed_buttons.clear()
	lasers_active = not lasers.is_empty()
	portal_active = portal_initial_active
	status = Status.PLAYING
	undo_stack.clear()


func create_snapshot() -> StateSnapshot:
	var snap := StateSnapshot.new()
	snap.cells = _copy_cells(platform_cells)
	snap.temp = current_temp
	snap.fragile_walls = fragile_walls.duplicate()
	snap.pressed_buttons = pressed_buttons.duplicate()
	snap.lasers_active = lasers_active
	snap.portal_active = portal_active
	snap.status = status
	return snap


func restore_snapshot(snap: StateSnapshot) -> void:
	platform_cells = _copy_cells(snap.cells)
	current_temp = snap.temp
	fragile_walls = snap.fragile_walls.duplicate()
	pressed_buttons = snap.pressed_buttons.duplicate()
	lasers_active = snap.lasers_active
	portal_active = snap.portal_active
	status = snap.status


# Откат на Z работает в том числе сразу с экрана поражения (X, L, 0°C)
func undo() -> bool:
	if undo_stack.is_empty():
		return false
	var snap: StateSnapshot = undo_stack.pop_back()
	restore_snapshot(snap)
	return true


# commit = false: чистый предпросмотр траектории и точки остановки без изменения состояния
func simulate_move(dir: Vector2i, commit: bool = true) -> MoveResult:
	var res := MoveResult.new()
	res.dir = dir
	res.start_cells = _copy_cells(platform_cells)
	res.end_cells = _copy_cells(platform_cells)
	res.temp_after = current_temp

	if status != Status.PLAYING or not ALL_DIRS.has(dir):
		return res

	# Рабочие копии состояния для детерминированного расчёта
	var cur_cells := _copy_cells(platform_cells)
	var work_fragile := fragile_walls.duplicate()
	var work_pressed := pressed_buttons.duplicate()
	var work_lasers_active := lasers_active
	var work_portal_active := portal_active

	# Круги R, на которых платформа УЖЕ стоит в начале хода, игнорируются на этот рывок
	var ignored_rotators: Dictionary = {}
	for c in cur_cells:
		if rotators.has(c):
			ignored_rotators[c] = true

	var state_changed := false
	var hazard_outcome := MoveOutcome.MOVED

	while true:
		var next_cells: Array[Vector2i] = [cur_cells[0] + dir, cur_cells[1] + dir]

		# 1. Проверка выхода в портал E (узкая 1x1 или широкая 2x1 дверь в наружной стене)
		if _is_portal_exit(cur_cells, next_cells, dir, work_portal_active):
			res.entered_portal = true
			break

		# 2. Одновременная проверка обеих целевых клеток на блокирующие препятствия
		var blocked := false
		for nc in next_cells:
			if _is_blocking(nc, work_fragile):
				blocked = true

		if blocked:
			# Фиксируем ВСЕ взаимодействия одновременно (например, левый край в #, правый в D)
			for nc in next_cells:
				if work_fragile.has(nc):
					work_fragile.erase(nc)
					res.destroyed_fragile.append(nc)
					state_changed = true
				if buttons.has(nc) and not work_pressed.has(nc):
					work_pressed[nc] = true
					work_lasers_active = false
					work_portal_active = true
					res.triggered_buttons.append(nc)
					state_changed = true
			break

		# 3. Путь свободен — сдвигаемся на 1 клетку
		cur_cells = canonical_cells(next_cells)
		res.steps_moved += 1
		res.path.append(_copy_cells(cur_cells))

		# 4. Проверка опасностей в пути (провал X или активный лазер L)
		hazard_outcome = _check_hazards(cur_cells, work_lasers_active)
		if hazard_outcome != MoveOutcome.MOVED:
			break

		# 5. Проверка наезда на новый поворотный круг R (магнитный захват-петля 1x1)
		var hit_pivot := Vector2i(-1, -1)
		for c in cur_cells:
			if rotators.has(c) and not ignored_rotators.has(c):
				hit_pivot = c
				break

		if hit_pivot != Vector2i(-1, -1):
			res.rotator_pivot = hit_pivot
			res.rotator_dir = str(rotators[hit_pivot])
			var other := cur_cells[1] if cur_cells[0] == hit_pivot else cur_cells[0]
			var new_other := _rotate_around(hit_pivot, other, res.rotator_dir)

			# Без обратного разворота: если целевая клетка занята — остановка на R без поворота
			if _is_blocking(new_other, work_fragile):
				res.rotation_jammed = true
			else:
				cur_cells = canonical_cells([hit_pivot, new_other])
				res.rotated = true
				hazard_outcome = _check_hazards(cur_cells, work_lasers_active)
			break

	# Защита от нулевого хода: сдвига нет, ничего не сломано/нажато, в портал не зашли
	if res.steps_moved == 0 and not state_changed and not res.entered_portal:
		res.outcome = MoveOutcome.NO_OP
		return res

	# Единое правило расхода температуры: списывается за КАЖДЫЙ валидный ход
	var new_temp := current_temp - temp_step_cost if temp_enabled else current_temp
	var final_outcome := MoveOutcome.MOVED
	var new_status := Status.PLAYING

	if hazard_outcome == MoveOutcome.DEFEAT_VOID:
		final_outcome = MoveOutcome.DEFEAT_VOID
		new_status = Status.DEFEAT_VOID
	elif hazard_outcome == MoveOutcome.DEFEAT_LASER:
		final_outcome = MoveOutcome.DEFEAT_LASER
		new_status = Status.DEFEAT_LASER
	elif temp_enabled and new_temp <= 0:
		new_temp = 0
		final_outcome = MoveOutcome.DEFEAT_FROZEN
		new_status = Status.DEFEAT_FROZEN
	elif res.entered_portal:
		final_outcome = MoveOutcome.VICTORY
		new_status = Status.VICTORY
		res.stars = 3 if (not temp_enabled or new_temp >= temp_warm_threshold) else 1

	res.outcome = final_outcome
	res.end_cells = _copy_cells(cur_cells)
	res.temp_after = new_temp

	if commit:
		undo_stack.append(create_snapshot())
		platform_cells = _copy_cells(cur_cells)
		current_temp = new_temp
		fragile_walls = work_fragile
		pressed_buttons = work_pressed
		lasers_active = work_lasers_active
		portal_active = work_portal_active
		status = new_status

	return res


# Канонический ключ состояния доски для BFS-солвера (без дублирования состояний)
func get_state_key() -> String:
	var c := canonical_cells(platform_cells)
	var parts: Array[String] = [
		"%d,%d|%d,%d" % [c[0].x, c[0].y, c[1].x, c[1].y],
		"F:" + _serialize_vec_set(fragile_walls),
		"B:" + _serialize_vec_set(pressed_buttons),
		"L:%d" % (1 if lasers_active else 0),
		"P:%d" % (1 if portal_active else 0),
	]
	return ";".join(parts)


func _is_portal_exit(
	cur_cells: Array[Vector2i],
	next_cells: Array[Vector2i],
	dir: Vector2i,
	is_active: bool
) -> bool:
	if not is_active:
		return false
	if SIDE_TO_DIR.get(portal_side, Vector2i.ZERO) != dir:
		return false

	# Собираем все «передние» клетки платформы, которые на этом шаге выходят за границу side
	var front_cells: Array[Vector2i] = []
	for i in range(2):
		if not _in_bounds(next_cells[i]):
			front_cells.append(cur_cells[i])

	if front_cells.is_empty():
		return false

	# Все передние клетки (1 при входе носом или 2 при входе боком) должны попасть в проём
	for fc in front_cells:
		if not portal_cells.has(fc):
			return false
	return true


func _is_blocking(pos: Vector2i, work_fragile: Dictionary) -> bool:
	if not _in_bounds(pos):
		return true
	if solid_walls.has(pos):
		return true
	if work_fragile.has(pos):
		return true
	if buttons.has(pos):
		return true
	return false


func _check_hazards(cells: Array[Vector2i], is_lasers_active: bool) -> MoveOutcome:
	for c in cells:
		if voids.has(c):
			return MoveOutcome.DEFEAT_VOID
		if is_lasers_active and lasers.has(c):
			return MoveOutcome.DEFEAT_LASER
	return MoveOutcome.MOVED


# Поворот на 90° в координатах сетки (+X вправо, +Y вниз; в 3D Godot +Y вверх -> cw = -90° по Y)
func _rotate_around(pivot: Vector2i, other: Vector2i, rot_dir: String) -> Vector2i:
	var v := other - pivot
	if rot_dir == "ccw":
		return pivot + Vector2i(v.y, -v.x)
	return pivot + Vector2i(-v.y, v.x)


func _in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < width and pos.y >= 0 and pos.y < height


static func canonical_cells(cells: Array[Vector2i]) -> Array[Vector2i]:
	if cells.size() == 2:
		if cells[1].x < cells[0].x or (cells[1].x == cells[0].x and cells[1].y < cells[0].y):
			return [cells[1], cells[0]]
		return [cells[0], cells[1]]
	return cells.duplicate()


static func _copy_cells(cells: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(c)
	return out


static func _to_vec2i(raw: Variant) -> Vector2i:
	if raw is Vector2i:
		return raw
	return Vector2i(int(raw[0]), int(raw[1]))


static func _serialize_vec_set(dict: Dictionary) -> String:
	var keys: Array[Vector2i] = []
	for k in dict.keys():
		keys.append(k)
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x or (a.x == b.x and a.y < b.y)
	)
	var out: Array[String] = []
	for k in keys:
		out.append("%d,%d" % [k.x, k.y])
	return ",".join(out)
```

