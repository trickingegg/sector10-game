class_name Platform3D
extends Node3D

## 3D-платформа доски 2x1 с чиби-курьером.
##
## АРХИТЕКТУРА: скрипт не знает правил игры. Он получает GridSimulator.MoveResult
## и проигрывает то, что посчитало ядро: путь по res.path, затем поворот вокруг
## res.rotator_pivot, либо тряску при res.rotation_jammed.

const BODY_SIZE := Vector3(2.0, 0.18, 1.0)
const COURIER_TEXTURE_PATH := "res://assets/art/courier_chibi.png"
## Художественная текстура верхней панели платформы (пропорции 2:1).
const PLATFORM_TEXTURE_PATH := "res://assets/platform.png"

const COLOR_BODY := Color("#2A2F3A")
const COLOR_BODY_EDGE := Color("#12161D")
const COLOR_NEON := Color("#00E5FF")
const COLOR_COURIER := Color("#FF2E43")
const COLOR_VISOR := Color("#00E5FF")

const COIL_OFFSET := 1.06
const COIL_RADIUS := 0.17
const COIL_HEIGHT := 0.12

const COURIER_BASE_Y := 0.52
const CROSS_BASE_ENERGY := 2.4

## Имя направления -> MeshInstance3D катушки
var _coils: Dictionary = {}
var _tweens: Array[Tween] = []
var _courier: Sprite3D = null
var _shake_base := Vector3.ZERO
var _sparks: CPUParticles3D = null
var _spark_flash: MeshInstance3D = null
var _flash_mat: StandardMaterial3D = null
var _flash_pos := Vector3.ZERO
var _cross_mat: StandardMaterial3D = null


func _ready() -> void:
	_build_body()
	_build_coils()
	_build_courier()
	_build_sparks()


func _process(_delta: float) -> void:
	# Общие ритм-часы: курьер пружинит, неоновое поле платформы пульсирует.
	var pulse := RhythmSync.beat_pulse()
	if _courier != null and is_instance_valid(_courier):
		_courier.position.y = COURIER_BASE_Y + pulse * 0.06
		_courier.rotation_degrees.z = sin(TAU * RhythmSync.beat_phase()) * 2.5
	if _cross_mat != null:
		_cross_mat.emission_energy_multiplier = CROSS_BASE_ENERGY * (1.0 + 0.35 * pulse)


# ---------------------------------------------------------------- публичный API

## Мгновенно поставить платформу на клетки (без анимации).
func set_cells(cells: Array) -> void:
	kill_anims()
	position = midpoint(cells)
	rotation.y = yaw_for(cells)
	reset_coils()


## Полная анимация хода. on_finished вызовется только если Tween дожил до конца:
## kill_anims() обрывает анимацию и колбэк не срабатывает.
func play_move(res: GridSimulator.MoveResult, duration: float, on_finished: Callable) -> void:
	kill_anims()
	var tween := _new_tween()
	_append_translation(tween, res, duration)
	if res.rotated:
		_append_rotation(tween, res, duration)
	if res.rotation_jammed:
		_append_shake(tween, 0.18)
	tween.tween_callback(func() -> void: on_finished.call())


## Короткая тряска на месте (например, при заклинившем повороте).
func shake(duration: float = 0.18) -> void:
	kill_anims()
	var tween := _new_tween()
	_append_shake(tween, duration)


## Вылет в портал: сдвиг наружу и затухание.
func play_portal_exit(dir: Vector2i, on_finished: Callable) -> void:
	kill_anims()
	var tween := _new_tween()
	var target := position + dir_vector(dir) * 2.4
	tween.set_parallel(true)
	tween.tween_property(self, "position", target, 0.45) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(self, "scale", Vector3(0.1, 0.1, 0.1), 0.45) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void: on_finished.call())


## Подсветить катушку со стороны активного рывка.
func highlight_coil(dir: Vector2i) -> void:
	var key := _coil_key_toward(dir, 1.0)
	for coil_key in _coils.keys():
		var mat := (_coils[coil_key] as MeshInstance3D).material_override as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = 7.0 if coil_key == key else 0.5


func reset_coils() -> void:
	highlight_coil(Vector2i.ZERO)


