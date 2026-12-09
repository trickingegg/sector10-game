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
	var temp_float: float = 60.0
	var fragile_walls: Dictionary = {} # Vector2i -> true
	var pressed_buttons: Dictionary = {} # Vector2i -> true
	var heaters: Dictionary = {} # Vector2i -> int bonus
	var lasers_active: bool = true
	var portal_active: bool = true
	var status: Status = Status.PLAYING


class MoveResult extends RefCounted:
	var outcome: MoveOutcome = MoveOutcome.NO_OP
	var dir: Vector2i = Vector2i.ZERO
	var start_cells: Array[Vector2i] = []
	var end_cells: Array[Vector2i] = []
	var path: Array = [] # Array of Array[Vector2i] - промежуточные позиции для анимации
	var steps_moved: int = 0
	var destroyed_fragile: Array[Vector2i] = []
	var triggered_buttons: Array[Vector2i] = []
	var rotated: bool = false
	var rotation_jammed: bool = false
	var rotator_pivot: Vector2i = Vector2i(-1, -1)
	var rotator_dir: String = "" # "cw" | "ccw"
	var entered_portal: bool = false
	var temp_after: int = 60
	var temp_after_float: float = 60.0
	var collected_heaters: Array[Vector2i] = []
	var stars: int = 0


# Состояние уровня: статические данные и динамика забега
var level_id: String = ""
var width: int = 6
var height: int = 6
var entry_side: String = ""

var temp_enabled: bool = false
var temp_start: int = 60
var temp_step_cost: int = 0
var temp_warm_threshold: int = 25
## Минимум ходов до портала (BFS без таймера). -1 — не посчитан, тогда
## звёзды считаются по старому правилу «тёплый / холодный».
var par_moves: int = -1
## Ниже этой температуры доставка холодная даже при коротком маршруте.
var temp_cold_threshold: int = 20
## Сделано ходов за забег; сбрасывается в restart().
var moves_made: int = 0
## "turn" - цена хода в градусах, "realtime" - убыль по времени в tick_realtime().
var temp_mode: String = "turn"
var drain_per_sec: float = 0.0
## Куратор этажа — только метаданные для визуала ("alice"/"boris").
var curator: String = ""

var start_cells: Array[Vector2i] = []
var solid_walls: Dictionary = {} # Vector2i -> true
## Vector2i -> имя процедурного пропса ("prop" из JSON); визуальные данные.
var solid_props: Dictionary = {}
var initial_fragile_walls: Dictionary = {} # Vector2i -> true
var voids: Dictionary = {} # Vector2i -> true
var rotators: Dictionary = {} # Vector2i -> "cw" | "ccw"
var buttons: Dictionary = {} # Vector2i -> true
var lasers: Dictionary = {} # Vector2i -> true
var initial_heaters: Dictionary = {} # Vector2i -> int bonus

var portal_cells: Dictionary = {} # Vector2i -> true
var portal_side: String = "top"
var portal_initial_active: bool = true

	# Динамика текущего забега
var platform_cells: Array[Vector2i] = []
var current_temp: int = 60
## Дробная температура — источник истины в realtime-режиме.
var current_temp_float: float = 60.0
var fragile_walls: Dictionary = {}
var pressed_buttons: Dictionary = {}
var heaters: Dictionary = {} # Vector2i -> int bonus, оставшиеся на доске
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
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GridSimulator: invalid JSON in %s" % path)
		return false
	return load_level(parsed)


