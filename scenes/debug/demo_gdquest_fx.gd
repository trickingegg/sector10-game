extends Node

## Витрина 3D-эффектов GDQuest godot-4-VFX-assets (код MIT, арт CC-BY-NC-SA).
## Стрелки / A-D или 1..3 — переключение, Esc — выход.
## Запуск: <godot> --path . res://scenes/debug/demo_gdquest_fx.tscn

const SCENES: Array[Dictionary] = [
	{"title": "Пламя (3d_flame, шейдер SDF)", "path": "res://effects/3d_flame/preview/flame_preview.tscn"},
	{"title": "Голограмма (3d_hologram, visual shader)", "path": "res://effects/3d_hologram/preview/hologram_preview.tscn"},
	{"title": "Дымовой взрыв (3d_smoke_explosion)", "path": "res://effects/3d_smoke_explosion/preview/smoke_explosion_preview.tscn"},
]

var _index := 0
var _current: Node = null
var _label: Label = null


func _ready() -> void:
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
	elif key.keycode >= KEY_1 and key.keycode <= KEY_3:
		_show(key.keycode - KEY_1)


func _show(index: int) -> void:
	_index = index
	if _current != null and is_instance_valid(_current):
		_current.queue_free()
		_current = null
	var entry: Dictionary = SCENES[index]
	_label.text = "[%d/%d] %s   (стрелки/A-D, 1-3, Esc — выход)" % [
		index + 1, SCENES.size(), str(entry["title"])]
	var packed := load(str(entry["path"])) as PackedScene
	if packed == null:
		_label.text = "Не удалось загрузить: " + str(entry["path"])
		return
	_current = packed.instantiate()
	add_child(_current)
