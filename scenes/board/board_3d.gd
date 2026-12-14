class_name Board3D
extends Node3D

## Визуальная 3D-доска комнаты.
##
## АРХИТЕКТУРА: этот скрипт НИЧЕГО не считает по правилам игры. Все данные
## (размер сетки, стены, провалы, поворотные круги, портал) приходят из
## GridSimulator, а результат хода — из GridSimulator.MoveResult.
## Сцена только строит меши и проигрывает анимации.
##
## Маппинг координат: клетка (gx, gy) -> Vector3(gx, 0.0, gy).
## Клетка = 1.0, +X вправо, +Z вниз к камере, +Y вверх.
##
## Кнопки (B) и лазеры (L) ядро поддерживает, но уровни I–X их пока не содержат,
## поэтому на доске они не рисуются — см. ревью A-находку B8.

const TILE_SIZE := 0.96
const TILE_THICK := 0.24
const SEAM_THICK := 0.30
const WALL_THICK := 0.32
const WALL_HEIGHT := 1.6
## Высота срезанного переднего бортика: ближняя к камере стена не должна
## закрывать последний ряд сетки при наклоне ~53°.
const CURB_HEIGHT := 0.34
const COLUMN_SIZE := 0.94
const COLUMN_HEIGHT := 1.5
const FRAGILE_HEIGHT := 1.1
const FRAGILE_BASE_Y := FRAGILE_HEIGHT * 0.5

const CAMERA_PITCH := -53.0
const CAMERA_ISO_YAW := 45.0
const CAMERA_DISTANCE := 26.0
## Доля кадра, которую занимает содержимое по ограничивающей оси.
const FIT_MARGIN := 0.76

## Пружинистая сборка комнаты из пустоты (Этап 3).
const ASSEMBLY_DROP := 3.5
const ASSEMBLY_TIME := 0.40
const ASSEMBLY_DELAY_STEP := 0.03
const ASSEMBLY_DELAY_MAX := 0.18

## Бит 125 BPM: период 0.48 сек.
const BEAT_PERIOD := 0.48

## Импульс камеры в сторону рывка и короткий screen shake.
const CAMERA_KICK_DISTANCE := 0.30
const CAMERA_KICK_ROLL := 2.0
## Наклон-кивок камеры при движении по экранной вертикали (вверх/вниз).
const CAMERA_KICK_PITCH := 1.6
const CAMERA_KICK_TIME := 0.34
const CAMERA_SHAKE_DEFAULT := 0.07
const CAMERA_SHAKE_TIME := 0.20

const COLOR_FLOOR := Color("#B4BAC5")
const COLOR_SEAM := Color("#14181F")
const COLOR_COLUMN := Color("#7A8290")
const COLOR_FRAGILE := Color("#B9A98C")
const COLOR_CRACK := Color("#4A3F33")
const COLOR_WALL := Color("#3A4150")
const COLOR_NEON := Color("#00E5FF")
const COLOR_HAZARD := Color("#FFAA00")

## Лабораторные пропсы: серо-сталь и приглушённые акценты, без сигнальных неонов.
const COLOR_PROP_BASE := Color("#171A21")
const COLOR_METAL_LIGHT := Color("#8A9099")
const COLOR_METAL := Color("#5F6672")
const COLOR_METAL_DARK := Color("#3C424C")
const COLOR_SCREEN := Color("#26303A")
const COLOR_CARDBOARD := Color("#6E6355")
const COLOR_ACCENT_GREEN := Color("#4E7A52")
const COLOR_ACCENT_WARM := Color("#8A6A3A")
const COLOR_GLASS_GREEN := Color("#3E5F47")

## Подогреватель: парящая вращающаяся термо-ячейка с тёплым свечением.
const HEATER_HEIGHT := 0.62
## Спрайты pixelfx (res://assets/fx): портал и подбор подогревателя.
const FX_PORTAL_PAD := "teleporter-pad"
const FX_COLLECT_BURST := "collect-burst"
const FX_HIT_SPARK := "hit-spark"
## Клетка = 1.0 мира; 96 px подушки портала ~1.7 клетки (заметно в ортокадре).
const FX_PORTAL_PIXEL := 0.018
const FX_COLLECT_PIXEL := 0.012
const FX_HIT_SPARK_PIXEL := 0.014
const HEATER_BOB := 0.05
const HEATER_BOB_SPEED := 2.2
const HEATER_SPIN := 1.8

## Пропорции squash & stretch у пропса при ударе платформой.
const SQUASH_Y := 0.80
const SQUASH_XZ := 1.09
const SQUASH_TIME := 0.11

@onready var _camera: Camera3D = $Camera3D
@onready var _geometry: Node3D = $Geometry

var _sim: GridSimulator = null
var _iso := false
var _materials: Dictionary = {}
## Vector2i -> MeshInstance3D блока гипсокартона
var _fragile: Dictionary = {}
## Vector2i -> Node3D процедурной модели пропса (solid-колонна)
var _props: Dictionary = {}
## Vector2i -> Node3D парящей термо-ячейки
var _heaters: Dictionary = {}
## Манипуляторы robo_arm, качающиеся в такт 125 BPM.
var _robo_arms: Array[Node3D] = []
## Узлы-стрелки поворотных кругов (в метаданных "spin" лежит угловая скорость).
var _rotator_arrows: Array[Node3D] = []
## Светящиеся панели портала: обновляются при sync().
var _portal_meshes: Array[MeshInstance3D] = []
## Спрайты-подушки портала (teleporter-pad); видны, пока портал активен.
var _portal_pads: Array[AnimatedSprite3D] = []
var _preview_root: Node3D = null
var _fx_root: Node3D = null
var _anim_tweens: Array[Tween] = []
## Узлы, которые анимация сборки двигает: node -> целевая локальная позиция.
var _assembly_targets: Dictionary = {}
## Временные эффекты (вспышки, обломки): освобождаются при kill_anims().
var _fx_nodes: Array[Node3D] = []
## Габариты сгенерированной геометрии — по ним настраивается ортокамера.
var _aabb_valid := false
var _aabb := AABB()

