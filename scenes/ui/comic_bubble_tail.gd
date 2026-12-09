extends Control

## Слой треугольных хвостов речевых облачков.
##
## Лежит внутри области арта НИЖЕ баблов (дети рисуются по порядку индекса),
## поэтому основание хвоста прячется под непрозрачным фоном бабла.
##
## Сегмент описывается словарём:
##   anchor  — куда указывает острие, в координатах этого слоя (рот персонажа);
##   rect    — прямоугольник бабла в координатах этого слоя;
##   color   — цвет заливки (совпадает с фоном бабла).
##
## Основание хвоста вычисляется как ближайшая к острию точка на периметре
## бабла, поэтому хвост автоматически «прилипает» правильной стороной.

const TAIL_BASE_WIDTH := 34.0
## Обводка хвоста. Без неё заливка сливается с тёмным кадром и «облачко
## без хвоста» — именно так это и выглядело на первом прогоне.
const OUTLINE := Color(0.94, 0.96, 1.0, 0.86)
const OUTLINE_WIDTH := 2.0

var _segments: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Полностью заменить набор хвостов. Пустой массив — стереть всё.
func set_segments(segments: Array) -> void:
	_segments = segments
	queue_redraw()


func clear_segments() -> void:
	if _segments.is_empty():
		return
	_segments.clear()
	queue_redraw()


func segment_count() -> int:
	return _segments.size()


func _draw() -> void:
	for raw in _segments:
		var seg: Dictionary = raw
		var tip: Vector2 = seg.get("anchor", Vector2.ZERO)
		var rect: Rect2 = seg.get("rect", Rect2())
		var color: Color = seg.get("color", Color.BLACK)
		var outline: Color = seg.get("outline", OUTLINE)
		_draw_segment(tip, rect, color, outline)


## Треугольник от бабла к острию. Основание лежит НА периметре бабла и шире
## его на пару пикселей с каждой стороны — так стык гарантированно перекрыт
## фоном облачка и не остаётся светлой щели. Кончик идёт к рту персонажа.
##
## Обводка — не украшение: без неё заливка хвоста сливается с тёмным кадром,
## и облачко выглядит как обычный прямоугольник.
func _draw_segment(tip: Vector2, rect: Rect2, color: Color, outline: Color) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var base := _closest_on_rect(rect, tip)
	var dir := tip - base
	if dir.length_squared() < 0.01:
		# Острие внутри бабла — хвост не нужен.
		return
	var normal := Vector2(-dir.y, dir.x).normalized()
	var half := TAIL_BASE_WIDTH * 0.5
	# Основание на периметре, но утоплено в облачко на 8 px, а по бокам шире
	# на 1 px — стык уходит под фон и рамку бабла.
	var into := dir.normalized() * 8.0
	var base_a := base - normal * (half + 1.0) - into
	var base_b := base + normal * (half + 1.0) - into
	# Сначала заливка, потом контур по двум боковым сторонам.
	draw_colored_polygon(PackedVector2Array([base_a, base_b, tip]), color)
	var edge := PackedVector2Array([base_a, tip, base_b])
	draw_polyline(edge, outline, OUTLINE_WIDTH, true)


## Ближайшая к `p` точка на периметре прямоугольника.
func _closest_on_rect(rect: Rect2, p: Vector2) -> Vector2:
	var x := clampf(p.x, rect.position.x, rect.end.x)
	var y := clampf(p.y, rect.position.y, rect.end.y)
	return Vector2(x, y)
