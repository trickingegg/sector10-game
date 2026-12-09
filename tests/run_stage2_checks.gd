extends Node

## Headless-проверка 3D-диорамы Этапа 2.
## Запуск:
##   <godot> --headless --path <проект> res://scenes/debug/test_stage2.tscn
## Код возврата 1, если хотя бы одна проверка провалена.

const TILE_EPS := 0.02

var _checks := 0
var _failures := 0
var _board: Board3D = null
var _platform: Platform3D = null
var _hud: GameHUD = null


func _ready() -> void:
	print("=== Sector-10: 3D-диорама (Этап 2) ===")

	_board = load("res://scenes/board/board_3d.tscn").instantiate()
	add_child(_board)
	_platform = load("res://scenes/platform/platform_3d.tscn").instantiate()
	add_child(_platform)
	_hud = load("res://scenes/ui/hud.tscn").instantiate()
	add_child(_hud)
	await get_tree().process_frame

	await _check_levels()
	await _check_level_validation()
	await _check_defeat_undo()
	await _check_rotation()
	await _check_camera_and_hud()
	await _check_props()
	await _check_spark_exhaust()
	await _check_heater_visuals()
	await _check_curbs()
	await _check_edge_walls()
	await _check_realtime_hud()
	await _check_elevator()

	print("---")
	if _failures == 0:
		print("ИТОГ: %d проверок пройдено" % _checks)
	else:
		printerr("ИТОГ: %d из %d проверок провалено" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------- уровни

## Невалидные данные уровня отсекаются на загрузке, а не падают в simulate_move.
func _check_level_validation() -> void:
	print("-- валидация данных уровня --")
	var base := {
		"id": "bad",
		"grid": {"width": 4, "height": 4},
		"entry": {"side": "top"},
		"temp": {"enabled": false},
		"platform_start": {"cells": [[1, 1], [2, 1]]},
		"portal": {"cells": [[1, 0]], "side": "top", "active": true},
		"walls": [],
		"tiles": [],
		"buttons": [],
		"lasers": [],
	}
	var sim := GridSimulator.new()
	_check("валидация: корректный синтетический уровень грузится", sim.load_level(base))

	sim = GridSimulator.new()
	var one_cell: Dictionary = base.duplicate(true)
	one_cell["platform_start"] = {"cells": [[1, 1]]}
	_check("валидация: одна клетка платформы отклонена", not sim.load_level(one_cell))

	sim = GridSimulator.new()
	var far_cells: Dictionary = base.duplicate(true)
	far_cells["platform_start"] = {"cells": [[1, 1], [3, 3]]}
	_check("валидация: несмежные клетки платформы отклонены", not sim.load_level(far_cells))

	sim = GridSimulator.new()
	var outside: Dictionary = base.duplicate(true)
	outside["platform_start"] = {"cells": [[-1, 1], [0, 1]]}
	_check("валидация: клетки за границей поля отклонены", not sim.load_level(outside))

	sim = GridSimulator.new()
	var bad_wall: Dictionary = base.duplicate(true)
	bad_wall["walls"] = [[2, 2]]
	_check("валидация: walls без pos отклонены", not sim.load_level(bad_wall))

	sim = GridSimulator.new()
	var lasers: Dictionary = base.duplicate(true)
	lasers["lasers"] = [{"pos": [2, 2]}]
	_check("валидация: lasers без визуала доски отклонены", not sim.load_level(lasers))

	print("-- порог тёплой доставки из уровня --")
	_hud.set_temp_precise(26.0, true, false, 60.0, 30.0)
	var cold_color: Color = _hud.get("_temp_label").get_theme_color("font_color")
	_check("HUD: 26°C при пороге 30 красится как холодный",
		cold_color != GameHUD.COLOR_WARM)
	_hud.set_temp_precise(31.0, true, false, 60.0, 30.0)
	var warm_color: Color = _hud.get("_temp_label").get_theme_color("font_color")
	_check("HUD: 31°C при пороге 30 красится как тёплый", warm_color == GameHUD.COLOR_WARM)
	_hud.set_temp(60, true)


func _check_levels() -> void:
	print("-- доска, предпросмотр, гипсокартон, откат --")
	for path in LevelRegistry.level_paths:
		await _check_level(path)


func _check_level(path: String) -> void:
	var sim := LevelRegistry.load_simulator(path)
	if sim == null:
		_fail("%s: уровень не загрузился" % path.get_file())
		return
	await get_tree().process_frame

	_board.build(sim)
	_platform.set_cells(sim.platform_cells)

	var label := sim.level_id
	_check("%s: геометрия доски создана" % label, _geometry_count() > 0)

	var expect_pos := _board.cells_midpoint(sim.platform_cells)
	_check("%s: платформа в центре своих клеток" % label,
		_platform.position.distance_to(expect_pos) < TILE_EPS)
	_check("%s: платформа стоит на плитках" % label,
		_platform.position.y < TILE_EPS)

	var delta: Vector2i = sim.platform_cells[1] - sim.platform_cells[0]
	var expect_yaw := PI / 2.0 if delta.x == 0 else 0.0
	_check("%s: ориентация платформы %s" % [label, "вертикальная" if delta.x == 0 else "горизонтальная"],
		absf(_platform.rotation.y - expect_yaw) < 0.001)

	# Предпросмотр: сухой прогон не должен менять состояние ядра.
	var key_before := sim.get_state_key()
	var previews := 0
	for dir in GridSimulator.ALL_DIRS:
		var dry := sim.simulate_move(dir, false)
		_board.draw_preview(dry)
		previews += 1
	_check("%s: предпросмотр по %d направлениям не меняет состояние" % [label, previews],
		sim.get_state_key() == key_before)
	_board.clear_preview()
	_check("%s: предпросмотр очищен" % label, _preview_count() == 0)

	await _check_fragile(sim, label)
	await _check_undo_mid_anim(sim, label)


func _check_fragile(sim: GridSimulator, label: String) -> void:
	if sim.fragile_walls.is_empty():
		return
	var cell: Vector2i = sim.fragile_walls.keys()[0]
	var node := _mesh_at(_board.get_node("Geometry"), _board.grid_to_world(cell.x, cell.y))
	if node == null:
		_fail("%s: меш гипсокартона на %s не найден" % [label, str(cell)])
		return
	_check("%s: гипсокартон на %s виден" % [label, str(cell)], node.visible)

	var cells: Array[Vector2i] = [cell]
	_board.apply_destroyed(cells)
	await get_tree().create_timer(0.35).timeout
	_check("%s: гипсокартон разлетелся" % label, not node.visible)

	_board.sync(sim)
	_check("%s: sync() восстановил гипсокартон" % label, node.visible)


func _check_undo_mid_anim(sim: GridSimulator, label: String) -> void:
	var dir := _first_moved_dir(sim)
	if dir == Vector2i.ZERO:
		print("   %s: нет хода для проверки отката — пропуск" % label)
		return

	var start_pos := _platform.position
	var res := sim.simulate_move(dir, true)
	var finished := [false]
	_platform.highlight_coil(dir)
	_platform.play_move(res, 0.15, func() -> void: finished[0] = true)

	# Обрываем анимацию на середине — так Z/R работают во время рывка.
	await get_tree().create_timer(0.05).timeout
	_platform.kill_anims()
	sim.undo()
	_platform.set_cells(sim.platform_cells)
	_board.sync(sim)

	_check("%s: колбэк оборванной анимации не сработал" % label, not finished[0])
	_check("%s: платформа вернулась после undo" % label,
		_platform.position.distance_to(start_pos) < TILE_EPS)

	await get_tree().create_timer(0.25).timeout
	_check("%s: позиция не перезаписана доигравшим Tween" % label,
		_platform.position.distance_to(start_pos) < TILE_EPS)


# ------------------------------------------------------------ поворот на круге

func _check_rotation() -> void:
	print("-- поворот на поворотном круге --")
	for path in LevelRegistry.level_paths:
		for step_count in range(1, 3):
			var found := await _try_rotation_route(path, step_count)
			if found:
				return
	print("   поворот за 1–2 хода не найден — пропуск")


func _try_rotation_route(path: String, step_count: int) -> bool:
	# Перебираем короткие маршруты: нужен первый, где ядро сообщает поворот.
	for dir in GridSimulator.ALL_DIRS:
		var sim := LevelRegistry.load_simulator(path)
		var route: Array[Vector2i] = []
		var rotated_res: GridSimulator.MoveResult = null
		if step_count == 2:
			sim.simulate_move(dir, true)
			route.append(dir)
		for dir2 in GridSimulator.ALL_DIRS:
			var dry := sim.simulate_move(dir2, false)
			if dry.rotated:
				route.append(dir2)
				rotated_res = dry
				break
		if rotated_res == null:
			continue
		if route.size() != step_count:
			continue
		return await _play_rotation_route(path, route)
	return false


func _play_rotation_route(path: String, route: Array[Vector2i]) -> bool:
	var sim := LevelRegistry.load_simulator(path)
	var before := sim.platform_cells.duplicate()
	_board.build(sim)
	_platform.set_cells(before)

	var res: GridSimulator.MoveResult = null
	for dir in route:
		res = sim.simulate_move(dir, true)
	if res == null or not res.rotated:
		return false

	var done := [false]
	_platform.play_move(res, 0.15, func() -> void: done[0] = true)
	await get_tree().create_timer(0.45).timeout

	_check("%s: анимация поворота доиграла" % sim.level_id, done[0])
	_check("%s: платформа пришла в end_cells (%s)" % [sim.level_id, str(res.end_cells)],
		_platform.position.distance_to(_board.cells_midpoint(res.end_cells)) < TILE_EPS)
	var delta: Vector2i = res.end_cells[1] - res.end_cells[0]
	var expect_yaw := PI / 2.0 if delta.x == 0 else 0.0
	_check("%s: ориентация после поворота (%s)" % [
			sim.level_id, "вертикальная" if delta.x == 0 else "горизонтальная"],
		_same_orientation(_platform.rotation.y, expect_yaw))
	return true


# -------------------------------------------------- откат после проигрыша

func _check_defeat_undo() -> void:
	print("-- откат после поражения --")
	var sim := GridSimulator.new()
	sim.load_level(_defeat_test_level())
	_board.build(sim)
	_platform.set_cells(sim.platform_cells)

	var res := sim.simulate_move(GridSimulator.DIR_UP, true)
	_check("тест-уровень: рывок в пустоту = DEFEAT_VOID",
		res.outcome == GridSimulator.MoveOutcome.DEFEAT_VOID)
	_check("тест-уровень: статус DEFEAT_VOID",
		sim.status == GridSimulator.Status.DEFEAT_VOID)

	var start_pos := _board.cells_midpoint(sim.start_cells)
	_platform.play_move(res, 0.15, func() -> void: pass)
	await get_tree().create_timer(0.05).timeout
	_platform.kill_anims()
	sim.undo()
	_platform.set_cells(sim.platform_cells)
	_board.sync(sim)

	_check("после поражения: undo вернул статус PLAYING",
		sim.status == GridSimulator.Status.PLAYING)
	_check("после поражения: платформа на старте",
		_platform.position.distance_to(start_pos) < TILE_EPS)


func _defeat_test_level() -> Dictionary:
	return {
		"id": "test_defeat",
		"grid": {"width": 4, "height": 4},
		"entry": {"side": "left", "new_act": true},
		"temp": {"start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": false},
		"platform_start": {"cells": [[1, 2], [2, 2]]},
		"portal": {"cells": [[1, 0]], "side": "top", "active": true},
		"tiles": [{"pos": [1, 1], "type": "void"}],
		"walls": [],
		"buttons": [],
		"lasers": [],
	}


# ------------------------------------------------------------ камера и HUD

func _check_camera_and_hud() -> void:
	print("-- камера и HUD --")
	var was_iso := _board.is_iso()
	_board.toggle_camera_angle()
	_check("C: камера переключилась в изометрию", _board.is_iso() != was_iso)
	_board.toggle_camera_angle()
	_check("C: камера вернулась в 2.5D", _board.is_iso() == was_iso)

	_hud.set_temp(60, true)
	_check("HUD: тёплая пицца 60°C", _label_text("Root/TempLabel") == "60°C")
	_hud.set_temp(10, true)
	_check("HUD: холодная пицца 10°C", _label_text("Root/TempLabel") == "10°C")
	_hud.set_temp(60, false)
	_check("HUD: temp.enabled = false показывает TEST",
		_label_text("Root/TempLabel") == "TEST")

	_hud.set_level(5, "boris")
	_check("HUD: уровень VI и куратор", _label_text("Root/LevelLabel") == "VI · Борис")
	_hud.set_level(0, "alice")
	_check("HUD: уровень I и куратор", _label_text("Root/LevelLabel") == "I · Алиса")

	_hud.show_defeat("Провал в пустоту")
	_check("HUD: оверлей поражения показан", _hud.get_node("Root/DefeatOverlay").visible)
	_hud.hide_defeat()
	_check("HUD: оверлей поражения скрыт", not _hud.get_node("Root/DefeatOverlay").visible)

	_hud.show_complete(18, 4, 6)
	_check("HUD: финальный оверлей показан", _hud.is_complete_visible())
	_hud.hide_complete()
	_check("HUD: финальный оверлей скрыт", not _hud.is_complete_visible())
	await get_tree().process_frame

	_check_cyrillic_coverage()


# ------------------------------------------------------------------- пропсы

## Все 8 видов лабораторных пропсов: сборка внутри клетки и без сигнальных неонов.
func _check_props() -> void:
	print("-- процедурные пропсы --")
	var seen: Dictionary = {}
	var kinds_ok := true
	var bounds_ok := true
	var neon_ok := true
	var base_ok := true

	for path in LevelRegistry.level_paths:
		var sim := LevelRegistry.load_simulator(path)
		if sim == null:
			continue
		_board.build(sim)
		await get_tree().process_frame

		var props: Dictionary = _board.get("_props")
		if props.size() != sim.solid_walls.size():
			_check("%s: пропс на каждой колонне (%d из %d)" % [
					sim.level_id, props.size(), sim.solid_walls.size()], false)
			continue
		for cell in sim.solid_walls.keys():
			var prop: Node3D = props.get(cell)
			if prop == null:
				bounds_ok = false
				continue
			seen[String(sim.solid_props.get(cell, ""))] = true
			for mesh in _prop_meshes(prop):
				var half_offset: Vector3 = mesh.global_position - prop.global_position
				if absf(half_offset.x) > 0.5 + TILE_EPS or absf(half_offset.z) > 0.5 + TILE_EPS:
					bounds_ok = false
					print("   %s %s: меш вылез из клетки (%s)" % [sim.level_id, str(cell), str(half_offset)])
				if half_offset.y < -TILE_EPS:
					bounds_ok = false
				if _is_neon(mesh.material_override):
					neon_ok = false
					print("   %s %s: сигнальный неон в пропсе" % [sim.level_id, str(cell)])
			if not _has_base_at_floor(prop):
				base_ok = false

	_check("пропсы: сборка строго внутри клетки 1x1", bounds_ok)
	_check("пропсы: тёмная подставка на полу у каждого", base_ok)
	_check("пропсы: нет сигнальных неонов (#00E5FF/#FFAA00/#FF2E43)", neon_ok)
	for kind in [
		"work_desk", "server_rack", "pallet_boxes", "coffee_station",
		"lab_rack", "robo_arm", "turret_stand", "tech_crate",
	]:
		var name_str: String = kind
		_check("пропс «%s» встречается в уровнях" % name_str, seen.has(name_str))

	var kinds := ["work_desk", "server_rack", "pallet_boxes", "coffee_station",
		"lab_rack", "robo_arm", "turret_stand", "tech_crate"]
	for raw in kinds:
		var kind: String = raw
		var sim2 := GridSimulator.new()
		sim2.load_level(_prop_level(kind))
		_board.build(sim2)
		await get_tree().process_frame
		var built: Dictionary = _board.get("_props")
		_check("пропс «%s» строится как отдельная модель" % kind, built.size() == 1)
		kinds_ok = kinds_ok and built.size() == 1
	_check("пропсы: каждый вид строит ровно одну модель", kinds_ok)

	# Пружинка (squash & stretch) при ударе платформой.
	_board.build(GridSimulator.new())
	var squash_sim := GridSimulator.new()
	squash_sim.load_level(_prop_level("server_rack"))
	_board.build(squash_sim)
	var prop_cell := Vector2i(2, 1)
	_board.squash_props([prop_cell])
	await get_tree().create_timer(0.06).timeout
	var squash_node: Node3D = _board.get("_props")[prop_cell]
	_check("пропсы: удар платформой даёт squash (%.2f)" % squash_node.scale.y,
		squash_node.scale.y < 0.99 and squash_node.scale.x > 1.0)
	_board.kill_anims()
	_check("пропсы: kill_anims() сбрасывает squash",
		squash_node.scale.is_equal_approx(Vector3.ONE))


## Синтетический уровень с одной колонной нужного вида.
func _prop_level(kind: String) -> Dictionary:
	return {
		"id": "prop_%s" % kind,
		"curator": "alice",
		"grid": {"width": 4, "height": 4},
		"entry": {"side": "bottom", "new_act": true},
		"temp": {"start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": false},
		"platform_start": {"cells": [[1, 3], [2, 3]]},
		"portal": {"cells": [[1, 0]], "side": "top", "active": true},
		"tiles": [],
		"walls": [{"pos": [2, 1], "type": "solid", "prop": kind}],
		"buttons": [],
		"lasers": [],
	}


func _prop_meshes(prop: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in prop.get_children():
		if not child is Node3D:
			continue
		var node: Node3D = child
		if node is MeshInstance3D:
			out.append(node)
		out.append_array(_prop_meshes(node))
	return out


func _is_neon(mat: Material) -> bool:
	if not mat is StandardMaterial3D:
		return false
	var color: Color = (mat as StandardMaterial3D).albedo_color
	for raw in [Color("#00E5FF"), Color("#FFAA00"), Color("#FF2E43")]:
		var neon: Color = raw
		if absf(color.r - neon.r) < 0.05 and absf(color.g - neon.g) < 0.05 \
				and absf(color.b - neon.b) < 0.05:
			return true
	return false


## Подставка — плоский меш у самого пола клетки.
func _has_base_at_floor(prop: Node3D) -> bool:
	for mesh in _prop_meshes(prop):
		var offset: Vector3 = mesh.global_position - prop.global_position
		if offset.y < 0.1 and offset.y > -0.01:
			return true
	return false


# -------------------------------------------------------------- подогреватели

func _check_heater_visuals() -> void:
	print("-- подогреватели на доске --")
	var secret := LevelRegistry.load_simulator("res://data/levels/level_1_5.json")
	_board.build(secret)
	await get_tree().process_frame
	var secret_heaters: Dictionary = _board.get("_heaters")
	_check("1.5: оба подогревателя построены", secret_heaters.size() == 2)

	var cell := Vector2i(4, 3)
	var node: Node3D = secret_heaters.get(cell)
	_check("1.5: кристалл подогревателя на [4,3] виден", node != null and node.visible)
	_board.apply_collected_heaters([cell])
	await get_tree().create_timer(0.32).timeout
	_check("1.5: подбор скрыл кристалл", node != null and not node.visible)

	_board.sync(secret)
	_check("1.5: sync() вернул кристалл на место", node != null and node.visible)

	# Пошаговый режим: undo (Z) обязан вернуть подогреватель на пол.
	var sim := GridSimulator.new()
	sim.load_level(_heater_board_level())
	_board.build(sim)
	await get_tree().process_frame
	var heaters: Dictionary = _board.get("_heaters")
	var turn_node: Node3D = heaters.get(Vector2i(2, 2))
	_check("turn: подогреватель на [2,2]", turn_node != null and turn_node.visible)

	var res := sim.simulate_move(GridSimulator.DIR_RIGHT, true)
	_check("turn: ход подобрал подогреватель", res.collected_heaters.has(Vector2i(2, 2)))
	_board.apply_collected_heaters(res.collected_heaters)
	_board.sync(sim)
	await get_tree().create_timer(0.3).timeout
	_check("turn: после подбора кристалл скрыт", not turn_node.visible)

	sim.undo()
	_board.sync(sim)
	_check("turn: undo вернул кристалл на пол", turn_node.visible)


func _heater_board_level() -> Dictionary:
	return {
		"id": "board_heater",
		"curator": "alice",
		"grid": {"width": 5, "height": 4},
		"entry": {"side": "bottom", "new_act": true},
		"temp": {"start": 60, "step_cost": 5, "warm_threshold": 25, "enabled": true},
		"platform_start": {"cells": [[0, 2], [1, 2]]},
		"portal": {"cells": [[1, 0], [2, 0]], "side": "top", "active": true},
		"tiles": [{"pos": [2, 2], "type": "heater", "bonus": 15}],
		"walls": [],
		"buttons": [],
		"lasers": [],
	}


# ---------------------------------------------------------------- искры

## Выхлоп бьёт из задней катушки против рывка — для обеих ориентаций платформы.
func _check_spark_exhaust() -> void:
	print("-- искры выхлопа --")
	var layouts: Array = [
		[Vector2i(2, 2), Vector2i(3, 2)],
		[Vector2i(2, 2), Vector2i(2, 3)],
	]
	var checked := 0
	var bad := 0
	for layout in layouts:
		_platform.set_cells(layout)
		for dir in GridSimulator.ALL_DIRS:
			_platform.spark(dir)
			var particles := _platform.get("_sparks") as CPUParticles3D
			if particles == null:
				bad += 1
				continue
			checked += 1
			var want := -Vector3(float(dir.x), 0.0, float(dir.y))
			var world_dir := _platform.global_transform.basis * particles.direction
			var rear := particles.global_position - _platform.global_position
			rear.y = 0.0
			var back_ok := world_dir.normalized().dot(want) > 0.99
			var rear_ok := rear.dot(want) > 0.2
			if not (back_ok and rear_ok):
				bad += 1
				print("   искры %s: направление %s, смещение %s"
					% [str(layout), str(world_dir), str(rear)])
	_platform.set_cells([Vector2i(0, 0), Vector2i(1, 0)])
	_check("искры: выхлоп из задней катушки против рывка (%d случаев)" % checked,
		checked == 8 and bad == 0)


# ------------------------------------------------------------------- стены

## За препятствием у края комнаты тоже стоит стена периметра — иначе в борту дыра.
func _check_edge_walls() -> void:
	print("-- стены за препятствиями у края --")
	var checked := 0
	var missing := 0
	for path in LevelRegistry.level_paths:
		var sim := LevelRegistry.load_simulator(path)
		if sim == null:
			continue
		_board.build(sim)
		await get_tree().process_frame
		for cell in sim.solid_walls.keys():
			for side in _edge_sides(sim, cell):
				checked += 1
				if not _has_perimeter_wall(sim, cell, side):
					missing += 1
					print("   %s: нет стены за %s (%s)" % [sim.level_id, str(cell), side])
		for cell in sim.initial_fragile_walls.keys():
			for side in _edge_sides(sim, cell):
				checked += 1
				if not _has_perimeter_wall(sim, cell, side):
					missing += 1
					print("   %s: нет стены за гипсокартоном %s (%s)"
						% [sim.level_id, str(cell), side])
	_check("стены периметра за препятствиями у края (%d сторон)" % checked,
		checked > 0 and missing == 0)


## Стороны комнаты, к которым примыкает клетка.
func _edge_sides(sim: GridSimulator, cell: Vector2i) -> Array[String]:
	var out: Array[String] = []
	if cell.y == 0:
		out.append("top")
	if cell.y == sim.height - 1:
		out.append("bottom")
	if cell.x == 0:
		out.append("left")
	if cell.x == sim.width - 1:
		out.append("right")
	return out


func _has_perimeter_wall(sim: GridSimulator, cell: Vector2i, side: String) -> bool:
	if side == sim.portal_side and sim.portal_cells.has(cell):
		return true
	var out := Vector3.ZERO
	match side:
		"top": out = Vector3(0.0, 0.0, -1.0)
		"bottom": out = Vector3(0.0, 0.0, 1.0)
		"left": out = Vector3(-1.0, 0.0, 0.0)
		"right": out = Vector3(1.0, 0.0, 0.0)
	var expected := _board.grid_to_world(cell.x, cell.y) \
		+ out * (_board.TILE_SIZE * 0.5 + _board.WALL_THICK * 0.5)
	for child in _board.get_node("Geometry").get_children():
		if not child is MeshInstance3D:
			continue
		var node: MeshInstance3D = child
		var box := node.mesh as BoxMesh
		if box == null:
			continue
		if absf(node.position.x - expected.x) > TILE_EPS \
				or absf(node.position.z - expected.z) > TILE_EPS:
			continue
		if absf(out.x) > 0.5 and absf(box.size.x - _board.WALL_THICK) < 0.001:
			return true
		if absf(out.z) > 0.5 and absf(box.size.z - _board.WALL_THICK) < 0.001:
			return true
	return false


# ------------------------------------------------------------------- стены

## Ближняя стена срезана бортиком (кроме портала на этой стороне), дальняя — полная.
func _check_curbs() -> void:
	print("-- ближняя и дальняя стены --")
	for path in LevelRegistry.level_paths:
		var sim := LevelRegistry.load_simulator(path)
		if sim == null:
			continue
		_board.build(sim)
		await get_tree().process_frame
		var near_max := _z_wall_height(float(sim.height) - 1.2, true)
		var far_max := _z_wall_height(-0.4, false)
		var expect_near := _board.WALL_HEIGHT if sim.portal_side == "bottom" \
			else _board.CURB_HEIGHT
		_check("%s: ближняя стена %.2f" % [sim.level_id, near_max],
			absf(near_max - expect_near) < 0.01)
		_check("%s: дальняя стена %.2f" % [sim.level_id, far_max],
			far_max >= _board.WALL_HEIGHT - 0.001)


# --------------------------------------------------------- realtime-таймер HUD

func _check_realtime_hud() -> void:
	print("-- HUD режима реального времени --")
	_hud.set_temp_precise(48.5, true, true, 60.0)
	_check("HUD: realtime показывает десятые (%s)" % _hud.temp_text(),
		_hud.temp_text() == "48.5°C")
	_check("HUD: полоса таймера видна", _hud.is_realtime_visible())
	var fill := _hud.get_node_or_null("Root/TempBarBg/TempBarFill")
	_check("HUD: полоса заполнена на 48.5/60 (%.1f px)" % (
			fill.size.x if fill is ColorRect else -1.0),
		fill is ColorRect and fill.size.x > 1.0)
	var badge := _hud.get_node_or_null("Root/RealtimeBadge")
	_check("HUD: подпись «СЕКРЕТ 1.5 · НА ВРЕМЯ»",
		badge is Label and badge.text.contains("СЕКРЕТ 1.5"))

	_hud.set_temp_precise(9.4, true, true, 60.0)
	_check("HUD: холодный realtime показывает 9.4°C", _hud.temp_text() == "9.4°C")
	_hud.set_temp(60, true)
	_check("HUD: пошаговый режим без полосы",
		not _hud.is_realtime_visible() and _hud.temp_text() == "60°C")

	_hud.set_secret_level("alice")
	_check("HUD: подпись секретного уровня",
		_label_text("Root/LevelLabel") == "1.5 · Алиса")
	_hud.set_level(0, "alice")


# ------------------------------------------------------------------- лифт

func _check_elevator() -> void:
	print("-- грузовой лифт --")
	_hud.show_elevator(false, false)
	_check("лифт: оверлей показан", _hud.is_elevator_visible())
	var floor2_button := _elevator_button("[2]")
	_check("лифт: [2] Этаж 2 доступна всегда",
		floor2_button != null and not floor2_button.disabled)
	_check("лифт: [1.5] заблокирована до тёплой доставки", not _hud.secret_button_enabled())
	_check("лифт: подсказка про тёплую доставку видна", _hud.elevator_hint_visible())

	_hud.show_elevator(true, false)
	_check("лифт: тёплый Этаж 1 открывает [1.5]", _hud.secret_button_enabled())
	_check("лифт: подсказка скрыта при открытом секрете",
		not _hud.elevator_hint_visible())
	_check("лифт: без пропуска нет строки о пропуске",
		not _hud.get_node("Root/ElevatorOverlay").find_child("PassLabel", true, false).visible)

	var picked: Array[String] = []
	_hud.elevator_floor_selected.connect(func(floor_id: String) -> void: picked.append(floor_id))
	floor2_button.pressed.emit()
	var secret_button := _elevator_button("[1.5]")
	if secret_button != null:
		secret_button.pressed.emit()
	_check("лифт: [2] сообщает level_06", picked.size() == 2 and picked[0] == "level_06")
	_check("лифт: [1.5] сообщает level_1_5", picked.size() == 2 and picked[1] == "level_1_5")

	_hud.show_elevator(true, true)
	var pass_label := _hud.get_node("Root/ElevatorOverlay").find_child("PassLabel", true, false)
	_check("лифт: полученный Золотой пропуск 1.5 показан",
		pass_label is Label and pass_label.visible and pass_label.text.contains("ПОЛУЧЕН"))
	_hud.hide_elevator()
	_check("лифт: оверлей скрыт", not _hud.is_elevator_visible())


func _elevator_button(prefix: String) -> Button:
	var overlay := _hud.get_node_or_null("Root/ElevatorOverlay")
	if overlay == null:
		return null
	for node in overlay.find_children("*", "Button", true, false):
		var button: Button = node
		if button.text.begins_with(prefix):
			return button
	return null


## Проверяет, что дефолтный шрифт Godot покрывает все кириллические символы HUD.
func _check_cyrillic_coverage() -> void:
	var font := ThemeDB.fallback_font
	var missing := ""
	for raw_text in [
		"Пицца", "60°C", "TEST", "Рывок", "Прицел", "Отмена", "Заново",
		"Камера", "Алиса", "Борис", "Провал в пустоту", "Прототип пройден",
		"I · VI", "Откатить ход", "ТЕХЭТАЖ", "ГРУЗОВОЙ ЛИФТ",
		"Золотой пропуск", "ПОЛУЧЕН", "СЕКРЕТ 1.5 · НА ВРЕМЯ",
		"Требуется тёплая доставка на Этаже 1 (III–V)", "Этажи 1–2: Секторы I–X",
		"48.5°C", "1.5 · Алиса",
	]:
		var text: String = raw_text
		for i in range(text.length()):
			var code: int = text.unicode_at(i)
			if code > 32 and not font.has_char(code):
				missing += text[i]
	_check("HUD: дефолтный шрифт покрывает кириллицу (пропущено: '%s')" % missing,
		missing.is_empty())


# ---------------------------------------------------------------- утилиты

## Ориентация платформы определена по модулю PI: -90° и +90° неразличимы.
func _same_orientation(a: float, b: float) -> bool:
	var diff := fposmod(a - b, PI)
	return diff < 0.02 or absf(diff - PI) < 0.02


func _first_moved_dir(sim: GridSimulator) -> Vector2i:
	for dir in GridSimulator.ALL_DIRS:
		var dry := sim.simulate_move(dir, false)
		if dry.outcome == GridSimulator.MoveOutcome.MOVED:
			return dir
	return Vector2i.ZERO


func _mesh_at(parent: Node, pos: Vector3) -> MeshInstance3D:
	for child in parent.get_children():
		if child is MeshInstance3D:
			var mesh_node: MeshInstance3D = child
			if absf(mesh_node.position.x - pos.x) < TILE_EPS \
					and absf(mesh_node.position.z - pos.z) < TILE_EPS \
					and mesh_node.position.y > 0.2:
				return mesh_node
	return null


func _geometry_count() -> int:
	return _board.get_node("Geometry").get_child_count()


## Максимальная высота стен, перпендикулярных оси Z, по ту или иную сторону от центра.
## Боковые (X-стены) не учитываем: они тянутся вдоль последнего ряда и дают ложный рост.
func _z_wall_height(z_limit: float, beyond: bool) -> float:
	var best := 0.0
	for child in _board.get_node("Geometry").get_children():
		if not child is MeshInstance3D:
			continue
		var mesh_node: MeshInstance3D = child
		var box := mesh_node.mesh as BoxMesh
		if box == null or box.size.z >= box.size.x:
			continue
		var passes := mesh_node.position.z > z_limit if beyond else mesh_node.position.z < z_limit
		if passes:
			best = maxf(best, box.size.y)
	return best


func _preview_count() -> int:
	var preview := _board.get_node_or_null("Preview")
	return preview.get_child_count() if preview != null else 0


func _label_text(path: String) -> String:
	var node := _hud.get_node_or_null(path)
	return node.text if node is Label else ""


func _check(what: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("   OK   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failures += 1
	printerr("   FAIL " + what)