## Поза камеры без импульсов: база + пружинистые смещения.
var _cam_base := Vector3.ZERO
var _cam_yaw_deg := 0.0
var _cam_right := Vector3.RIGHT
var _cam_up := Vector3.UP
var _kick_vec := Vector3.ZERO
var _kick_roll := 0.0
var _kick_pitch := 0.0
var _kick_dir := Vector3.ZERO
var _kick_dir_roll := 0.0
var _kick_dir_pitch := 0.0
var _shake_vec := Vector3.ZERO
var _shake_strength := CAMERA_SHAKE_DEFAULT
var _cam_tween: Tween = null
var _shake_tween: Tween = null

## Фаза бита для мягкой пульсации портала.
var _beat_time := 0.0


func _ready() -> void:
	_init_materials()
	_preview_root = Node3D.new()
	_preview_root.name = "Preview"
	add_child(_preview_root)
	_fx_root = Node3D.new()
	_fx_root.name = "Fx"
	add_child(_fx_root)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_update_camera):
		vp.size_changed.connect(_update_camera)


func _process(delta: float) -> void:
	for arrow in _rotator_arrows:
		if not is_instance_valid(arrow):
			continue
		arrow.rotate_y(float(arrow.get_meta("spin", 0.0)) * delta)
	_beat_time += delta
	_pulse_portal(1.0 - fmod(_beat_time, BEAT_PERIOD) / BEAT_PERIOD)
	_animate_heaters(delta)
	_animate_robo_arms()


# ---------------------------------------------------------------- публичный API

## Полная перегенерация доски из данных уровня.
func build(sim: GridSimulator) -> void:
	_sim = sim
	kill_anims()
	clear_preview()
	_clear_geometry()
	_build_floor()
	_build_perimeter()
	_build_columns_and_fragile()
	_build_rotators()
	_build_heaters()
	_rebuild_aabb()
	_update_camera()
	_refresh_portal()


## Мгновенная синхронизация после undo()/restart(): без анимаций.
func sync(sim: GridSimulator) -> void:
	_sim = sim
	for cell in _fragile.keys():
		var node: MeshInstance3D = _fragile[cell]
		node.scale = Vector3.ONE
		node.position.y = FRAGILE_BASE_Y
		node.visible = sim.fragile_walls.has(cell)
	for cell in _heaters.keys():
		var heater: Node3D = _heaters[cell]
		if is_instance_valid(heater):
			heater.scale = Vector3.ONE
			heater.position.y = 0.0
			heater.visible = sim.heaters.has(cell)
	for cell in _props.keys():
		var prop: Node3D = _props[cell]
		if is_instance_valid(prop):
			prop.scale = Vector3.ONE
	_refresh_portal()


## Визуальное поглощение подогревателей: вспышка частиц и исчезновение.
## Узел остаётся в словаре, чтобы sync() мог вернуть его на пол при Undo.
func apply_collected_heaters(cells: Array[Vector2i]) -> void:
	for cell in cells:
		if not _heaters.has(cell):
			continue
		var node: Node3D = _heaters[cell]
		if not is_instance_valid(node) or not node.visible:
			continue
		var burst_at := node.position + Vector3(0.0, HEATER_HEIGHT, 0.0)
		_burst_at(burst_at, COLOR_HAZARD, 18)
		play_pixel_fx(FX_COLLECT_BURST, burst_at, FX_COLLECT_PIXEL)
		var tween := create_tween()
		tween.set_parallel(true)
		tween.tween_property(node, "scale", Vector3(0.05, 0.05, 0.05), 0.18) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.tween_property(node, "position:y", node.position.y + 0.35, 0.18) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.chain().tween_callback(func() -> void: node.visible = false)
		_anim_tweens.append(tween)


## Вспышка hit-spark в точке удара платформы о стену/торец.
func pixel_impact(at: Vector3) -> void:
	play_pixel_fx(FX_HIT_SPARK, at + Vector3(0.0, 0.12, 0.0), FX_HIT_SPARK_PIXEL)