## Возвращает false, если данные уровня не описывают валидную комнату.
func load_level(data: Dictionary) -> bool:
	level_id = str(data.get("id", "unknown"))
	curator = str(data.get("curator", ""))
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
	temp_mode = str(temp_cfg.get("mode", "turn"))
	drain_per_sec = float(temp_cfg.get("drain_per_sec", 0.0))
	temp_cold_threshold = int(temp_cfg.get("cold_threshold", 20))

	start_cells.clear()
	var start_cfg: Dictionary = data.get("platform_start", {})
	for raw_cell in start_cfg.get("cells", []):
		var parsed_cell: Variant = _try_vec2i(raw_cell)
		if parsed_cell == null:
			push_error("GridSimulator %s: platform_start содержит невалидную клетку %s" % [
				level_id, str(raw_cell)])
			return false
		start_cells.append(parsed_cell)
	start_cells = canonical_cells(start_cells)
	if not _is_valid_start(start_cells):
		push_error("GridSimulator %s: платформа должна занимать 2 смежные клетки в границах поля" % level_id)
		return false
	solid_walls.clear()
	solid_props.clear()
	initial_fragile_walls.clear()
	for raw_wall in data.get("walls", []):
		var wall := _entry_pos(raw_wall)
		if wall.is_empty():
			push_error("GridSimulator %s: walls — ожидался {\"pos\": [x, y]}" % level_id)
			return false
		var pos: Vector2i = wall["pos"]
		var w_type := str(_entry_dict(raw_wall).get("type", "solid"))
		if w_type == "fragile" or w_type == "drywall":
			initial_fragile_walls[pos] = true
		else:
			solid_walls[pos] = true
			var prop := str(_entry_dict(raw_wall).get("prop", ""))
			if not prop.is_empty():
				solid_props[pos] = prop

	voids.clear()
	rotators.clear()
	initial_heaters.clear()
	for raw_tile in data.get("tiles", []):
		var tile := _entry_pos(raw_tile)
		if tile.is_empty():
			push_error("GridSimulator %s: tiles — ожидался {\"pos\": [x, y]}" % level_id)
			return false
		var pos: Vector2i = tile["pos"]
		var tile_cfg := _entry_dict(raw_tile)
		var t_type := str(tile_cfg.get("type", ""))
		if t_type == "void":
			voids[pos] = true
		elif t_type == "rotator":
			rotators[pos] = str(tile_cfg.get("direction", "cw"))
		elif t_type == "heater":
			initial_heaters[pos] = int(tile_cfg.get("bonus", 15))

	buttons.clear()
	for raw_button in data.get("buttons", []):
		var button := _entry_pos(raw_button)
		if button.is_empty():
			return false
		buttons[button["pos"]] = true

	lasers.clear()
	for raw_laser in data.get("lasers", []):
		var laser := _entry_pos(raw_laser)
		if laser.is_empty():
			return false
		lasers[laser["pos"]] = true

	portal_cells.clear()
	var portal_cfg: Dictionary = data.get("portal", {})
	portal_side = str(portal_cfg.get("side", "top"))
	portal_initial_active = bool(portal_cfg.get("active", true))
	for raw_cell in portal_cfg.get("cells", []):
		var parsed: Variant = _try_vec2i(raw_cell)
		if parsed == null:
			push_error("GridSimulator %s: portal.cells — ожидалась пара [x, y]" % level_id)
			return false
		portal_cells[parsed] = true

	if not buttons.is_empty() or not lasers.is_empty():
		# Ядро считает B и L, но доска их не рисует — невидимая смерть недопустима.
		push_error("GridSimulator %s: buttons/lasers пока не поддержаны визуалом доски" % level_id)
		return false

	restart()
	return true


func restart() -> void:
	moves_made = 0
	platform_cells = _copy_cells(start_cells)
	current_temp = temp_start
	current_temp_float = float(temp_start)
	fragile_walls = initial_fragile_walls.duplicate()
	pressed_buttons.clear()
	heaters = initial_heaters.duplicate()
	lasers_active = not lasers.is_empty()
	portal_active = portal_initial_active
	status = Status.PLAYING
	undo_stack.clear()


## Realtime-режим: температура убывает по времени, а не за ход.
func is_realtime() -> bool:
	return temp_mode == "realtime"


## Убыль температуры по времени. Тикает только пока идёт игра.
## Возвращает актуальный статус: при <= 0.0 фиксируется DEFEAT_FROZEN.
func tick_realtime(delta: float) -> Status:
	if not is_realtime() or status != Status.PLAYING or delta <= 0.0:
		return status
	if drain_per_sec <= 0.0:
		return status
	current_temp_float = maxf(0.0, current_temp_float - drain_per_sec * delta)
	current_temp = int(floorf(current_temp_float))
	if current_temp_float <= 0.0:
		current_temp_float = 0.0
		current_temp = 0
		status = Status.DEFEAT_FROZEN
	return status


func create_snapshot() -> StateSnapshot:
	var snap := StateSnapshot.new()
	snap.cells = _copy_cells(platform_cells)
	snap.temp = current_temp
	snap.temp_float = current_temp_float
	snap.fragile_walls = fragile_walls.duplicate()
	snap.pressed_buttons = pressed_buttons.duplicate()
	snap.heaters = heaters.duplicate()
	snap.lasers_active = lasers_active
	snap.portal_active = portal_active
	snap.status = status
	return snap


func restore_snapshot(snap: StateSnapshot) -> void:
	platform_cells = _copy_cells(snap.cells)
	current_temp = snap.temp
	current_temp_float = snap.temp_float
	fragile_walls = snap.fragile_walls.duplicate()
	pressed_buttons = snap.pressed_buttons.duplicate()
	heaters = snap.heaters.duplicate()
	lasers_active = snap.lasers_active
	portal_active = snap.portal_active
	status = snap.status


