class_name PixelFx
extends RefCounted

## Спрайт-листы pixelfx (patch-gg/pixelfx, MIT).
##
## Эффекты лежат в res://assets/fx/ парой <id>.png + <id>.json (Aseprite-формат).
## JSON читается один раз: из meta.pixelfx берутся число кадров, размер кадра,
## колонки, fps, loop и pivot. Кадры режутся через AtlasTexture, без нарезки PNG.
## См. assets/fx/LICENSE.txt и assets/fx/NOTICE.md.

const FX_DIR := "res://assets/fx/"
const ANIM := "fx"

static var _info_cache: Dictionary = {}
static var _frames_cache: Dictionary = {}


## Метаданные листа: frames, frame_size, pivot, columns, fps, loop.
## Пустой словарь, если JSON отсутствует или повреждён.
static func info(fx_name: String) -> Dictionary:
	if _info_cache.has(fx_name):
		return _info_cache[fx_name]
	var json_path := FX_DIR + fx_name + ".json"
	if not FileAccess.file_exists(json_path):
		push_warning("PixelFx: нет %s" % json_path)
		return {}
	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var meta: Dictionary = parsed.get("meta", {})
	var px: Dictionary = meta.get("pixelfx", {})
	if px.is_empty():
		return {}
	var size_raw: Array = px.get("frameSize", [1.0, 1.0])
	var pivot_raw: Array = px.get("pivot", [0.0, 0.0])
	var result := {
		"frames": int(px.get("frames", 1)),
		"frame_size": Vector2(float(size_raw[0]), float(size_raw[1])),
		"pivot": Vector2(float(pivot_raw[0]), float(pivot_raw[1])),
		"columns": maxi(int(px.get("columns", 1)), 1),
		"fps": float(px.get("fps", 30.0)),
		"loop": bool(px.get("loop", false)),
	}
	_info_cache[fx_name] = result
	return result


## SpriteFrames с единственной анимацией "fx" из листа эффекта.
static func frames(fx_name: String) -> SpriteFrames:
	if _frames_cache.has(fx_name):
		return _frames_cache[fx_name]
	var data := info(fx_name)
	if data.is_empty():
		return null
	var png_path := FX_DIR + fx_name + ".png"
	if not ResourceLoader.exists(png_path):
		push_warning("PixelFx: нет %s" % png_path)
		return null
	var texture := load(png_path) as Texture2D
	if texture == null:
		return null
	var frame_size: Vector2 = data["frame_size"]
	var columns: int = data["columns"]
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	sf.add_animation(ANIM)
	sf.set_animation_speed(ANIM, float(data["fps"]))
	sf.set_animation_loop(ANIM, bool(data["loop"]))
	for i in range(int(data["frames"])):
		var at := AtlasTexture.new()
		at.atlas = texture
		at.region = Rect2(
			float(i % columns) * frame_size.x,
			floorf(float(i) / float(columns)) * frame_size.y,
			frame_size.x, frame_size.y)
		sf.add_frame(ANIM, at)
	_frames_cache[fx_name] = sf
	return sf


## 3D-спрайт эффекта: билборд по Y, пиксельный фильтр, pivot вниз-центр.
## pixel_size — размер одного пикселя в мировых юнитах (клетка = 1.0).
## Возвращает null, если лист не найден.
static func make_sprite_3d(fx_name: String, pixel_size: float) -> AnimatedSprite3D:
	var data := info(fx_name)
	var sf := frames(fx_name)
	if data.is_empty() or sf == null:
		return null
	var sprite := AnimatedSprite3D.new()
	sprite.name = "Fx_" + fx_name
	sprite.sprite_frames = sf
	sprite.animation = ANIM
	sprite.centered = false
	# У Sprite3D с centered=false начало координат — нижний левый угол кадра,
	# ось Y направлена вверх. Чтобы pivot (в пикселях от верхнего левого угла)
	# оказался в узле: сдвигаем по X на -pivot.x, по Y на -(frame_h - pivot.y).
	var frame_h: float = (data["frame_size"] as Vector2).y
	var pivot: Vector2 = data["pivot"]
	sprite.offset = Vector2(-pivot.x, -(frame_h - pivot.y))
	sprite.pixel_size = pixel_size
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	return sprite


## 2D-спрайт эффекта для экранных оверлеев (CanvasLayer).
static func make_sprite_2d(fx_name: String) -> AnimatedSprite2D:
	var data := info(fx_name)
	var sf := frames(fx_name)
	if data.is_empty() or sf == null:
		return null
	var sprite := AnimatedSprite2D.new()
	sprite.name = "Fx_" + fx_name
	sprite.sprite_frames = sf
	sprite.animation = ANIM
	sprite.centered = false
	sprite.offset = -(data["pivot"] as Vector2)
	return sprite