## Неоново-голубые искры выхлопа: бьют из задней катушки назад, пока платформа
## ускоряется вперёд.
func spark(dir: Vector2i) -> void:
	if _sparks == null or not is_instance_valid(_sparks):
		return
	var key := _coil_key_toward(dir, -1.0)
	if key == "" or not _coils.has(key):
		return
	var coil := _coils[key] as MeshInstance3D
	if coil != null:
		_sparks.position = coil.position + Vector3(0.0, 0.06, 0.0)
		_flash_pos = coil.position + Vector3(0.0, 0.07, 0.0)
		if _spark_flash != null and is_instance_valid(_spark_flash):
			_spark_flash.position = _flash_pos
	# Частицы живут в локальных осях платформы, а платформа поворачивается на yaw.
	_sparks.direction = _rotate_xz(-dir_vector(dir), -rotation.y)
	# one_shot + emitting=false не перезапускается одним restart(): взводим вручную.
	_sparks.emitting = false
	_sparks.restart()
	_sparks.emitting = true
	_flash_coil()


## Убивает все активные Tween. Обязательно перед undo()/restart(), иначе
## доигрывающая анимация перезапишет восстановленную позицию платформы.
func kill_anims() -> void:
	for tween in _tweens:
		if tween != null and tween.is_valid():
			tween.kill()
	_tweens.clear()
	if _flash_mat != null:
		_flash_mat.albedo_color = Color(COLOR_NEON.r, COLOR_NEON.g, COLOR_NEON.b, 0.0)


func midpoint(cells: Array) -> Vector3:
	if cells.is_empty():
		return Vector3.ZERO
	var sum := Vector3.ZERO
	for cell in cells:
		sum += Vector3(float(cell.x), 0.0, float(cell.y))
	return sum / float(cells.size())


func yaw_for(cells: Array) -> float:
	if cells.size() < 2:
		return 0.0
	var delta: Vector2i = cells[1] - cells[0]
	return PI / 2.0 if delta.x == 0 else 0.0


func dir_vector(dir: Vector2i) -> Vector3:
	return Vector3(float(dir.x), 0.0, float(dir.y))


# ------------------------------------------------------------------ анимации

func _new_tween() -> Tween:
	var tween := create_tween()
	_tweens.append(tween)
	return tween