# Точка входа Z или кнопка отмены хода; доступна и с экрана поражения (X, L, 0 C).
# В realtime-режиме откат НЕ возвращает температуру и НЕ возвращает уже
# подобранные подогреватели — иначе таймер можно было бы «паузить» и дублировать
# бонус. Заморозка (0.0 C) в realtime не откатывается вовсе: только R.
func undo() -> bool:
	if undo_stack.is_empty():
		return false
	if is_realtime() and status == Status.DEFEAT_FROZEN:
		return false

	var keep_temp := is_realtime()
	var keep_heaters := is_realtime()
	var temp_now := current_temp
	var temp_float_now := current_temp_float
	var heaters_now := heaters.duplicate()

	var snap: StateSnapshot = undo_stack.pop_back()
	restore_snapshot(snap)

	if keep_temp:
		current_temp = temp_now
		current_temp_float = temp_float_now
	if keep_heaters:
		heaters = heaters_now
	return true


# commit = false: сухой прогон для BFS - состояние игры не меняется
func simulate_move(dir: Vector2i, commit: bool = true) -> MoveResult:
	var res := MoveResult.new()
	res.dir = dir
	res.start_cells = _copy_cells(platform_cells)
	res.end_cells = _copy_cells(platform_cells)
	res.temp_after = current_temp
	res.temp_after_float = current_temp_float

	if status != Status.PLAYING or not ALL_DIRS.has(dir):
		return res

	# Рабочие копии: мутируем их, в снапшот попадают только при commit
	var cur_cells := _copy_cells(platform_cells)
	var work_fragile := fragile_walls.duplicate()
	var work_pressed := pressed_buttons.duplicate()
	var work_heaters := heaters.duplicate()
	var work_lasers_active := lasers_active
	var work_portal_active := portal_active
	var collected_bonus := 0

	# Старт с клетки R - игнор этого ротатора на текущем ходе
	var ignored_rotators: Dictionary = {}
	for c in cur_cells:
		if rotators.has(c):
			ignored_rotators[c] = true

	var state_changed := false
	var hazard_outcome := MoveOutcome.MOVED

	while true:
		var next_cells: Array[Vector2i] = [cur_cells[0] + dir, cur_cells[1] + dir]

		# 1. Выход в портал E (запись 1x1 в разрыв стены 2x1)
		if _is_portal_exit(cur_cells, next_cells, dir, work_portal_active):
			res.entered_portal = true
			break

		# 2. Проверка блокировки: стены и D ломаются, # и кнопки стоят
		var blocked := false
		for nc in next_cells:
			if _is_blocking(nc, work_fragile):
				blocked = true

		if blocked:
			# Фиксируем ВСЕ взаимодействия одновременно (левый край в #, правый в D)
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

		# 3. Путь свободен - сдвигаемся на 1 клетку
		cur_cells = canonical_cells(next_cells)
		res.steps_moved += 1
		res.path.append(_copy_cells(cur_cells))

		# 3.1. Подогреватель срабатывает НА ПРОЛЁТЕ, не останавливая платформу
		collected_bonus += _collect_heaters(cur_cells, work_heaters, res)

		# 4. Проверка опасностей (пустота X, лазер L)
		hazard_outcome = _check_hazards(cur_cells, work_lasers_active)
		if hazard_outcome != MoveOutcome.MOVED:
			break

		# 5. Проверка поворотного круга R (касание хотя бы одной 1x1)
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

			# Без обратного разворота: если целевая клетка занята - остановка на R без поворота
			if _is_blocking(new_other, work_fragile):
				res.rotation_jammed = true
			else:
				cur_cells = canonical_cells([hit_pivot, new_other])
				res.rotated = true
				# Разворот мог поставить платформу на клетку с подогревателем.
				collected_bonus += _collect_heaters(cur_cells, work_heaters, res)
				hazard_outcome = _check_hazards(cur_cells, work_lasers_active)
			break

	# Ход не состоялся: нет сдвига, поворота, отклика кнопки или портала
	if res.steps_moved == 0 and not state_changed and not res.entered_portal:
		res.outcome = MoveOutcome.NO_OP
		return res

	# Порядок важен: сначала бонусы подогревателей (но не выше temp_start),
	# затем списание цены хода — как в ТЗ «повышается на bonus ... после этого
	# как обычно списывается step_cost».
	var new_temp_float := current_temp_float
	if collected_bonus > 0:
		new_temp_float = minf(float(temp_start), new_temp_float + float(collected_bonus))
	if temp_enabled:
		new_temp_float -= float(temp_step_cost)
	var new_temp := int(floorf(new_temp_float))
	if new_temp_float <= 0.0:
		new_temp_float = 0.0
		new_temp = 0

	var final_outcome := MoveOutcome.MOVED
	var new_status := Status.PLAYING

	if hazard_outcome == MoveOutcome.DEFEAT_VOID:
		final_outcome = MoveOutcome.DEFEAT_VOID
		new_status = Status.DEFEAT_VOID
	elif hazard_outcome == MoveOutcome.DEFEAT_LASER:
		final_outcome = MoveOutcome.DEFEAT_LASER
		new_status = Status.DEFEAT_LASER
	elif temp_enabled and new_temp_float <= 0.0:
		final_outcome = MoveOutcome.DEFEAT_FROZEN
		new_status = Status.DEFEAT_FROZEN
	elif res.entered_portal:
		final_outcome = MoveOutcome.VICTORY
		new_status = Status.VICTORY
		res.stars = _stars_for(new_temp, moves_made + 1)

	res.outcome = final_outcome
	res.end_cells = _copy_cells(cur_cells)
	res.temp_after = new_temp
	res.temp_after_float = new_temp_float

	if commit:
		undo_stack.append(create_snapshot())
		moves_made += 1
		platform_cells = _copy_cells(cur_cells)
		current_temp = new_temp
		current_temp_float = new_temp_float
		fragile_walls = work_fragile
		pressed_buttons = work_pressed
		heaters = work_heaters
		lasers_active = work_lasers_active
		portal_active = work_portal_active
		status = new_status

	return res


