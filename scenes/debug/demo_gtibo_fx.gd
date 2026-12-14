extends Node

## Витрина 3D-эффектов gtibo/VFX-sketchbook (MIT).
## Показывает оригинальные preview-сцены по очереди: стрелки / 1..8, Esc — выход.
## Запуск: <godot> --path . res://scenes/debug/demo_gtibo_fx.tscn

const SCENES: Array[Dictionary] = [
	{"title": "Портал (два портала, вид сквозь)", "path": "res://effects/portal/portal_preview.tscn"},
	{"title": "Воронка-портал (Hole)", "path": "res://effects/tornado_portal/portal_preview.tscn"},
	{"title": "Силовое поле (ForceField)", "path": "res://effects/force_field/force_field_preview.tscn"},
	{"title": "Огненный шар", "path": "res://effects/fireball/fireball_preview.tscn"},
	{"title": "Земляной удар (EarthAttack)", "path": "res://effects/earth_attack/earth_attack_preview.tscn"},
	{"title": "Тыквенный взрыв (HalloweenExplosion)", "path": "res://effects/halloween_explosion/halloween_explosion_preview.tscn"},
	{"title": "Фейерверки", "path": "res://effects/fireworks/fireworks_preview.tscn"},
	{"title": "Водяная рука", "path": "res://effects/water_hand/water_hand_preview.tscn"},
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
		_step(-1)
	elif key.keycode == KEY_RIGHT or key.keycode == KEY_D:
		_step(1)
	elif key.keycode >= KEY_1 and key.keycode <= KEY_8:
		_show(key.keycode - KEY_1)


func _step(delta: int) -> void:
	_show(posmod(_index + delta, SCENES.size()))


func _show(index: int) -> void:
	_index = index
	if _current != null and is_instance_valid(_current):
		_current.queue_free()
		_current = null
	var entry: Dictionary = SCENES[index]
	_label.text = "[%d/%d] %s   (стрелки/A-D, 1-8, Esc — выход)" % [
		index + 1, SCENES.size(), str(entry["title"])]
	var packed := load(str(entry["path"])) as PackedScene
	if packed == null:
		_label.text = "Не удалось загрузить: " + str(entry["path"])
		return
	_current = packed.instantiate()
	add_child(_current)
