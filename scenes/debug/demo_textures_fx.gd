extends Node3D

## Витрина текстур частиц RPicster/Godot-particle-and-vfx-textures (CC0)
## на CPUParticles3D в 3D-сцене с ортокамерой 53°.
## Стрелки / A-D или 1..6 — переключение, Esc — выход.
## Запуск: <godot> --path . res://scenes/debug/demo_textures_fx.tscn

const PRESETS: Array[Dictionary] = [
	{"title": "Искры (effect_1, additive)", "tex": "alpha/effect_1.png", "mode": "sparks"},
	{"title": "Глоу-вспышка (spotlight_4, additive)", "tex": "alpha/spotlight_4.png", "mode": "burst"},
	{"title": "Сфера огня (effect_2, additive)", "tex": "alpha/effect_2.png", "mode": "sphere"},
	{"title": "Звёзды (spotlight_6, additive)", "tex": "alpha/spotlight_6.png", "mode": "stars"},
	{"title": "Вихрь (effect_4, additive)", "tex": "alpha/effect_4.png", "mode": "vortex"},
	{"title": "Вспышка-звезда (spotlight_7, additive)", "tex": "alpha/spotlight_7.png", "mode": "flash"},
]

const TEX_DIR := "res://assets/vfx_textures/"

var _index := 0
var _emitters: Array[Node3D] = []
var _label: Label = null
var _time := 0.0


func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#05070F")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#2A3348")
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)

	# Ортокамера 53° нацелена на центр поля: раньше камера смотрела на z≈4.5,
	# из-за чего частицы в начале координат уезжали вверх кадра.
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 5.5
	var pitch := deg_to_rad(53.0)
	var dist := 15.0
	var target := Vector3(0.0, 1.0, 0.0)
	cam.position = target + Vector3(0.0, dist * sin(pitch), dist * cos(pitch))
	add_child(cam)
	cam.look_at(target, Vector3.UP)

	# Поле 6x6 как у нашей доски: светлый пол #B4BAC5 в центре, вокруг тёмный фон.
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(6.0, 6.0)
	floor_mesh.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("#B4BAC5")
	floor_mesh.material_override = floor_mat
	add_child(floor_mesh)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, -35.0, 0.0)
	add_child(light)

	_label = Label.new()
	_label.position = Vector2(24, 20)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color("#FFAA00"))
	_label.add_theme_color_override("font_outline_color", Color("#05070F"))
	_label.add_theme_constant_override("outline_size", 6)
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	layer.add_child(_label)
	_show(0)


func _process(delta: float) -> void:
	_time += delta
	for node in _emitters:
		if node is MeshInstance3D and node.has_meta("spin"):
			node.rotate_y(float(node.get_meta("spin")) * delta)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	if key.keycode == KEY_ESCAPE:
		get_tree().quit(0)
	elif key.keycode == KEY_LEFT or key.keycode == KEY_A:
		_show(posmod(_index - 1, PRESETS.size()))
	elif key.keycode == KEY_RIGHT or key.keycode == KEY_D:
		_show(posmod(_index + 1, PRESETS.size()))
	elif key.keycode >= KEY_1 and key.keycode <= KEY_6:
		_show(key.keycode - KEY_1)


func _show(index: int) -> void:
	_index = index
	for node in _emitters:
		if is_instance_valid(node):
			node.queue_free()
	_emitters.clear()
	var preset: Dictionary = PRESETS[index]
	_label.text = "[%d/%d] %s   (стрелки/A-D, 1-6, Esc — выход)" % [
		index + 1, PRESETS.size(), str(preset["title"])]
	var tex_path := TEX_DIR + str(preset["tex"])
	if not ResourceLoader.exists(tex_path):
		_label.text = "Нет текстуры: " + tex_path
		return
	var tex := load(tex_path) as Texture2D
	match str(preset["mode"]):
		"sparks": _make_sparks(tex)
		"burst": _make_burst(tex)
		"sphere": _make_sphere(tex)
		"stars": _make_stars(tex)
		"vortex": _make_vortex(tex)
		"flash": _make_flash(tex)


func _particles(tex: Texture2D, additive: bool, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = false
	p.emitting = true
	p.amount = 48
	p.lifetime = 1.4
	p.explosiveness = 0.8
	p.randomness = 0.6
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 180.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0.0, -2.0, 0.0)
	p.color = Color.WHITE
	p.mesh = _quad(size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	p.material_override = mat
	add_child(p)
	_emitters.append(p)
	return p


func _quad(size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	return q


func _make_sparks(tex: Texture2D) -> void:
	var p := _particles(tex, true, 0.55)
	p.amount = 56
	p.lifetime = 1.0
	p.spread = 180.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0.0, -1.0, 0.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.2
	p.position = Vector3(0.0, 0.9, 0.0)
	p.color = Color("#00E5FF")


func _make_burst(tex: Texture2D) -> void:
	var p := _particles(tex, true, 1.3)
	p.amount = 10
	p.lifetime = 0.9
	p.explosiveness = 1.0
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.6
	p.gravity = Vector3.ZERO
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.position = Vector3(0.0, 1.0, 0.0)
	p.color = Color("#FFAA00")


func _make_sphere(tex: Texture2D) -> void:
	var p := _particles(tex, true, 1.9)
	p.amount = 14
	p.lifetime = 1.6
	p.explosiveness = 0.4
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.8
	p.gravity = Vector3(0.0, -0.4, 0.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.8
	p.position = Vector3(0.0, 1.3, 0.0)
	p.color = Color("#FF2E43")


func _make_stars(tex: Texture2D) -> void:
	var p := _particles(tex, true, 0.7)
	p.amount = 44
	p.lifetime = 2.2
	p.explosiveness = 0.3
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 1.0
	p.gravity = Vector3(0.0, 0.1, 0.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.6
	p.position = Vector3(0.0, 1.2, 0.0)
	p.color = Color("#FFF3C4")


func _make_vortex(tex: Texture2D) -> void:
	var p := _particles(tex, true, 1.5)
	p.amount = 10
	p.lifetime = 2.4
	p.explosiveness = 0.2
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.4
	p.gravity = Vector3.ZERO
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.0
	p.position = Vector3(0.0, 1.2, 0.0)
	p.color = Color("#B36BFF")


func _make_flash(tex: Texture2D) -> void:
	var p := _particles(tex, true, 1.6)
	p.amount = 8
	p.lifetime = 0.6
	p.explosiveness = 1.0
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.3
	p.gravity = Vector3.ZERO
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.0
	p.position = Vector3(0.0, 1.1, 0.0)
	p.color = Color("#00E5FF")