## Упругий отклик пропса на удар платформой (squash & stretch ~125 BPM).
func squash_props(cells: Array) -> void:
	for raw in cells:
		var cell: Vector2i = raw
		if not _props.has(cell):
			continue
		var prop: Node3D = _props[cell]
		if not is_instance_valid(prop):
			continue
		var tween := create_tween()
		tween.tween_property(prop, "scale",
			Vector3(SQUASH_XZ, SQUASH_Y, SQUASH_XZ), SQUASH_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(prop, "scale", Vector3.ONE, SQUASH_TIME * 1.6) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		_anim_tweens.append(tween)


## Разлёт разрушенного гипсокартона.
func apply_destroyed(cells: Array[Vector2i]) -> void:
	for cell in cells:
		if not _fragile.has(cell):
			continue
		var node: MeshInstance3D = _fragile[cell]
		_burst_at(node.position, COLOR_FRAGILE, 16)
		var tween := create_tween()
		tween.set_parallel(true)
		tween.tween_property(node, "position:y", FRAGILE_BASE_Y - 0.6, 0.22) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(node, "scale", Vector3(0.06, 0.06, 0.06), 0.22) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.chain().tween_callback(func() -> void: node.visible = false)
		_anim_tweens.append(tween)


## Убивает все активные Tween доски. Обязательный вызов перед undo()/restart(),
## иначе доигрывающая анимация перезапишет восстановленное состояние.
func kill_anims() -> void:
	for tween in _anim_tweens:
		if tween != null and tween.is_valid():
			tween.kill()
	_anim_tweens.clear()
	_cam_tween = null
	_shake_tween = null
	# Прерванная сборка не должна оставлять элементы под полом.
	_finish_assembly()
	_kick_vec = Vector3.ZERO
	_kick_roll = 0.0
	_kick_pitch = 0.0
	_shake_vec = Vector3.ZERO
	for cell in _props.keys():
		var prop: Node3D = _props[cell]
		if is_instance_valid(prop):
			prop.scale = Vector3.ONE
	for cell in _heaters.keys():
		var heater: Node3D = _heaters[cell]
		if is_instance_valid(heater) and is_instance_valid(_sim):
			heater.scale = Vector3.ONE
			heater.position.y = 0.0
			heater.visible = _sim.heaters.has(cell)
	for node in _fx_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_fx_nodes.clear()
	_apply_pose()


## Одноразовый pixelfx-спрайт в точке мира. Узел сам освобождается по концу
## анимации и попадает в _fx_nodes, чтобы kill_anims() его снял при Z/R.
func play_pixel_fx(fx_name: String, at: Vector3, pixel_size: float) -> AnimatedSprite3D:
	if _fx_root == null:
		return null
	var sprite := PixelFx.make_sprite_3d(fx_name, pixel_size)
	if sprite == null:
		return null
	sprite.position = at
	_fx_root.add_child(sprite)
	_fx_nodes.append(sprite)
	sprite.animation_finished.connect(func() -> void: _free_fx(sprite))
	sprite.play(PixelFx.ANIM)
	return sprite


func toggle_camera_angle() -> void:
	_iso = not _iso
	_update_camera()


func is_iso() -> bool:
	return _iso


## Пружинистая сборка комнаты из пустоты: все элементы вылетают снизу
## (y = -3.5 -> 0.0) волной от входа. При R/Z НЕ вызывается — там sync().
func play_assembly() -> void:
	_finish_assembly()
	if _sim == null:
		return
	var origin := _entry_point()
	for child in _geometry.get_children():
		if not (child is Node3D):
			continue
		var node := child as Node3D
		var target := node.position
		var dist := Vector2(target.x - origin.x, target.z - origin.z).length()
		var delay := minf(dist * ASSEMBLY_DELAY_STEP, ASSEMBLY_DELAY_MAX)
		node.position = target - Vector3(0.0, ASSEMBLY_DROP, 0.0)
		_assembly_targets[node] = target
		var tween := create_tween()
		tween.tween_property(node, "position", target, ASSEMBLY_TIME).set_delay(delay) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_callback(func() -> void: _assembly_targets.erase(node))
		_anim_tweens.append(tween)


## Толчок камеры в сторону рывка с пружинистым возвратом.
## Направление рывка раскладывается по экранным осям камеры: горизонтальная
## составляющая даёт сдвиг + крен (~2°), вертикальная — сдвиг + кивок камеры.
## Без разложения по _cam_up рывки вверх/вниз не ощущались вовсе.
func kick_camera(dir: Vector2i) -> void:
	if _camera == null:
		return
	var world_dir := Vector3(float(dir.x), 0.0, float(dir.y))
	if world_dir.length() < 0.001:
		return
	world_dir = world_dir.normalized()
	var lateral := world_dir.dot(_cam_right)
	var along := world_dir.dot(_cam_up)
	var screen_dir := _cam_right * lateral + _cam_up * along
	if screen_dir.length() > 0.0001:
		screen_dir = screen_dir.normalized()
	# Камера «отстаёт» от платформы: смещение противоположно направлению рывка.
	_kick_dir = screen_dir * -CAMERA_KICK_DISTANCE
	_kick_dir_roll = CAMERA_KICK_ROLL * lateral
	_kick_dir_pitch = -CAMERA_KICK_PITCH * along
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.tween_method(_apply_kick, 1.0, 0.0, CAMERA_KICK_TIME) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_anim_tweens.append(_cam_tween)


## Короткий микро-импульс: удар о стену, разрушение гипсокартона.
func screen_shake(strength: float = CAMERA_SHAKE_DEFAULT) -> void:
	if _camera == null:
		return
	_shake_strength = clampf(strength, 0.0, 0.35)
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = create_tween()
	_shake_tween.tween_method(_apply_shake, 1.0, 0.0, CAMERA_SHAKE_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_anim_tweens.append(_shake_tween)


## Вспышка неонового кольца при развороте платформы на поворотном круге.
func flash_rotator(cell: Vector2i) -> void:
	if _fx_root == null:
		return
	var mat := _fx_material(COLOR_NEON)
	var disc := _cylinder(_fx_root, 0.42, 0.03,
		grid_to_world(cell.x, cell.y) + Vector3(0.0, 0.06, 0.0), mat)
	disc.scale = Vector3(0.5, 1.0, 0.5)
	_fx_nodes.append(disc)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(disc, "scale", Vector3(2.2, 1.0, 2.2), 0.34) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.34)
	tween.chain().tween_callback(func() -> void: _free_fx(disc))
	_anim_tweens.append(tween)


# --------------------------------------------------- сборка, камера и эффекты

func _entry_point() -> Vector3:
	if _sim != null and not _sim.start_cells.is_empty():
		return cells_midpoint(_sim.start_cells)
	return board_center()


## Мгновенно доигрывает сборку (нужно перед undo/restart и при пропуске).
func _finish_assembly() -> void:
	for key in _assembly_targets.keys():
		var node := key as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var target = _assembly_targets[key]
		if target is Vector3:
			node.position = target
	_assembly_targets.clear()


func _apply_kick(k: float) -> void:
	_kick_vec = _kick_dir * k
	_kick_roll = _kick_dir_roll * k
	_kick_pitch = _kick_dir_pitch * k
	_apply_pose()


func _apply_shake(k: float) -> void:
	var amp := _shake_strength * k
	_shake_vec = _cam_right * randf_range(-amp, amp) + _cam_up * randf_range(-amp, amp)
	_apply_pose()


func _apply_pose() -> void:
	if _camera == null:
		return
	_camera.rotation_degrees = Vector3(CAMERA_PITCH + _kick_pitch, _cam_yaw_deg, _kick_roll)
	_camera.position = _cam_base + _kick_vec + _shake_vec


func _free_fx(node: Node3D) -> void:
	_fx_nodes.erase(node)
	if is_instance_valid(node):
		node.queue_free()


func _fx_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 2.5
	m.vertex_color_use_as_albedo = true
	return m


## Материал для частиц: тот же неон, но с билбордом (иначе квад вырождается).
func _particle_material(color: Color) -> StandardMaterial3D:
	var m := _fx_material(color)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


## Разлёт обломков и пыли (например, при разрушении гипсокартона).
func _burst_at(pos: Vector3, color: Color, amount: int) -> void:
	if _fx_root == null:
		return
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.emitting = false
	parts.amount = maxi(amount, 4)
	parts.lifetime = 0.62
	parts.explosiveness = 1.0
	parts.direction = Vector3(0.0, 1.0, 0.0)
	parts.spread = 75.0
	parts.initial_velocity_min = 1.1
	parts.initial_velocity_max = 3.1
	parts.gravity = Vector3(0.0, -7.5, 0.0)
	# Ортокадр ~128 px на клетку: 12-28 px на обломок, иначе разлёт не читается.
	parts.scale_amount_min = 0.5
	parts.scale_amount_max = 1.25
	parts.color = color
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	parts.mesh = quad
	parts.material_override = _particle_material(color)
	parts.position = pos
	_fx_root.add_child(parts)
	_fx_nodes.append(parts)
	parts.emitting = true
	var tween := create_tween()
	tween.tween_interval(1.2)
	tween.tween_callback(func() -> void: _free_fx(parts))
	_anim_tweens.append(tween)


## Мягкая пульсация портала в такт 125 BPM.
func _pulse_portal(pulse: float) -> void:
	if _portal_meshes.is_empty():
		return
	var boost := 1.0 + 0.22 * pulse * pulse
	for mesh in _portal_meshes:
		if not is_instance_valid(mesh) or mesh.material_override == null:
			continue
		var mat := mesh.material_override as StandardMaterial3D
		if mat == null:
			continue
		mat.emission_energy_multiplier = float(mesh.get_meta("base_energy", 1.0)) * boost


## Пунктирный предпросмотр траектории + призрак конечной позиции платформы.
func draw_preview(res: GridSimulator.MoveResult) -> void:
	clear_preview()
	if res == null or res.outcome == GridSimulator.MoveOutcome.NO_OP:
		return

	var points := _path_points(res)
	if points.size() >= 2:
		var dash_mat := _mat("preview_line")
		for i in range(points.size() - 1):
			_draw_dashed(points[i], points[i + 1], dash_mat)

	if res.end_cells.size() == 2:
		var ghost := _box(_preview_root,
			Vector3(2.0 * TILE_SIZE, 0.16, TILE_SIZE),
			cells_midpoint(res.end_cells) + Vector3(0.0, 0.12, 0.0),
			_mat("ghost"))
		var delta: Vector2i = res.end_cells[1] - res.end_cells[0]
		if delta.x == 0:
			ghost.rotation.y = PI / 2.0

	# Метка опасного исхода — предупреждающая рамка под призраком.
	if _is_defeat(res.outcome):
		for cell in res.end_cells:
			_add_glow_frame(_preview_root, cell, _mat("hazard_soft"))


func clear_preview() -> void:
	if _preview_root == null:
		return
	for child in _preview_root.get_children():
		_preview_root.remove_child(child)
		child.queue_free()


func grid_to_world(gx: int, gy: int) -> Vector3:
	return Vector3(float(gx), 0.0, float(gy))


func cells_midpoint(cells: Array) -> Vector3:
	if cells.is_empty():
		return Vector3.ZERO
	var sum := Vector3.ZERO
	for cell in cells:
		sum += grid_to_world(cell.x, cell.y)
	return sum / float(cells.size())


func board_center() -> Vector3:
	if _sim == null:
		return Vector3.ZERO
	return Vector3((_sim.width - 1) * 0.5, 0.0, (_sim.height - 1) * 0.5)


## Мировая точка поворотного круга (ось вращения платформы).
func rotator_world(cell: Vector2i) -> Vector3:
	return grid_to_world(cell.x, cell.y)


# ------------------------------------------------------------------ материалы

func _mat(name: String) -> StandardMaterial3D:
	if _materials.has(name):
		return _materials[name]
	push_error("Board3D: неизвестный материал '%s'" % name)
	return StandardMaterial3D.new()


func _make_solid(albedo: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = 0.0
	return m


func _make_neon(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 1.0
	return m


func _init_materials() -> void:
	_materials["floor"] = _make_solid(COLOR_FLOOR, 0.85)
	_materials["seam"] = _make_solid(COLOR_SEAM, 0.95)
	_materials["column"] = _make_solid(COLOR_COLUMN, 0.7)
	_materials["fragile"] = _make_solid(COLOR_FRAGILE, 0.9)
	_materials["crack"] = _make_neon(COLOR_CRACK, 0.05)
	_materials["wall"] = _make_solid(COLOR_WALL, 0.6)

	# Пропсы: корпус и базовые подставки в серо-стальных тонах, без сигнальных неонов.
	_materials["prop_base"] = _make_solid(COLOR_PROP_BASE, 0.9)
	_materials["metal_light"] = _make_solid(COLOR_METAL_LIGHT, 0.45)
	_materials["metal"] = _make_solid(COLOR_METAL, 0.65)
	_materials["metal_dark"] = _make_solid(COLOR_METAL_DARK, 0.8)
	_materials["cardboard"] = _make_solid(COLOR_CARDBOARD, 0.95)
	_materials["screen"] = _make_neon(COLOR_SCREEN, 0.30)
	_materials["accent_green"] = _make_neon(COLOR_ACCENT_GREEN, 0.60)
	_materials["accent_warm"] = _make_neon(COLOR_ACCENT_WARM, 0.45)
	_materials["glass_green"] = _make_neon(COLOR_GLASS_GREEN, 0.35)
	_materials["heater_core"] = _make_neon(COLOR_HAZARD, 3.2)
	_materials["heater_glow"] = _make_neon(COLOR_HAZARD, 0.9)

	_materials["neon"] = _make_neon(COLOR_NEON, 4.0)
	_materials["rotator_disc"] = _make_neon(COLOR_NEON, 1.4)
	_materials["portal"] = _make_neon(COLOR_HAZARD, 5.0)
	_materials["portal_floor"] = _make_neon(COLOR_HAZARD, 1.6)
	_materials["hazard"] = _make_neon(COLOR_HAZARD, 3.0)
	_materials["hazard_soft"] = _make_neon(COLOR_HAZARD, 1.1)

	var line := _make_neon(COLOR_NEON, 2.4)
	line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_materials["preview_line"] = line

	var ghost := StandardMaterial3D.new()
	ghost.albedo_color = Color(COLOR_NEON.r, COLOR_NEON.g, COLOR_NEON.b, 0.22)
	ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost.emission_enabled = true
	ghost.emission = COLOR_NEON
	ghost.emission_energy_multiplier = 1.5
	_materials["ghost"] = ghost


# --------------------------------------------------------------------- пол

func _clear_geometry() -> void:
	_fragile.clear()
	_props.clear()
	_heaters.clear()
	_robo_arms.clear()
	_rotator_arrows.clear()
	_portal_meshes.clear()
	_portal_pads.clear()
	for child in _geometry.get_children():
		_geometry.remove_child(child)
		child.queue_free()


func _build_floor() -> void:
	var w := _sim.width
	var h := _sim.height
	var floor_mat := _mat("floor")
	var seam_mat := _mat("seam")

	for gx in range(w):
		for gy in range(h):
			var cell := Vector2i(gx, gy)
			var base := grid_to_world(gx, gy)
			if _sim.voids.has(cell):
				_add_glow_frame(_geometry, cell, _mat("hazard"))
				continue
			# Тёмный шов: верх на 1 см ниже плитки, поэтому виден как контур.
			_box(_geometry, Vector3(TILE_SIZE + 0.04, SEAM_THICK, TILE_SIZE + 0.04),
				base + Vector3(0.0, -0.16, 0.0), seam_mat)
			_box(_geometry, Vector3(TILE_SIZE, TILE_THICK, TILE_SIZE),
				base + Vector3(0.0, -TILE_THICK * 0.5, 0.0), floor_mat)


func _add_glow_frame(parent: Node3D, cell: Vector2i, mat: Material) -> void:
	var base := grid_to_world(cell.x, cell.y)
	var half := TILE_SIZE * 0.5
	var bar := 0.06
	for offset in [
		Vector3(0.0, 0.0, -half),
		Vector3(0.0, 0.0, half),
		Vector3(-half, 0.0, 0.0),
		Vector3(half, 0.0, 0.0),
	]:
		var size := Vector3(TILE_SIZE, bar, bar) if offset.z != 0.0 else Vector3(bar, bar, TILE_SIZE)
		_box(parent, size, base + offset + Vector3(0.0, -0.02, 0.0), mat)


# --------------------------------------------------------------- периметр

func _side_out(side: String) -> Vector3:
	match side:
		"top": return Vector3(0.0, 0.0, -1.0)
		"bottom": return Vector3(0.0, 0.0, 1.0)
		"left": return Vector3(-1.0, 0.0, 0.0)
		"right": return Vector3(1.0, 0.0, 0.0)
	return Vector3.ZERO


func _build_perimeter() -> void:
	var w := _sim.width
	var h := _sim.height
	for gx in range(w):
		_add_perimeter_cell(Vector2i(gx, 0), "top")
		_add_perimeter_cell(Vector2i(gx, h - 1), "bottom")
	for gy in range(h):
		_add_perimeter_cell(Vector2i(0, gy), "left")
		_add_perimeter_cell(Vector2i(w - 1, gy), "right")


func _add_perimeter_cell(cell: Vector2i, side: String) -> void:
	# Колонна/пропс занимает клетку, а стена периметра стоит за её краем:
	# препятствие у стены всегда подпирает стена, а не пустота.
	var is_portal := side == _sim.portal_side and _sim.portal_cells.has(cell)
	if is_portal:
		_build_portal_gate(cell, side)
		return
	_build_perimeter_wall(cell, side, _mat("wall"))


func _build_perimeter_wall(cell: Vector2i, side: String, mat: Material) -> void:
	var out := _side_out(side)
	var height := _wall_height_for(side)
	var center := grid_to_world(cell.x, cell.y) + out * (TILE_SIZE * 0.5 + WALL_THICK * 0.5)
	center.y = height * 0.5
	var size := Vector3(TILE_SIZE, height, WALL_THICK) if absf(out.z) > 0.5 \
		else Vector3(WALL_THICK, height, TILE_SIZE)
	_box(_geometry, size, center, mat)


## Ближняя к камере стена срезается до бортика, иначе при наклоне ~53° она
## перекрывает последний ряд сетки. Если портал на этой стороне — стенка полная.
func _wall_height_for(side: String) -> float:
	if side == "bottom" and _sim.portal_side != "bottom":
		return CURB_HEIGHT
	return WALL_HEIGHT


func _build_portal_gate(cell: Vector2i, side: String) -> void:
	var out := _side_out(side)
	var height := _wall_height_for(side)
	var center := grid_to_world(cell.x, cell.y) + out * (TILE_SIZE * 0.5 + WALL_THICK * 0.5)
	center.y = height * 0.5
	var size := Vector3(TILE_SIZE, height, 0.10) if absf(out.z) > 0.5 \
		else Vector3(0.10, height, TILE_SIZE)
	var panel := _box(_geometry, size, center, _mat("portal"))
	_portal_meshes.append(panel)

	# Боковые стойки проёма — чтобы арка читалась как дверь, а не как дырка.
	var post_size := Vector3(0.12, height, 0.12)
	var lateral := Vector3(1.0, 0.0, 0.0) if absf(out.z) > 0.5 else Vector3(0.0, 0.0, 1.0)
	for sign_dir in [-1.0, 1.0]:
		_box(_geometry, post_size, center + lateral * (TILE_SIZE * 0.5 * sign_dir), _mat("wall"))

	# Светящаяся площадка на полу клетки портала.
	var floor_glow := _box(_geometry, Vector3(TILE_SIZE * 0.9, 0.03, TILE_SIZE * 0.9),
		grid_to_world(cell.x, cell.y) + Vector3(0.0, 0.005, 0.0), _mat("portal_floor"))
	floor_glow.set_meta("portal_floor", true)
	_portal_meshes.append(floor_glow)

	# Pixelfx-подушка портала (световой столб и кольца) поверх площадки.
	var pad := PixelFx.make_sprite_3d(FX_PORTAL_PAD, FX_PORTAL_PIXEL)
	if pad != null:
		pad.position = grid_to_world(cell.x, cell.y) + Vector3(0.0, 0.06, 0.0)
		_geometry.add_child(pad)
		pad.play(PixelFx.ANIM)
		_portal_pads.append(pad)


func _refresh_portal() -> void:
	var active := _sim != null and _sim.portal_active
	for pad in _portal_pads:
		if is_instance_valid(pad):
			pad.visible = active
	var gate_energy := 5.0 if active else 0.35
	var floor_energy := 1.6 if active else 0.18
	for mesh in _portal_meshes:
		if not is_instance_valid(mesh) or mesh.material_override == null:
			continue
		var mat := mesh.material_override as StandardMaterial3D
		if mat == null:
			continue
		var base := floor_energy if mesh.has_meta("portal_floor") else gate_energy
		mesh.set_meta("base_energy", base)
		mat.emission_energy_multiplier = base


# ------------------------------------------------------- колонны и гипсокартон

func _build_columns_and_fragile() -> void:
	for cell in _sim.solid_walls.keys():
		_build_prop(cell)

	var fragile_mat := _mat("fragile")
	for cell in _sim.initial_fragile_walls.keys():
		var pos := grid_to_world(cell.x, cell.y) + Vector3(0.0, FRAGILE_BASE_Y, 0.0)
		var node := _box(_geometry, Vector3(COLUMN_SIZE, FRAGILE_HEIGHT, COLUMN_SIZE), pos, fragile_mat)
		_add_crack_marks(node)
		node.visible = _sim.fragile_walls.has(cell)
		_fragile[cell] = node


func _add_crack_marks(node: MeshInstance3D) -> void:
	var crack_mat := _mat("crack")
	for i in range(2):
		var stripe := _box(node, Vector3(0.72, 0.05, 0.05),
			Vector3(0.0, 0.18 - 0.34 * i, COLUMN_SIZE * 0.5 + 0.01), crack_mat)
		stripe.rotation.z = 0.55 if i == 0 else -0.4


# ------------------------------------------------------------ лабораторные пропсы

## Тип пропса: поле "prop" из JSON, иначе — по куратору этажа.
func _prop_kind(cell: Vector2i) -> String:
	var kind := String(_sim.solid_props.get(cell, ""))
	if not kind.is_empty():
		return kind
	if _sim.curator == "boris":
		return "tech_crate"
	return "work_desk"


func _build_prop(cell: Vector2i) -> void:
	var kind := _prop_kind(cell)
	var root := Node3D.new()
	root.name = "Prop_%s_%d_%d" % [kind, cell.x, cell.y]
	root.position = grid_to_world(cell.x, cell.y)
	_geometry.add_child(root)
	# Тёмная подставка: строго внутри клетки 1x1.
	_box(root, Vector3(COLUMN_SIZE, 0.08, COLUMN_SIZE),
		Vector3(0.0, 0.04, 0.0), _mat("prop_base"))
	match kind:
		"server_rack":
			_prop_server_rack(root)
		"pallet_boxes":
			_prop_pallet_boxes(root)
		"coffee_station":
			_prop_coffee_station(root)
		"lab_rack":
			_prop_lab_rack(root)
		"robo_arm":
			_prop_robo_arm(root)
		"turret_stand":
			_prop_turret_stand(root)
		"tech_crate":
			_prop_tech_crate(root)
		_:
			_prop_work_desk(root)
	_props[cell] = root


func _prop_work_desk(root: Node3D) -> void:
	const TOP := 0.62
	_box(root, Vector3(0.80, 0.06, 0.54), Vector3(0.0, TOP, 0.0), _mat("metal"))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(root, Vector3(0.07, TOP, 0.07),
				Vector3(0.33 * sx, TOP * 0.5, 0.21 * sz), _mat("metal_dark"))
	# Монитор на подставке.
	_box(root, Vector3(0.12, 0.05, 0.12), Vector3(0.0, TOP + 0.055, 0.15), _mat("metal_dark"))
	_box(root, Vector3(0.06, 0.16, 0.05), Vector3(0.0, TOP + 0.16, 0.15), _mat("metal_dark"))
	_box(root, Vector3(0.46, 0.28, 0.05), Vector3(0.0, TOP + 0.34, 0.15), _mat("metal_dark"))
	_box(root, Vector3(0.40, 0.22, 0.02), Vector3(0.0, TOP + 0.34, 0.12), _mat("screen"))
	# Клавиатура.
	_box(root, Vector3(0.36, 0.03, 0.14), Vector3(0.0, TOP + 0.045, -0.14), _mat("metal_light"))
	_box(root, Vector3(0.08, 0.02, 0.10), Vector3(0.30, TOP + 0.04, -0.12), _mat("metal_light"))


func _prop_server_rack(root: Node3D) -> void:
	_box(root, Vector3(0.58, 1.24, 0.58), Vector3(0.0, 0.70, 0.0), _mat("metal_dark"))
	_box(root, Vector3(0.60, 0.04, 0.60), Vector3(0.0, 1.34, 0.0), _mat("metal_light"))
	_box(root, Vector3(0.46, 1.08, 0.03), Vector3(0.0, 0.72, 0.30), _mat("metal"))
	for row in range(6):
		var y := 0.30 + 0.15 * float(row)
		_box(root, Vector3(0.28, 0.05, 0.02), Vector3(-0.04, y, 0.32), _mat("metal_light"))
		_box(root, Vector3(0.035, 0.035, 0.02), Vector3(0.15, y, 0.32), _mat("accent_green"))


func _prop_pallet_boxes(root: Node3D) -> void:
	_box(root, Vector3(0.84, 0.10, 0.64), Vector3(0.0, 0.13, 0.0), _mat("metal_dark"))
	_box(root, Vector3(0.42, 0.36, 0.40), Vector3(-0.18, 0.36, -0.04), _mat("cardboard"))
	_box(root, Vector3(0.36, 0.30, 0.32), Vector3(0.22, 0.33, 0.06), _mat("cardboard"))
	_box(root, Vector3(0.30, 0.24, 0.26), Vector3(-0.16, 0.66, 0.02), _mat("cardboard"))
	_box(root, Vector3(0.30, 0.02, 0.24), Vector3(0.22, 0.49, 0.06), _mat("accent_warm"))


func _prop_coffee_station(root: Node3D) -> void:
	const DECK := 0.87
	_box(root, Vector3(0.68, 0.74, 0.56), Vector3(0.0, 0.45, 0.0), _mat("metal"))
	_box(root, Vector3(0.74, 0.05, 0.60), Vector3(0.0, DECK - 0.025, 0.0), _mat("metal_light"))
	_box(root, Vector3(0.36, 0.38, 0.30), Vector3(-0.09, DECK + 0.19, -0.06), _mat("metal_dark"))
	_box(root, Vector3(0.12, 0.12, 0.02), Vector3(-0.09, DECK + 0.26, 0.10), _mat("screen"))
	_box(root, Vector3(0.05, 0.09, 0.05), Vector3(-0.09, DECK + 0.05, 0.07), _mat("metal_light"))
	_cylinder(root, 0.055, 0.10, Vector3(-0.09, DECK + 0.05, 0.17), _mat("metal_light"))
	_cylinder(root, 0.055, 0.09, Vector3(0.24, DECK + 0.045, 0.14), _mat("accent_warm"))


func _prop_lab_rack(root: Node3D) -> void:
	for sx: float in [-1.0, 1.0]:
		_box(root, Vector3(0.07, 1.26, 0.07), Vector3(0.34 * sx, 0.71, 0.0), _mat("metal_dark"))
	var shelves: Array[float] = [0.38, 0.74, 1.10]
	var spots: Array[float] = [-0.20, 0.0, 0.20]
	for i in range(shelves.size()):
		var y := shelves[i]
		_box(root, Vector3(0.78, 0.04, 0.42), Vector3(0.0, y, 0.0), _mat("metal"))
		for j in range(spots.size()):
			var h := 0.16 + 0.04 * float((i + j) % 3)
			_cylinder(root, 0.055, h, Vector3(spots[j] + 0.03 * float(j), y + 0.02 + h * 0.5, 0.02),
				_mat("glass_green"))


func _prop_robo_arm(root: Node3D) -> void:
	_cylinder(root, 0.26, 0.10, Vector3(0.0, 0.13, 0.0), _mat("metal_dark"))
	_cylinder(root, 0.15, 0.22, Vector3(0.0, 0.29, 0.0), _mat("metal"))
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	pivot.position = Vector3(0.0, 0.40, 0.0)
	root.add_child(pivot)
	_box(pivot, Vector3(0.13, 0.50, 0.13), Vector3(0.0, 0.25, 0.0), _mat("metal_light"))
	var elbow := Node3D.new()
	elbow.name = "Elbow"
	elbow.position = Vector3(0.0, 0.50, 0.0)
	elbow.rotation.x = -0.7
	pivot.add_child(elbow)
	_box(elbow, Vector3(0.10, 0.42, 0.10), Vector3(0.0, 0.21, 0.0), _mat("metal"))
	var grip := Node3D.new()
	grip.name = "Grip"
	grip.position = Vector3(0.0, 0.42, 0.0)
	elbow.add_child(grip)
	_box(grip, Vector3(0.06, 0.16, 0.06), Vector3(0.0, 0.08, 0.0), _mat("metal_light"))
	_box(grip, Vector3(0.18, 0.05, 0.05), Vector3(0.0, 0.17, 0.0), _mat("accent_warm"))
	_box(grip, Vector3(0.05, 0.10, 0.05), Vector3(-0.07, 0.24, 0.0), _mat("metal_dark"))
	_box(grip, Vector3(0.05, 0.10, 0.05), Vector3(0.07, 0.24, 0.0), _mat("metal_dark"))
	_robo_arms.append(pivot)


func _prop_turret_stand(root: Node3D) -> void:
	_cylinder(root, 0.30, 0.10, Vector3(0.0, 0.13, 0.0), _mat("metal_dark"))
	_cylinder(root, 0.11, 0.34, Vector3(0.0, 0.35, 0.0), _mat("metal"))
	_box(root, Vector3(0.34, 0.24, 0.34), Vector3(0.0, 0.64, 0.0), _mat("metal_dark"))
	_box(root, Vector3(0.30, 0.03, 0.30), Vector3(0.0, 0.78, 0.0), _mat("metal"))
	_box(root, Vector3(0.10, 0.09, 0.36), Vector3(0.0, 0.66, 0.24), _mat("metal_light"))
	_box(root, Vector3(0.03, 0.05, 0.03), Vector3(-0.14, 0.70, 0.18), _mat("accent_warm"))


func _prop_tech_crate(root: Node3D) -> void:
	_box(root, Vector3(0.66, 0.78, 0.56), Vector3(0.0, 0.47, 0.0), _mat("metal_dark"))
	_box(root, Vector3(0.70, 0.06, 0.60), Vector3(0.0, 0.89, 0.0), _mat("metal"))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(root, Vector3(0.07, 0.80, 0.07),
				Vector3(0.30 * sx, 0.48, 0.25 * sz), _mat("metal_light"))
	_box(root, Vector3(0.34, 0.03, 0.16), Vector3(0.0, 0.62, 0.29), _mat("metal_light"))
	_box(root, Vector3(0.05, 0.05, 0.02), Vector3(-0.12, 0.40, 0.29), _mat("accent_green"))
	_box(root, Vector3(0.05, 0.05, 0.02), Vector3(0.12, 0.40, 0.29), _mat("accent_warm"))


# ------------------------------------------------------- подогреватели (heater)

func _build_heaters() -> void:
	var core_mat := _mat("heater_core")
	var glow_mat := _mat("heater_glow")
	for cell in _sim.initial_heaters.keys():
		var anchor := Node3D.new()
		anchor.name = "Heater_%d_%d" % [cell.x, cell.y]
		anchor.position = grid_to_world(cell.x, cell.y)
		_geometry.add_child(anchor)

		var core := Node3D.new()
		core.name = "Core"
		core.position = Vector3(0.0, HEATER_HEIGHT, 0.0)
		anchor.add_child(core)
		_crystal(core, 0.15, 0.34, core_mat)
		# Тёплое кольцо на полу под ячейкой.
		_cylinder(anchor, 0.29, 0.02, Vector3(0.0, 0.05, 0.0), glow_mat)

		anchor.visible = _sim.heaters.has(cell)
		_heaters[cell] = anchor


## Гранёная термо-ячейка: два четырёхгранных конуса навстречу друг другу.
func _crystal(parent: Node3D, radius: float, height: float, mat: Material) -> Node3D:
	var node := Node3D.new()
	node.name = "Crystal"
	node.rotation.y = PI / 4.0
	parent.add_child(node)

	var upper := CylinderMesh.new()
	upper.top_radius = 0.0
	upper.bottom_radius = radius
	upper.height = height * 0.5
	upper.radial_segments = 4
	var top := MeshInstance3D.new()
	top.mesh = upper
	top.material_override = mat
	top.position = Vector3(0.0, height * 0.25, 0.0)
	node.add_child(top)

	var lower := CylinderMesh.new()
	lower.top_radius = radius
	lower.bottom_radius = 0.0
	lower.height = height * 0.5
	lower.radial_segments = 4
	var bottom := MeshInstance3D.new()
	bottom.mesh = lower
	bottom.material_override = mat
	bottom.position = Vector3(0.0, -height * 0.25, 0.0)
	node.add_child(bottom)
	return node


func _animate_heaters(delta: float) -> void:
	for cell in _heaters.keys():
		var anchor: Node3D = _heaters[cell]
		if not is_instance_valid(anchor) or not anchor.visible:
			continue
		if anchor.get_child_count() == 0:
			continue
		var core: Node3D = anchor.get_child(0)
		core.rotate_y(HEATER_SPIN * delta)
		core.position.y = HEATER_HEIGHT + sin(_beat_time * HEATER_BOB_SPEED) * HEATER_BOB


## Манипуляторы покачиваются в такт 125 BPM.
func _animate_robo_arms() -> void:
	if _robo_arms.is_empty():
		return
	var phase := sin(TAU * fmod(_beat_time, BEAT_PERIOD) / BEAT_PERIOD)
	for pivot in _robo_arms:
		if not is_instance_valid(pivot):
			continue
		pivot.rotation.z = 0.09 * phase
		pivot.rotation.x = 0.05 * phase


# ---------------------------------------------------------- поворотные круги

func _build_rotators() -> void:
	for cell in _sim.rotators.keys():
		var dir_name: String = _sim.rotators[cell]
		var base := grid_to_world(cell.x, cell.y)
		_cylinder(_geometry, 0.36, 0.05, base + Vector3(0.0, 0.025, 0.0), _mat("rotator_disc"))

		var arrow := Node3D.new()
		arrow.name = "Arrow_%d_%d" % [cell.x, cell.y]
		arrow.position = base + Vector3(0.0, 0.06, 0.0)
		arrow.set_meta("spin", -2.4 if dir_name == "cw" else 2.4)
		_geometry.add_child(arrow)

		var arrow_mat := _mat("neon")
		_box(arrow, Vector3(0.34, 0.035, 0.09), Vector3(0.10, 0.0, 0.0), arrow_mat)
		var head := _box(arrow, Vector3(0.14, 0.035, 0.14), Vector3(0.30, 0.0, 0.0), arrow_mat)
		head.rotation.y = PI / 4.0
		_rotator_arrows.append(arrow)


# --------------------------------------------------------------- предпросмотр

func _path_points(res: GridSimulator.MoveResult) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for cells in res.path:
		var typed: Array = cells
		out.append(cells_midpoint(typed))
	if out.is_empty() and res.end_cells.size() == 2:
		out.append(cells_midpoint(res.end_cells))
	return out


func _draw_dashed(a: Vector3, b: Vector3, mat: Material) -> void:
	const DASH := 0.17
	const GAP := 0.13
	var delta := b - a
	var dist := delta.length()
	if dist < 0.001:
		return
	var dir := delta / dist
	var t := 0.0
	while t < dist:
		var seg := minf(DASH, dist - t)
		var mid := a + dir * (t + seg * 0.5) + Vector3(0.0, 0.05, 0.0)
		var node := _box(_preview_root, Vector3(0.09, 0.02, seg), mid, mat)
		node.rotation.y = atan2(dir.x, dir.z)
		t += DASH + GAP


func _is_defeat(outcome: int) -> bool:
	return outcome == GridSimulator.MoveOutcome.DEFEAT_VOID \
		or outcome == GridSimulator.MoveOutcome.DEFEAT_LASER \
		or outcome == GridSimulator.MoveOutcome.DEFEAT_FROZEN


# --------------------------------------------------------------------- камера

## Габариты всей сгенерированной геометрии (пол, стены, колонны, гипсокартон).
func _rebuild_aabb() -> void:
	_aabb_valid = false
	_aabb = AABB()
	for child in _geometry.get_children():
		_walk_aabb(child, child.transform)


func _walk_aabb(node: Node, xform: Transform3D) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			_merge_aabb(xform * mi.get_aabb())
	for child in node.get_children():
		_walk_aabb(child, xform * child.transform)


func _merge_aabb(box: AABB) -> void:
	if not _aabb_valid:
		_aabb = box
		_aabb_valid = true
	else:
		_aabb = _aabb.merge(box)


func _fallback_aabb() -> AABB:
	var half_x := 3.4
	var half_z := 3.4
	if _sim != null:
		half_x = float(_sim.width) * 0.5 + 0.4
		half_z = float(_sim.height) * 0.5 + 0.4
	var c := board_center()
	return AABB(c - Vector3(half_x, 0.6, half_z), Vector3(half_x * 2.0, 2.2, half_z * 2.0))


## Ортокамера подгоняется под фактический габарит комнаты: содержимое занимает
## FIT_MARGIN кадра по ограничивающей оси и центрируется. При переключении по C
## изометрия расширяет проекцию, поэтому камера отъезжает сама.
func _update_camera() -> void:
	if _camera == null:
		return
	var yaw_rad := deg_to_rad(CAMERA_ISO_YAW if _iso else 0.0)
	var cam_basis := Basis.from_euler(Vector3(deg_to_rad(CAMERA_PITCH), yaw_rad, 0.0))
	var right := cam_basis.x
	var up := cam_basis.y
	var forward := -cam_basis.z

	var box := _aabb if _aabb_valid else _fallback_aabb()
	var origin := box.get_center()
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for i in range(8):
		var corner := box.get_endpoint(i) - origin
		var px := corner.dot(right)
		var py := corner.dot(up)
		min_x = minf(min_x, px)
		max_x = maxf(max_x, px)
		min_y = minf(min_y, py)
		max_y = maxf(max_y, py)
	var half_w := maxf(absf(min_x), absf(max_x))
	var half_h := maxf(absf(min_y), absf(max_y))

	var view := get_viewport().get_visible_rect().size
	var aspect := 16.0 / 9.0
	if view.x > 0.0 and view.y > 0.0:
		aspect = view.x / view.y
	var fit := maxf(2.0 * half_h / FIT_MARGIN, 2.0 * half_w / (maxf(aspect, 0.1) * FIT_MARGIN))
	fit = maxf(fit, 2.0)

	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = fit
	_camera.near = 0.05
	_camera.far = 200.0
	_camera.rotation_degrees = Vector3(CAMERA_PITCH, rad_to_deg(yaw_rad), 0.0)

	var target := origin + right * ((min_x + max_x) * 0.5) + up * ((min_y + max_y) * 0.5)
	_cam_right = right
	_cam_up = up
	_cam_yaw_deg = rad_to_deg(yaw_rad)
	_cam_base = target - forward * CAMERA_DISTANCE
	_apply_pose()


# ------------------------------------------------------------------- меши

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	parent.add_child(node)
	return node


func _cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	parent.add_child(node)
	return node
