class_name Portraits
extends RefCounted

## Портреты персонажей с автоподхватом PNG.
##
## Если в res://assets/art/ лежит portrait_<who>.png — используется он.
## Иначе генерируется процедурная заглушка с фирменным цветом и инициалом,
## поэтому игра работает сразу, а готовый арт подхватывается без правки кода.

const ART_DIR := "res://assets/art/"
const PORTRAIT_SIZE := 128
## Комикс-лицо прицела — отдельного размера, чтобы читалось в рамке HUD.
const AIM_FACE_SIZE := 96

const BRAND := {
	"courier": Color("#FF2E43"),
	"alice": Color("#00E5FF"),
	"boris": Color("#FFAA00"),
	"margo": Color("#B36BFF"),
}

const INITIALS := {
	"courier": "К",
	"alice": "А",
	"boris": "Б",
	"margo": "М",
}

## Монохромные глифы 5x7: "X" — закрашенный пиксель.
const GLYPHS := {
	"А": ["..X..", ".X.X.", "X...X", "X...X", "XXXXX", "X...X", "X...X"],
	"Б": ["XXXXX", "X....", "X....", "XXXX.", "X...X", "X...X", "XXXX."],
	"К": ["X...X", "X..X.", "X.X..", "XX...", "X.X..", "X..X.", "X...X"],
	"М": ["X...X", "XX.XX", "X.X.X", "X...X", "X...X", "X...X", "X...X"],
}


## Портрет персонажа: PNG из assets/art, иначе процедурная заглушка.
static func get_portrait(who: String) -> Texture2D:
	var path := ART_DIR + "portrait_" + who + ".png"
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			return res
	return make_placeholder(who)


## Комикс-лицо курьера «прищурился/целится» для оверлея прицела.
## Как и обычный портрет, подхватывает PNG: assets/art/portrait_courier_aim.png
static func get_aim_face() -> Texture2D:
	var path := ART_DIR + "portrait_courier_aim.png"
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			return res
	return make_aim_face()


## Процедурное комикс-лицо: капюшон, прищуренный визор, нахмуренные брови,
## сетка штрихов на фоне и неоновый прицел в углу.
static func make_aim_face() -> ImageTexture:
	var size := AIM_FACE_SIZE
	var dark := Color("#080C14")
	var shade := Color("#1B2029")
	var brand: Color = BRAND.get("courier", Color("#FF2E43"))
	var visor: Color = BRAND.get("alice", Color("#00E5FF"))
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(dark)

	# Комиксная штриховка фона по диагонали.
	var hatch := dark.lerp(visor, 0.10)
	var offset := -size
	while offset < size:
		for y in range(size):
			var x := offset + y
			if x >= 0 and x < size:
				img.fill_rect(Rect2i(x, y, 2, 1), hatch)
		offset += 14

	# Капюшон с затемнённой правой половиной.
	img.fill_rect(Rect2i(12, 10, 72, 74), brand)
	img.fill_rect(Rect2i(58, 10, 26, 74), brand.lerp(dark, 0.28))
	img.fill_rect(Rect2i(12, 10, 72, 5), brand.lerp(Color.WHITE, 0.18))
	# Внутренний проём капюшона.
	img.fill_rect(Rect2i(21, 22, 50, 50), dark)
	img.fill_rect(Rect2i(21, 22, 50, 4), shade)

	# Нахмуренные брови (косые штрихи).
	for i in range(10):
		img.fill_rect(Rect2i(27 + i, 35 + i / 3, 3, 3), shade)
		img.fill_rect(Rect2i(66 - i, 35 + i / 3, 3, 3), shade)
	# Прищуренный визор: две щели со срезанным внешним верхом.
	img.fill_rect(Rect2i(27, 43, 15, 5), visor)
	img.fill_rect(Rect2i(54, 43, 15, 5), visor)
	img.fill_rect(Rect2i(27, 43, 6, 2), dark)
	img.fill_rect(Rect2i(63, 43, 6, 2), dark)
	img.fill_rect(Rect2i(38, 44, 4, 3), visor.lerp(Color.WHITE, 0.6))
	img.fill_rect(Rect2i(54, 44, 4, 3), visor.lerp(Color.WHITE, 0.6))
	# Сжатый рот.
	img.fill_rect(Rect2i(41, 63, 14, 3), shade)
	img.fill_rect(Rect2i(41, 63, 4, 3), dark)

	_draw_crosshair(img, size - 22, size - 22, 11, visor)

	# Комикс-рамка: толстая неоновая + тонкая белая внутри.
	img.fill_rect(Rect2i(0, 0, size, 4), visor)
	img.fill_rect(Rect2i(0, size - 4, size, 4), visor)
	img.fill_rect(Rect2i(0, 0, 4, size), visor)
	img.fill_rect(Rect2i(size - 4, 0, 4, size), visor)
	var white := Color(0.96, 0.98, 1.0, 0.92)
	img.fill_rect(Rect2i(4, 4, size - 8, 2), white)
	img.fill_rect(Rect2i(4, size - 6, size - 8, 2), white)
	img.fill_rect(Rect2i(4, 4, 2, size - 8), white)
	img.fill_rect(Rect2i(size - 6, 4, 2, size - 8), white)

	return ImageTexture.create_from_image(img)


static func _draw_crosshair(img: Image, cx: int, cy: int, r: int, color: Color) -> void:
	for i in range(-r, r + 1):
		var t := absf(float(i))
		var edge := float(r) * 0.72
		if t >= edge:
			img.fill_rect(Rect2i(cx + i, cy - 1, 1, 2), color)
			img.fill_rect(Rect2i(cx - 1, cy + i, 2, 1), color)


## Процедурная заглушка: градиент в цвете бренда, рамка, плашка и инициал.
static func make_placeholder(who: String) -> ImageTexture:
	var brand: Color = BRAND.get(who, Color("#FFAA00"))
	var size := PORTRAIT_SIZE
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)

	var top := brand.lerp(Color("#05070F"), 0.86)
	var bottom := brand.lerp(Color("#05070F"), 0.62)
	for y in range(size):
		var t := float(y) / float(size - 1)
		img.fill_rect(Rect2i(0, y, size, 1), top.lerp(bottom, t))

	var frame := brand.lerp(Color("#05070F"), 0.25)
	img.fill_rect(Rect2i(0, 0, size, 4), frame)
	img.fill_rect(Rect2i(0, size - 4, size, 4), frame)
	img.fill_rect(Rect2i(0, 0, 4, size), frame)
	img.fill_rect(Rect2i(size - 4, 0, 4, size), frame)
	img.fill_rect(Rect2i(4, size - 26, size - 8, 22), brand.lerp(Color("#05070F"), 0.15))

	var glyph: Array = GLYPHS.get(INITIALS.get(who, "?"), [])
	_draw_glyph(img, glyph, brand.lerp(Color.WHITE, 0.35), 9, -6)

	return ImageTexture.create_from_image(img)


static func _draw_glyph(img: Image, glyph: Array, color: Color, scale: int, y_shift: int) -> void:
	var rows := glyph.size()
	if rows == 0:
		return
	var cols: int = (glyph[0] as String).length()
	var w := cols * scale
	var h := rows * scale
	var ox := (img.get_width() - w) / 2
	var oy := (img.get_height() - h) / 2 + y_shift
	for r in range(rows):
		var line: String = glyph[r]
		for c in range(cols):
			if line[c] == "X":
				img.fill_rect(Rect2i(ox + c * scale, oy + r * scale, scale, scale), color)
