extends Node

## Headless-проверка pixelfx-спрайтов: JSON-метаданные, нарезка кадров,
## 3D-спрайт портала/удара и 2D-оверлей перехода.
## Запуск: <godot> --headless --path . res://scenes/debug/test_pixel_fx.tscn

const FX_NAMES: Array[String] = [
	"teleporter-pad", "pixel-dissolve", "freeze",
	"confetti", "collect-burst", "hit-spark",
]

var _checks := 0
var _failures := 0


func _ready() -> void:
	print("=== Sector-10: pixelfx-спрайты ===")
	_check_info()
	_check_sprites()
	await _check_overlay()
	print("---")
	if _failures == 0:
		print("ИТОГ: %d проверок пройдено" % _checks)
	else:
		printerr("ИТОГ: %d из %d проверок провалено" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _check_info() -> void:
	for fx_name in FX_NAMES:
		var data := PixelFx.info(fx_name)
		_check("%s: метаданные прочитаны" % fx_name, not data.is_empty())
		if data.is_empty():
			continue
		_check("%s: кадров > 0" % fx_name, int(data["frames"]) > 0)
		_check("%s: колонок > 0" % fx_name, int(data["columns"]) > 0)
		_check("%s: fps > 0" % fx_name, float(data["fps"]) > 0.0)
		var sf := PixelFx.frames(fx_name)
		_check("%s: SpriteFrames собраны" % fx_name, sf != null)
		if sf == null:
			continue
		_check("%s: анимация fx есть" % fx_name, sf.has_animation(PixelFx.ANIM))
		_check("%s: число кадров совпадает" % fx_name,
			sf.get_frame_count(PixelFx.ANIM) == int(data["frames"]))
		var first := sf.get_frame_texture(PixelFx.ANIM, 0) as AtlasTexture
		_check("%s: кадр 0 — AtlasTexture" % fx_name, first != null)
		if first != null:
			var fs: Vector2 = data["frame_size"]
			_check("%s: регион кадра 0 в размер кадра" % fx_name,
				first.region.size.is_equal_approx(fs))
	_check("pixel-dissolve: loop = false", not bool(PixelFx.info("pixel-dissolve")["loop"]))
	_check("teleporter-pad: loop = true", bool(PixelFx.info("teleporter-pad")["loop"]))
	_check("freeze: 176x128", PixelFx.info("freeze")["frame_size"] == Vector2(176, 128))


func _check_sprites() -> void:
	var sprite3d := PixelFx.make_sprite_3d("teleporter-pad", 0.011)
	_check("3D-спрайт портала создан", sprite3d != null)
	if sprite3d != null:
		_check("3D-спрайт: билборд по Y",
			sprite3d.billboard == BaseMaterial3D.BILLBOARD_FIXED_Y)
		_check("3D-спрайт: nearest-фильтр",
			sprite3d.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST)
		# centered=false: начало кадра — левый нижний угол, Y вверх.
		_check("3D-спрайт: pivot вниз-центр",
			sprite3d.offset == Vector2(-48.0, -(104.0 - 92.0)))
		sprite3d.free()
	_check("неизвестный эффект -> null", PixelFx.make_sprite_3d("no-such-fx", 0.01) == null)


func _check_overlay() -> void:
	var overlay := PixelFxOverlay.new()
	add_child(overlay)
	await get_tree().process_frame
	_check("оверлей: play_cover запускается", overlay.play_cover("pixel-dissolve"))
	var sprite := overlay.get_node("Sprite") as AnimatedSprite2D
	_check("оверлей: спрайт виден и играет",
		sprite != null and sprite.visible and sprite.is_playing())
	_check("оверлей: эффект растянут по экрану",
		sprite != null and sprite.scale.x >= 1.0)
	overlay.play_centered("confetti", Vector2(0.5, 0.5), 4.0)
	_check("оверлей: confetti подменяет эффект",
		sprite != null and sprite.sprite_frames.has_animation(PixelFx.ANIM)
			and sprite.visible)
	overlay.hide_now()
	_check("оверлей: hide_now скрывает", sprite != null and not sprite.visible)
	overlay.queue_free()
	await get_tree().process_frame


func _check(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("   OK   " + label)
	else:
		_failures += 1
		printerr("   FAIL " + label)
