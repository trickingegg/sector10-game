class_name PixelFxOverlay
extends CanvasLayer

## 2D-оверлей для полноэкранных pixelfx-эффектов (переход между комнатами,
## конфетти на финальном экране). Не ловит ввод и ничего не блокирует.
## Эффект проигрывается один раз и сам скрывается по animation_finished.

const LAYER := 25

var _sprite: AnimatedSprite2D = null


func _ready() -> void:
	layer = LAYER
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Sprite"
	_sprite.visible = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = false
	add_child(_sprite)
	_sprite.animation_finished.connect(_on_finished)


## Растянуть эффект по всему экрану (переход pixel-dissolve 320x180).
func play_cover(fx_name: String) -> bool:
	if not _bind(fx_name):
		return false
	var data := PixelFx.info(fx_name)
	var size: Vector2 = data["frame_size"]
	var vp := get_viewport().get_visible_rect().size
	var factor := maxf(vp.x / size.x, vp.y / size.y)
	# У спрайта offset = -pivot, поэтому кадр начинается на pivot раньше узла.
	_sprite.position = (vp - size * factor) * 0.5 + (data["pivot"] as Vector2) * factor
	_sprite.scale = Vector2(factor, factor)
	_start()
	return true


## Закрепить эффект в точке экрана (доли 0..1) с заданным масштабом пикселя.
func play_anchored(fx_name: String, anchor: Vector2, scale_px: float) -> bool:
	if not _bind(fx_name):
		return false
	var vp := get_viewport().get_visible_rect().size
	_sprite.position = Vector2(vp.x * anchor.x, vp.y * anchor.y)
	_sprite.scale = Vector2(scale_px, scale_px)
	_start()
	return true


## Эффект по центру экрана (доли 0..1) с масштабом пикселя.
func play_centered(fx_name: String, center: Vector2, scale_px: float) -> bool:
	if not _bind(fx_name):
		return false
	var data := PixelFx.info(fx_name)
	var size: Vector2 = data["frame_size"] * scale_px
	var pivot: Vector2 = data["pivot"] * scale_px
	var vp := get_viewport().get_visible_rect().size
	var target := Vector2(vp.x * center.x, vp.y * center.y)
	_sprite.position = target - size * 0.5 + pivot
	_sprite.scale = Vector2(scale_px, scale_px)
	_start()
	return true


func hide_now() -> void:
	if _sprite != null:
		_sprite.visible = false
		_sprite.stop()


func _bind(fx_name: String) -> bool:
	if _sprite == null:
		return false
	var sf := PixelFx.frames(fx_name)
	if sf == null:
		return false
	_sprite.sprite_frames = sf
	_sprite.offset = -(PixelFx.info(fx_name)["pivot"] as Vector2)
	return true


func _start() -> void:
	_sprite.frame = 0
	_sprite.visible = true
	_sprite.play(PixelFx.ANIM)


func _on_finished() -> void:
	if _sprite != null:
		_sprite.visible = false