func _append_translation(tween: Tween, res: GridSimulator.MoveResult, duration: float) -> void:
	var points := _path_midpoints(res.path)
	if points.is_empty():
		# Ход без сдвига: слом стены или нажатие кнопки — короткий кивок.
		var base := position
		tween.tween_property(self, "position", base + dir_vector(res.dir) * 0.09, duration * 0.35) \
			.set_ease(Tween.EASE_OUT)
		tween.tween_property(self, "position", base, duration * 0.55).set_ease(Tween.EASE_IN)
		return
	var step_time := maxf(duration / float(points.size()), 0.03)
	for point in points:
		tween.tween_property(self, "position", point, step_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _append_rotation(tween: Tween, res: GridSimulator.MoveResult, duration: float) -> void:
	var pivot := Vector3(float(res.rotator_pivot.x), 0.0, float(res.rotator_pivot.y))
	var angle := -PI / 2.0 if res.rotator_dir == "cw" else PI / 2.0
	# Ядро кладёт в path позицию ДО поворота — берём её как стартовую.
	var last_cells: Array = res.path.back() if not res.path.is_empty() else res.start_cells
	var start := midpoint(last_cells)
	var base_yaw := yaw_for(last_cells)
	var offset := start - pivot
	tween.tween_method(_apply_rotation.bind(pivot, offset, angle, base_yaw), 0.0, 1.0, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _append_shake(tween: Tween, duration: float) -> void:
	tween.tween_callback(_capture_shake_base)
	tween.tween_method(_apply_shake, 0.0, 1.0, duration)
	tween.tween_callback(_reset_shake)


func _apply_rotation(t: float, pivot: Vector3, offset: Vector3, angle: float, base_yaw: float) -> void:
	position = pivot + _rotate_xz(offset, angle * t)
	rotation.y = base_yaw + angle * t


func _capture_shake_base() -> void:
	_shake_base = position


func _apply_shake(t: float) -> void:
	var amp := 0.07 * (1.0 - t)
	position = _shake_base + Vector3(sin(t * 52.0) * amp, 0.0, cos(t * 38.0) * amp)


func _reset_shake() -> void:
	position = _shake_base


## Поворот вектора вокруг оси Y: cw = -PI/2, ccw = +PI/2.
func _rotate_xz(v: Vector3, angle: float) -> Vector3:
	var c := cos(angle)
	var s := sin(angle)
	return Vector3(v.x * c + v.z * s, 0.0, -v.x * s + v.z * c)


func _path_midpoints(path: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for cells in path:
		out.append(midpoint(cells))
	return out


## Ключ катушки, самой выдвинутой в мировом направлении dir. sign = -1 даёт
## противоположную (заднюю) катушку. Учитывает yaw: у вертикальной платформы
## передняя грань — это та же катушка, что и «правая» в локальных осях.
func _coil_key_toward(dir: Vector2i, sign: float) -> String:
	if dir == Vector2i.ZERO:
		return ""
	var want := dir_vector(dir) * sign
	var best := ""
	var best_dot := -INF
	for coil_key in _coils.keys():
		var coil := _coils[coil_key] as MeshInstance3D
		if coil == null:
			continue
		var offset := _rotate_xz(coil.position, rotation.y)
		offset.y = 0.0
		var dot := offset.normalized().dot(want)
		if best.is_empty() or dot > best_dot:
			best_dot = dot
			best = String(coil_key)
	return best


# ----------------------------------------------------------------------- меши

func _build_body() -> void:
	var body := MeshInstance3D.new()
	body.name = "Body"
	var mesh := BoxMesh.new()
	mesh.size = BODY_SIZE
	body.mesh = mesh
	body.position = Vector3(0.0, 0.09, 0.0)
	body.material_override = _solid(COLOR_BODY, 0.55, 0.2)
	add_child(body)

	# Верхняя панель с артом (если PNG лежит в assets/, подхватывается сам).
	var top_tex := _platform_texture()
	if top_tex != null:
		var top := MeshInstance3D.new()
		top.name = "TopPanel"
		var plane := PlaneMesh.new()
		plane.size = Vector2(BODY_SIZE.x, BODY_SIZE.z)
		top.mesh = plane
		top.position = Vector3(0.0, BODY_SIZE.y + 0.002, 0.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = top_tex
		# Металлик гасит альбедо под слабым ambient сцены — арт темнел бы.
		mat.metallic = 0.0
		mat.roughness = 0.75
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		top.material_override = mat
		add_child(top)

	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	var rim_mesh := BoxMesh.new()
	rim_mesh.size = Vector3(BODY_SIZE.x + 0.06, 0.05, BODY_SIZE.z + 0.06)
	rim.mesh = rim_mesh
	rim.position = Vector3(0.0, 0.015, 0.0)
	rim.material_override = _solid(COLOR_BODY_EDGE, 0.9, 0.0)
	add_child(rim)

	# Арт уже содержит центральный крест-кнопку: неоновые полосы поверх него
	# не рисуем, иначе они перекрывают рисунок.
	if top_tex != null:
		return

	var cross_mat := _neon(COLOR_NEON, CROSS_BASE_ENERGY)
	_cross_mat = cross_mat
	var along_x := MeshInstance3D.new()
	along_x.name = "CrossX"
	var mx := BoxMesh.new()
	mx.size = Vector3(1.2, 0.04, 0.07)
	along_x.mesh = mx
	along_x.position = Vector3(0.0, 0.19, 0.0)
	along_x.material_override = cross_mat
	add_child(along_x)

	var along_z := MeshInstance3D.new()
	along_z.name = "CrossZ"
	var mz := BoxMesh.new()
	mz.size = Vector3(0.07, 0.04, 0.62)
	along_z.mesh = mz
	along_z.position = Vector3(0.0, 0.19, 0.0)
	along_z.material_override = cross_mat
	add_child(along_z)


func _build_coils() -> void:
	var layout := {
		"left": Vector3(-COIL_OFFSET, 0.0, 0.0),
		"right": Vector3(COIL_OFFSET, 0.0, 0.0),
		"up": Vector3(0.0, 0.0, -COIL_OFFSET * 0.5),
		"down": Vector3(0.0, 0.0, COIL_OFFSET * 0.5),
	}
	for coil_key in layout.keys():
		var coil := MeshInstance3D.new()
		coil.name = "Coil_%s" % coil_key
		var mesh := CylinderMesh.new()
		mesh.top_radius = COIL_RADIUS
		mesh.bottom_radius = COIL_RADIUS
		mesh.height = COIL_HEIGHT
		mesh.radial_segments = 18
		coil.mesh = mesh
		var offset: Vector3 = layout[coil_key]
		coil.position = offset + Vector3(0.0, 0.09, 0.0)
		coil.material_override = _neon(COLOR_NEON, 0.5)
		add_child(coil)
		_coils[coil_key] = coil


func _build_courier() -> void:
	_courier = Sprite3D.new()
	_courier.name = "Courier"
	# Y-billboard: спрайт вращается только вокруг Y и не заваливается назад
	# при наклоне камеры ~53 градуса и при переключении угла по C.
	_courier.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_courier.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_courier.pixel_size = 0.0078
	_courier.position = Vector3(0.0, 0.52, 0.0)
	_courier.texture = _courier_texture()
	add_child(_courier)


func _build_sparks() -> void:
	_sparks = CPUParticles3D.new()
	_sparks.name = "Sparks"
	_sparks.emitting = false
	_sparks.one_shot = true
	_sparks.amount = 34
	_sparks.lifetime = 0.55
	_sparks.explosiveness = 0.90
	_sparks.direction = Vector3(1.0, 0.0, 0.0)
	_sparks.spread = 42.0
	_sparks.initial_velocity_min = 2.2
	_sparks.initial_velocity_max = 5.2
	_sparks.gravity = Vector3(0.0, -7.0, 0.0)
	# Ортокадр ~128 px на клетку: частица должна быть 12-30 px, иначе её не видно.
	_sparks.scale_amount_min = 0.75
	_sparks.scale_amount_max = 1.75
	_sparks.color = COLOR_NEON
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	_sparks.mesh = quad
	_sparks.material_override = _spark_material()
	_sparks.position = Vector3(0.0, 0.15, 0.0)
	add_child(_sparks)

	# Яркая вспышка на катушке в момент рывка — страховка читаемости эффекта.
	_flash_mat = _neon(COLOR_NEON, 6.0)
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_flash_mat.albedo_color = Color(COLOR_NEON.r, COLOR_NEON.g, COLOR_NEON.b, 0.0)
	var flash_quad := QuadMesh.new()
	flash_quad.size = Vector2(0.46, 0.46)
	_spark_flash = MeshInstance3D.new()
	_spark_flash.name = "SparkFlash"
	_spark_flash.mesh = flash_quad
	_spark_flash.material_override = _flash_mat
	_spark_flash.visible = true
	_spark_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_spark_flash)


## Короткая вспышка на активной катушке: раздувается и гаснет за 0.16 сек.
func _flash_coil() -> void:
	if _spark_flash == null or not is_instance_valid(_spark_flash):
		return
	if _flash_mat != null:
		_flash_mat.albedo_color = Color(COLOR_NEON.r, COLOR_NEON.g, COLOR_NEON.b, 0.85)
	_spark_flash.position = _flash_pos
	_spark_flash.scale = Vector3.ONE * 0.45
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_spark_flash, "scale", Vector3.ONE * 1.6, 0.16) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _flash_mat != null:
		tween.tween_property(_flash_mat, "albedo_color",
			Color(COLOR_NEON.r, COLOR_NEON.g, COLOR_NEON.b, 0.0), 0.16)
	_tweens.append(tween)


## Текстура верхней панели: PNG из assets/platform.png, если он есть.
func _platform_texture() -> Texture2D:
	if not ResourceLoader.exists(PLATFORM_TEXTURE_PATH):
		return null
	var res = load(PLATFORM_TEXTURE_PATH)
	return res if res is Texture2D else null


## Пользователь может просто положить PNG в assets/art — код подхватит сам.
func _courier_texture() -> Texture2D:
	if ResourceLoader.exists(COURIER_TEXTURE_PATH):
		var res := load(COURIER_TEXTURE_PATH)
		if res is Texture2D:
			return res
	return _make_placeholder_texture()


func _make_placeholder_texture() -> ImageTexture:
	var size := 64
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	# Силуэт курьера: капюшон, корпус, ноги.
	img.fill_rect(Rect2i(22, 6, 20, 8), COLOR_COURIER)      # капюшон
	img.fill_rect(Rect2i(20, 12, 24, 16), COLOR_COURIER)    # голова/плечи
	img.fill_rect(Rect2i(16, 26, 32, 24), COLOR_COURIER)    # корпус
	img.fill_rect(Rect2i(20, 50, 8, 12), COLOR_COURIER)     # левая нога
	img.fill_rect(Rect2i(36, 50, 8, 12), COLOR_COURIER)     # правая нога
	img.fill_rect(Rect2i(24, 18, 16, 5), COLOR_VISOR)       # визор
	img.fill_rect(Rect2i(28, 31, 8, 6), COLOR_VISOR)        # пряжка/лампа на груди
	img.fill_rect(Rect2i(30, 39, 4, 8), Color("#1B2029"))   # тёмный шов
	return ImageTexture.create_from_image(img)


func _solid(albedo: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = metallic
	return m


func _neon(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 1.0
	return m


func _spark_material() -> StandardMaterial3D:
	var m := _neon(COLOR_NEON, 4.0)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Аддитивное смешивание + Glow даёт яркий неоновый след искры.
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	# Билборд: искра всегда смотрит в камеру и не вырождается под углом 53°.
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(COLOR_NEON.r, COLOR_NEON.g, COLOR_NEON.b, 1.0)
	return m
