extends Node3D

## Витрина CC0-эффектов cs5475/free-retro-3d-effects (AnimatedSprite3D, 32px = 1 unit).
## Стрелки / A-D или 1..6 — переключение, Esc — выход.
## Запуск: <godot> --path . res://scenes/debug/demo_retro_fx.tscn

const SCENES: Array[Dictionary] = [
	{"title": "Взрыв (N64, linear)", "path": "res://free-retro-3d-effects/explosion/explosion-n64.tscn"},
	{"title": "Взрыв (PS1, nearest 1-bit)", "path": "res://free-retro-3d-effects/explosion/explosion-ps1.tscn"},
	{"title": "Пламя (N64, loop)", "path": "res://free-retro-3d-effects/flame/flame-n64.tscn"},
	{"title": "Пламя (PS1, loop)", "path": "res://free-retro-3d-effects/flame/flame-ps1.tscn"},
	{"title": "Дым (N64, loop)", "path": "res://free-retro-3d-effects/smoke/smoke-n64.tscn"},
	{"title": "Дым (PS1, loop)", "path": "res://free-retro-3d-effects/smoke/smoke-ps1.tscn"},
]

var _index := 0
var _current: AnimatedSprite3D = null
var _label: Label = null
var _replay: Timer = null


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

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.5
	cam.position = Vector3(0.0, 3.7, 4.0)
	cam.rotation_degrees = Vector3(-45.0, 0.0, 0.0)
	add_child(cam)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(10.0, 10.0)
	floor_mesh.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("#B4BAC5")
	floor_mesh.material_override = floor_mat
	add_child(floor_mesh)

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

	# Одноразовый взрыв перезапускаем каждые 1.6 с, чтобы было видно.
	_replay = Timer.new()
	_replay.wait_time = 1.6
	_replay.autostart = true
	_replay.timeout.connect(_on_replay)
	add_child(_replay)

	_show(0)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	if key.keycode == KEY_ESCAPE:
		get_tree().quit(0)
	elif key.keycode == KEY_LEFT or key.keycode == KEY_A:
		_show(posmod(_index - 1, SCENES.size()))
	elif key.keycode == KEY_RIGHT or key.keycode == KEY_D:
		_show(posmod(_index + 1, SCENES.size()))
	elif key.keycode >= KEY_1 and key.keycode <= KEY_6:
		_show(key.keycode - KEY_1)


func _on_replay() -> void:
	if _current == null or not is_instance_valid(_current) or _current.sprite_frames == null:
		return
	if not _current.sprite_frames.get_animation_loop("default"):
		_current.play("default")


func _show(index: int) -> void:
	_index = index
	if _current != null and is_instance_valid(_current):
		_current.queue_free()
		_current = null
	var entry: Dictionary = SCENES[index]
	_label.text = "[%d/%d] %s   (стрелки/A-D, 1-6, Esc — выход)" % [
		index + 1, SCENES.size(), str(entry["title"])]
	var packed := load(str(entry["path"])) as PackedScene
	if packed == null:
		_label.text = "Не удалось загрузить: " + str(entry["path"])
		return
	_current = packed.instantiate() as AnimatedSprite3D
	add_child(_current)
	if _current != null:
		_current.pixel_size = 0.0625
		if _current.sprite_frames != null and not _current.sprite_frames.get_animation_loop("default"):
			_current.play("default")