## Звёзды за доставку.
##
## Основной критерий — перерасход ходов относительно par_moves (минимум BFS):
## уложился в минимум — 3★, опоздал хотя бы на ход — 2★. Температура остаётся
## страховкой: замёрзшая в холодной зоне пицца (<= cold_threshold) даёт 1★
## независимо от маршрута. Без известного par_moves работает старое правило
## «тёплый / холодный», чтобы синтетические уровни в тестах не меняли счёт.
func _stars_for(final_temp: int, moves: int) -> int:
	if temp_enabled and final_temp <= temp_cold_threshold:
		return 1
	if par_moves < 0:
		if not temp_enabled or final_temp >= temp_warm_threshold:
			return 3
		return 1
	return 3 if moves <= par_moves else 2


# Ключ состояния для BFS-солвера (платформа канонизирована)
func get_state_key() -> String:
	var c := canonical_cells(platform_cells)
	var parts: Array[String] = [
		"%d,%d|%d,%d" % [c[0].x, c[0].y, c[1].x, c[1].y],
		"F:" + _serialize_vec_set(fragile_walls),
		"B:" + _serialize_vec_set(pressed_buttons),
		"H:" + _serialize_vec_set(heaters),
		"L:%d" % (1 if lasers_active else 0),
		"P:%d" % (1 if portal_active else 0),
	]
	return ";".join(parts)


## Сбор подогревателя на пролёте: удаляет его с доски и пишет в MoveResult.
## Возвращает сумму бонусов, чтобы сцена и температура посчитали одно и то же.
func _collect_heaters(
	cells: Array[Vector2i],
	work_heaters: Dictionary,
	res: MoveResult
) -> int:
	var bonus := 0
	for c in cells:
		if not work_heaters.has(c):
			continue
		bonus += int(work_heaters[c])
		work_heaters.erase(c)
		res.collected_heaters.append(c)
	return bonus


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

	# Собираем все "передние" клетки платформы, выходящие за границу side
	var front_cells: Array[Vector2i] = []
	for i in range(2):
		if not _in_bounds(next_cells[i]):
			front_cells.append(cur_cells[i])

	if front_cells.is_empty():
		return false

	# Все передние клетки 1x1 должны стоять на клетках портала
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


# Поворот на 90 градусов по сетке (+X вправо, +Y вниз; 3D Godot +Y вверх -> cw = -90 по Y)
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


## Клетка из элемента walls/tiles/buttons/lasers: строго {"pos": [x, y]}.
## Пустой словарь — элемент невалиден.
static func _entry_pos(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var parsed: Variant = _try_vec2i((raw as Dictionary).get("pos"))
	if parsed == null:
		return {}
	return {"pos": parsed}


static func _entry_dict(raw: Variant) -> Dictionary:
	return raw if typeof(raw) == TYPE_DICTIONARY else {}


## Vector2i из JSON-пары [x, y]; null, если элемент не пара чисел.
static func _try_vec2i(raw: Variant) -> Variant:
	if raw is Vector2i:
		return raw
	if typeof(raw) != TYPE_ARRAY:
		return null
	var arr: Array = raw
	if arr.size() < 2:
		return null
	for value in arr:
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return null
	return Vector2i(int(arr[0]), int(arr[1]))


## Ровно 2 клетки, смежные по стороне, обе в границах поля.
func _is_valid_start(cells: Array[Vector2i]) -> bool:
	if cells.size() != 2:
		return false
	for c in cells:
		if not _in_bounds(c):
			return false
	var diff := cells[1] - cells[0]
	return absi(diff.x) + absi(diff.y) == 1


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
