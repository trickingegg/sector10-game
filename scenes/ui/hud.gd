class_name GameHUD
extends CanvasLayer

## Минимальный HUD прототипа. Ничего не считает — только отображает то,
## что передаёт MainController.

const COLOR_WARM := Color("#FFAA00")
const COLOR_COLD := Color("#00E5FF")
const COLOR_DIM := Color(0.549, 0.616, 0.722, 0.85)
const COLOR_DEATH := Color("#FF2E43")
## Порог «тёплой» доставки по умолчанию; рабочий приходит из уровня.
const DEFAULT_WARM_THRESHOLD := 25.0

const ROMAN: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
const CURATORS := {
	"alice": "Алиса",
	"boris": "Борис",
}
const DEFAULT_CONTROLS := "[WASD/D-pad/стик] Рывок • [Shift/ПКМ/L1/L2] Прицел • [Z/B] Откат • [R/Y] Заново • [C/R1] Камера • [L/Select] Связь • [M] Звук"

## Бит 125 BPM: период 0.48 сек — портрет куратора подёргивается в ритм.
const BEAT_PERIOD := 0.48
const PORTRAIT_SIZE := 88

## Режим реального времени (секретное Межэтажье 1.5): температура с десятыми,
## плавный прогресс-бар и метка «НА ВРЕМЯ».
const REALTIME_BADGE := "СЕКРЕТ 1.5 · НА ВРЕМЯ"
const COLOR_BAR_BG := Color(0.078, 0.094, 0.125, 0.85)

## Грузовой лифт между этажами.
const ELEVATOR_TITLE := "ГРУЗОВОЙ ЛИФТ — ПЕРЕХОД НА ЭТАЖ 2"
const ELEVATOR_FLOOR2 := "[2] ЭТАЖ 2 — ТЕСТОВЫЙ ПОЛИГОН"
const ELEVATOR_SECRET := "[1.5] ТЕХЭТАЖ — СЕКРЕТ (НА ВРЕМЯ)"
const ELEVATOR_SECRET_HINT := "Требуется тёплая доставка на Этаже 1 (III–V)"
const FLOOR_2 := "level_06"
const FLOOR_SECRET := "level_1_5"

## Оверлей прицела: винетка по краям + комикс-вставка с лицом курьера.
## Важно: сплошного затемнения кадра НЕТ — игровое поле остаётся читаемым,
## темнеет только периферия (как будто герой «прищурился» на цель).
const AIM_VIGNETTE_COLOR := Color(0.035, 0.047, 0.086)
const AIM_VIGNETTE_SIZE := Vector2i(192, 108)
## Радиус (0 — центр, 1 — угол), до которого кадр вообще не темнеет.
## 0.36 — мёртвая зона накрывает центр доски, где идёт игра; внешнее кольцо
## пола плавно уходит в тень, поэтому эффект видно, а поле остаётся читаемым.
const AIM_VIGNETTE_INNER := 0.36
const AIM_VIGNETTE_MAX_ALPHA := 0.85
## Дополнительная «рамка» у самой кромки экрана: от 0 (0.84 полукадра) до 1.
const AIM_EDGE_INNER := 0.84
const AIM_EDGE_ALPHA := 0.35
## Неоновое свечение линзы по кромке: читается даже на почти чёрном фоне.
const AIM_RIM_COLOR := Color(0.0, 0.898, 1.0)
const AIM_RIM_INNER := 0.90
const AIM_RIM_ALPHA := 0.20
const AIM_FACE_SIZE := 112
const AIM_FADE_IN := 0.10
const AIM_FADE_OUT := 0.08
const AIM_DIRS := {
	"0,-1": "↑ ВВЕРХ",
	"0,1": "↓ ВНИЗ",
	"-1,0": "← ВЛЕВО",
	"1,0": "→ ВПРАВО",
}

@onready var _temp_caption: Label = $Root/TempCaption
@onready var _temp_label: Label = $Root/TempLabel
@onready var _level_label: Label = $Root/LevelLabel
@onready var _controls_label: Label = $Root/ControlsLabel
@onready var _defeat_overlay: Control = $Root/DefeatOverlay
@onready var _defeat_reason: Label = $Root/DefeatOverlay/Card/Box/ReasonLabel
@onready var _complete_overlay: Control = $Root/CompleteOverlay
@onready var _complete_title: Label = $Root/CompleteOverlay/Card/Box/TitleLabel
@onready var _complete_stats: Label = $Root/CompleteOverlay/Card/Box/StatsLabel

signal elevator_floor_selected(floor_id: String)

var _temp_bar_bg: ColorRect = null
var _temp_bar_fill: ColorRect = null
var _realtime_badge: Label = null
var _realtime := false
var _temp_value := 60.0
var _temp_start := 60.0
var _temp_warm := DEFAULT_WARM_THRESHOLD
var _temp_enabled := false

var _elevator_overlay: Control = null
var _elevator_secret_button: Button = null
var _elevator_hint: Label = null
var _elevator_pass: Label = null
var _elevator_unlocked := false

var _portrait_panel: PanelContainer = null
var _portrait_rect: TextureRect = null
var _portrait_style: StyleBoxFlat = null
var _mute_label: Label = null
var _stars_label: Label = null
var _beat_time := 0.0

var _aim_root: Control = null
var _aim_panel: PanelContainer = null
var _aim_dir_label: Label = null
var _aim_face: TextureRect = null
var _aim_tween: Tween = null
var _aim_active := false
var _aim_dir: Vector2i = Vector2i(0, -1)


func _ready() -> void:
	_controls_label.text = DEFAULT_CONTROLS
	_build_aim_focus()
	_build_portrait()
	_build_realtime_bar()
	_build_elevator()
	hide_defeat()
	hide_complete()
	set_muted(false)
	# Геймпад на лифте: фокус на кнопках + A/Cross. Клавиши [1]/[2] обрабатывает
	# main.gd, поэтому кнопки не должны сами ловить ui_accept глобально.
	_set_focus_mode(_elevator_secret_button, Control.FOCUS_ALL)
	_set_focus_mode(_elevator_overlay.find_child("Floor2Button", true, false), Control.FOCUS_ALL)


func _process(delta: float) -> void:
	_beat_time += delta
	if _elevator_overlay != null and _elevator_overlay.visible and _elevator_unlocked:
		_pulse_secret_button()
	if _portrait_panel == null:
		return
	var pulse := 1.0 - fmod(_beat_time, BEAT_PERIOD) / BEAT_PERIOD
	var size := _portrait_panel.size
	if size.x > 1.0:
		_portrait_panel.pivot_offset = size * 0.5
		_portrait_panel.scale = Vector2.ONE * (1.0 + 0.035 * pulse)


# ------------------------------------------------------------ оверлей прицела

## Затемнение кадра «герой прищурился» + комикс-вставка с лицом курьера.
## Строится кодом, чтобы не усложнять hud.tscn: обводки и винетка генерируются.
func _build_aim_focus() -> void:
	var root: Control = $Root
	_aim_root = Control.new()
	_aim_root.name = "AimFocus"
	_aim_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_aim_root.anchor_right = 1.0
	_aim_root.anchor_bottom = 1.0
	_aim_root.offset_right = 0.0
	_aim_root.offset_bottom = 0.0
	_aim_root.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_aim_root.visible = false
	root.add_child(_aim_root)
	# Оверлей должен рисоваться ПОД текстом HUD, иначе перекроет температуру.
	root.move_child(_aim_root, 0)

	var vignette := TextureRect.new()
	vignette.name = "Vignette"
	vignette.texture = _make_vignette()
	vignette.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.anchor_right = 1.0
	vignette.anchor_bottom = 1.0
	vignette.offset_right = 0.0
	vignette.offset_bottom = 0.0
	_aim_root.add_child(vignette)

	var rim := TextureRect.new()
	rim.name = "Rim"
	rim.texture = _make_rim()
	rim.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rim.stretch_mode = TextureRect.STRETCH_SCALE
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.set_anchors_preset(Control.PRESET_FULL_RECT)
	rim.anchor_right = 1.0
	rim.anchor_bottom = 1.0
	rim.offset_right = 0.0
	rim.offset_bottom = 0.0
	var rim_mat := CanvasItemMaterial.new()
	rim_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	rim.material = rim_mat
	_aim_root.add_child(rim)

	_aim_panel = PanelContainer.new()
	_aim_panel.name = "ComicPanel"
	_aim_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_aim_panel.offset_left = 48.0
	_aim_panel.offset_top = 40.0
	_aim_panel.offset_right = 48.0 + float(AIM_FACE_SIZE) + 24.0
	_aim_panel.offset_bottom = 40.0 + float(AIM_FACE_SIZE) + 62.0
	_aim_panel.rotation_degrees = -4.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0314, 0.0431, 0.0784, 0.96)
	style.border_color = COLOR_COLD
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(8.0)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.85)
	style.shadow_size = 8
	_aim_panel.add_theme_stylebox_override("panel", style)
	_aim_root.add_child(_aim_panel)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	_aim_panel.add_child(box)

	_aim_face = TextureRect.new()
	_aim_face.name = "Face"
	_aim_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_aim_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_aim_face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_aim_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_face.custom_minimum_size = Vector2(AIM_FACE_SIZE, AIM_FACE_SIZE)
	_aim_face.texture = Portraits.get_aim_face()
	box.add_child(_aim_face)

	var caption := Label.new()
	caption.name = "Caption"
	caption.text = "ПРИЦЕЛ"
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_font_size_override("font_size", 20)
	caption.add_theme_color_override("font_color", COLOR_COLD)
	box.add_child(caption)

	_aim_dir_label = Label.new()
	_aim_dir_label.name = "DirectionLabel"
	_aim_dir_label.text = str(AIM_DIRS.get("0,-1", ""))
	_aim_dir_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aim_dir_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_dir_label.add_theme_font_size_override("font_size", 18)
	_aim_dir_label.add_theme_color_override("font_color", Color(0.847059, 0.890196, 0.94902, 1))
	box.add_child(_aim_dir_label)


## Показать/скрыть акцент прицеливания. Вызывается из main.gd вместе с DJ-фильтром.
func set_aiming(active: bool) -> void:
	if _aim_root == null or _aim_active == active:
		return
	_aim_active = active
	if _aim_tween != null and _aim_tween.is_valid():
		_aim_tween.kill()
	_aim_tween = create_tween()
	if active:
		_aim_root.visible = true
		set_aim_dir(_aim_dir)
		var pivot := Vector2(float(AIM_FACE_SIZE) + 24.0, float(AIM_FACE_SIZE) + 62.0) * 0.5
		_aim_panel.pivot_offset = pivot
		_aim_panel.scale = Vector2(0.82, 0.82)
		_aim_tween.set_parallel(true)
		_aim_tween.tween_property(_aim_root, "modulate:a", 1.0, AIM_FADE_IN)
		_aim_tween.tween_property(_aim_panel, "scale", Vector2.ONE, 0.18) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_aim_tween.tween_property(_aim_root, "modulate:a", 0.0, AIM_FADE_OUT)
		_aim_tween.chain().tween_callback(func() -> void: _aim_root.visible = false)


## Направление прицела: стрелка в комикс-вставке.
func set_aim_dir(dir: Vector2i) -> void:
	if _aim_dir == dir and _aim_dir_label != null:
		return
	_aim_dir = dir
	if _aim_dir_label == null:
		return
	_aim_dir_label.text = str(AIM_DIRS.get("%d,%d" % [dir.x, dir.y], ""))


func is_aiming() -> bool:
	return _aim_root != null and _aim_root.visible and _aim_active


func aim_face_texture() -> Texture2D:
	return _aim_face.texture if _aim_face != null else null


## Виньетка: центр полностью прозрачен, края уходят в тёмно-синий.
## Радиальный градиент + узкая «рамка» у самой кромки экрана — так затемнение
## читается как фокус, а не как серая плёнка поверх игры.
func _make_vignette() -> ImageTexture:
	var w := AIM_VIGNETTE_SIZE.x
	var h := AIM_VIGNETTE_SIZE.y
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var cx := (float(w) - 1.0) * 0.5
	var cy := (float(h) - 1.0) * 0.5
	var span := maxf(AIM_VIGNETTE_INNER, 0.001)
	var edge_span := maxf(1.0 - AIM_EDGE_INNER, 0.001)
	for y in range(h):
		for x in range(w):
			var nx := (float(x) - cx) / cx
			var ny := (float(y) - cy) / cy
			# 0 в центре, 1 в углу кадра (нормировка на диагональ).
			var d := clampf(sqrt(nx * nx + ny * ny) / 1.41421, 0.0, 1.0)
			var radial := clampf((d - AIM_VIGNETTE_INNER) / (1.0 - span), 0.0, 1.0)
			radial = pow(radial, 1.1) * AIM_VIGNETTE_MAX_ALPHA
			var box := maxf(absf(nx), absf(ny))
			var edge := clampf((box - AIM_EDGE_INNER) / edge_span, 0.0, 1.0)
			var a := clampf(radial + edge * edge * AIM_EDGE_ALPHA, 0.0, 0.95)
			img.set_pixel(x, y, Color(
				AIM_VIGNETTE_COLOR.r, AIM_VIGNETTE_COLOR.g, AIM_VIGNETTE_COLOR.b, a))
	return ImageTexture.create_from_image(img)


## Неоновое свечение «линзы» по кромке кадра (аддитивное): даёт видимый акцент
## прицеливания даже там, где фон уже почти чёрный, и не трогает центр.
func _make_rim() -> ImageTexture:
	var w := AIM_VIGNETTE_SIZE.x
	var h := AIM_VIGNETTE_SIZE.y
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var cx := (float(w) - 1.0) * 0.5
	var cy := (float(h) - 1.0) * 0.5
	var span := maxf(1.0 - AIM_RIM_INNER, 0.001)
	for y in range(h):
		for x in range(w):
			var nx := absf((float(x) - cx) / cx)
			var ny := absf((float(y) - cy) / cy)
			var box := maxf(nx, ny)
			var a := clampf((box - AIM_RIM_INNER) / span, 0.0, 1.0)
			a = pow(a, 1.8) * AIM_RIM_ALPHA
			img.set_pixel(x, y, Color(AIM_RIM_COLOR.r, AIM_RIM_COLOR.g, AIM_RIM_COLOR.b, a))
	return ImageTexture.create_from_image(img)


## Компактная рамка с портретом куратора в правом нижнем углу.
func _build_portrait() -> void:
	var root: Control = $Root
	_portrait_panel = PanelContainer.new()
	_portrait_panel.name = "CuratorPortrait"
	_portrait_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_portrait_panel.offset_left = -float(PORTRAIT_SIZE) - 24.0
	_portrait_panel.offset_top = -float(PORTRAIT_SIZE) - 110.0
	_portrait_panel.offset_right = -24.0
	_portrait_panel.offset_bottom = -110.0
	_portrait_style = StyleBoxFlat.new()
	_portrait_style.bg_color = Color(0.0196078, 0.027451, 0.0588235, 0.72)
	_portrait_style.border_color = COLOR_COLD
	_portrait_style.set_border_width_all(2)
	_portrait_style.set_corner_radius_all(10)
	_portrait_style.set_content_margin_all(5.0)
	_portrait_panel.add_theme_stylebox_override("panel", _portrait_style)
	_portrait_rect = TextureRect.new()
	_portrait_rect.name = "Portrait"
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait_rect.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
	_portrait_panel.add_child(_portrait_rect)
	root.add_child(_portrait_panel)

	# Звёзды комнаты: отдельная строка над портретом. Раньше они дописывались
	# к подписи уровня, а её больше нет — куратора узнаём по фото.
	_stars_label = Label.new()
	_stars_label.name = "StarsLabel"
	_stars_label.text = ""
	_stars_label.visible = false
	_stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stars_label.add_theme_font_size_override("font_size", 34)
	_stars_label.add_theme_color_override("font_color", COLOR_WARM)
	_stars_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stars_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_stars_label.offset_left = -260.0
	_stars_label.offset_top = -float(PORTRAIT_SIZE) - 152.0
	_stars_label.offset_right = -24.0
	_stars_label.offset_bottom = -float(PORTRAIT_SIZE) - 112.0
	root.add_child(_stars_label)

	_mute_label = Label.new()
	_mute_label.name = "MuteLabel"
	_mute_label.text = "ЗВУК ВЫКЛ"
	_mute_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mute_label.add_theme_font_size_override("font_size", 20)
	_mute_label.add_theme_color_override("font_color", COLOR_DEATH)
	_mute_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mute_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_mute_label.offset_left = -260.0
	_mute_label.offset_top = -float(PORTRAIT_SIZE) - 138.0
	_mute_label.offset_right = -24.0
	_mute_label.offset_bottom = -float(PORTRAIT_SIZE) - 108.0
	root.add_child(_mute_label)


## Индикатор температуры пиццы: 60..0. При temp.enabled == false показывает TEST.
func set_temp(value: int, enabled: bool) -> void:
	set_temp_precise(float(value), enabled, false)


## Та же температура, но с десятыми и прогресс-баром в режиме реального времени.
## warm_threshold — порог из уровня: HUD не должен красить «тёплое» по своему.
func set_temp_precise(value: float, enabled: bool, realtime: bool = false,
		temp_start: float = 60.0, warm_threshold: float = DEFAULT_WARM_THRESHOLD) -> void:
	_temp_value = value
	_temp_enabled = enabled
	_realtime = realtime and enabled
	_temp_start = maxf(temp_start, 0.001)
	_temp_warm = warm_threshold
	_update_temp_bar()
	if not enabled:
		_temp_label.text = "TEST"
		_temp_label.add_theme_color_override("font_color", COLOR_DIM)
		_temp_caption.text = "ТЕМПЕРАТУРА — ТЕСТ-РЕЖИМ"
		return
	_temp_label.text = ("%.1f°C" % value) if _realtime else ("%d°C" % int(round(value)))
	var color := COLOR_WARM if value >= _temp_warm else COLOR_COLD
	_temp_label.add_theme_color_override("font_color", color)
	_temp_caption.text = REALTIME_BADGE if _realtime else "ТЕМПЕРАТУРА ПИЦЦЫ"


func _build_realtime_bar() -> void:
	var root: Control = $Root
	_realtime_badge = Label.new()
	_realtime_badge.name = "RealtimeBadge"
	_realtime_badge.text = REALTIME_BADGE
	_realtime_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_realtime_badge.add_theme_font_size_override("font_size", 20)
	_realtime_badge.add_theme_color_override("font_color", COLOR_WARM)
	_realtime_badge.add_theme_constant_override("outline_size", 6)
	_realtime_badge.add_theme_color_override("font_outline_color", Color(0.012, 0.016, 0.031))
	_realtime_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_realtime_badge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_realtime_badge.offset_left = 56.0
	_realtime_badge.offset_top = -232.0
	_realtime_badge.offset_right = 620.0
	_realtime_badge.offset_bottom = -204.0
	root.add_child(_realtime_badge)

	_temp_bar_bg = ColorRect.new()
	_temp_bar_bg.name = "TempBarBg"
	_temp_bar_bg.color = COLOR_BAR_BG
	_temp_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_temp_bar_bg.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_temp_bar_bg.offset_left = 56.0
	_temp_bar_bg.offset_top = -200.0
	_temp_bar_bg.offset_right = 436.0
	_temp_bar_bg.offset_bottom = -186.0
	root.add_child(_temp_bar_bg)

	_temp_bar_fill = ColorRect.new()
	_temp_bar_fill.name = "TempBarFill"
	_temp_bar_fill.color = COLOR_WARM
	_temp_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_temp_bar_fill.position = Vector2(2.0, 2.0)
	_temp_bar_fill.size = Vector2(0.0, 10.0)
	_temp_bar_bg.add_child(_temp_bar_fill)
	_update_temp_bar()


func _update_temp_bar() -> void:
	if _temp_bar_bg == null or _temp_bar_fill == null or _realtime_badge == null:
		return
	var visible_now := _realtime and _temp_enabled
	_temp_bar_bg.visible = visible_now
	_realtime_badge.visible = visible_now
	if not visible_now:
		return
	var ratio := clampf(_temp_value / _temp_start, 0.0, 1.0)
	var inner := _temp_bar_bg.size
	_temp_bar_fill.size = Vector2(maxf((inner.x - 4.0) * ratio, 0.0), maxf(inner.y - 4.0, 1.0))
	_temp_bar_fill.color = COLOR_WARM if _temp_value >= _temp_warm else COLOR_COLD


func is_realtime_visible() -> bool:
	return _realtime_badge != null and _realtime_badge.visible


func temp_text() -> String:
	return _temp_label.text


## Звёзды, заработанные в текущей комнате: «★★★» строкой над портретом.
func show_victory_stars(stars: int) -> void:
	if stars <= 0 or _stars_label == null:
		return
	_stars_label.text = "★".repeat(stars)
	_stars_label.add_theme_color_override("font_color",
		COLOR_WARM if stars >= 3 else COLOR_COLD)
	_stars_label.visible = true


## Портрет и подпись куратора. Сама подпись в кадре не видна
## (`LevelLabel.visible = false`): куратора узнаём по фото, а строка под ним
## только засоряла экран. Текст остаётся, чтобы тесты и статистика работали.
func set_level(index: int, curator_key: String) -> void:
	var roman := ROMAN[index] if index >= 0 and index < ROMAN.size() else str(index + 1)
	var curator: String = CURATORS.get(curator_key, curator_key)
	_level_label.text = "%s · %s" % [roman, curator]
	_level_label.add_theme_color_override("font_color", COLOR_DIM)
	_apply_curator(curator_key)


## Секретное Межэтажье 1.5 не имеет римской цифры: показываем свою подпись.
func set_secret_level(curator_key: String) -> void:
	var curator: String = CURATORS.get(curator_key, curator_key)
	_level_label.text = "1.5 · %s" % curator
	_apply_curator(curator_key)


func _apply_curator(curator_key: String) -> void:
	if _portrait_rect != null:
		_portrait_rect.texture = Portraits.get_portrait(curator_key)
	var brand = Portraits.BRAND.get(curator_key, COLOR_COLD)
	if _portrait_style != null and brand is Color:
		_portrait_style.border_color = brand


## Индикатор Mute/Unmute по клавише M.
func set_muted(muted: bool) -> void:
	if _mute_label != null:
		_mute_label.visible = muted


func is_muted_visible() -> bool:
	return _mute_label != null and _mute_label.visible


func portrait_texture() -> Texture2D:
	return _portrait_rect.texture if _portrait_rect != null else null


func show_defeat(reason: String) -> void:
	_defeat_reason.text = reason
	_defeat_overlay.visible = true


func hide_defeat() -> void:
	_defeat_overlay.visible = false


## Финальный экран. Средние аргументы — счётчики сессии (ходы/рестарты/откаты);
## они необязательны, чтобы старые вызовы оставались валидными.
func show_complete(stars: int, warm_deliveries: int, total_levels: int,
		golden_pass: bool = false, moves: int = 0, restarts: int = 0,
		undos: int = 0) -> void:
	_complete_title.text = "ПРОТОТИП ПРОЙДЕН!\nЭтажи 1–2: Секторы I–X"
	var text := "Тёплых доставок: %d из %d\nЗолотой пропуск 1.5: %s\nЗвёзды: %d" % [
		warm_deliveries, total_levels, "ПОЛУЧЕН" if golden_pass else "НЕ ПОЛУЧЕН", stars,
	]
	text += "\nХодов: %d · Рестартов: %d · Откатов: %d" % [moves, restarts, undos]
	_complete_stats.text = text
	_complete_overlay.visible = true


# ------------------------------------------------------------- грузовой лифт

## Компактный оверлей перехода между этажами. «[2]» доступна всегда,
## «[1.5]» — только если все температурные уровни Этажа 1 пройдены тёплыми.
func _build_elevator() -> void:
	var root: Control = $Root
	_elevator_overlay = Control.new()
	_elevator_overlay.name = "ElevatorOverlay"
	_elevator_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_elevator_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_elevator_overlay)

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.012, 0.016, 0.031, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_elevator_overlay.add_child(dim)

	var card := PanelContainer.new()
	card.name = "Card"
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.custom_minimum_size = Vector2(760.0, 260.0)
	card.offset_left = -380.0
	card.offset_top = -130.0
	card.offset_right = 380.0
	card.offset_bottom = 130.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.039, 0.055, 0.098, 0.96)
	style.border_color = COLOR_COLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(26.0)
	card.add_theme_stylebox_override("panel", style)
	_elevator_overlay.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	card.add_child(box)

	var title := Label.new()
	title.name = "TitleLabel"
	title.text = ELEVATOR_TITLE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COLOR_WARM)
	box.add_child(title)

	var floor2 := Button.new()
	floor2.name = "Floor2Button"
	floor2.text = ELEVATOR_FLOOR2
	floor2.add_theme_font_size_override("font_size", 22)
	floor2.pressed.connect(func() -> void: elevator_floor_selected.emit(FLOOR_2))
	box.add_child(floor2)

	_elevator_secret_button = Button.new()
	_elevator_secret_button.name = "SecretButton"
	_elevator_secret_button.text = ELEVATOR_SECRET
	_elevator_secret_button.add_theme_font_size_override("font_size", 22)
	_elevator_secret_button.pressed.connect(_on_secret_pressed)
	box.add_child(_elevator_secret_button)

	_elevator_hint = Label.new()
	_elevator_hint.name = "HintLabel"
	_elevator_hint.text = ELEVATOR_SECRET_HINT
	_elevator_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_elevator_hint.add_theme_font_size_override("font_size", 18)
	_elevator_hint.add_theme_color_override("font_color", COLOR_DIM)
	box.add_child(_elevator_hint)

	_elevator_pass = Label.new()
	_elevator_pass.name = "PassLabel"
	_elevator_pass.text = ""
	_elevator_pass.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_elevator_pass.add_theme_font_size_override("font_size", 18)
	_elevator_pass.add_theme_color_override("font_color", COLOR_WARM)
	_elevator_pass.visible = false
	box.add_child(_elevator_pass)

	_elevator_overlay.visible = false


func _set_focus_mode(node: Node, mode: Control.FocusMode) -> void:
	if node is Control:
		(node as Control).focus_mode = mode


func show_elevator(secret_unlocked: bool, golden_pass: bool = false) -> void:
	_elevator_unlocked = secret_unlocked
	_elevator_secret_button.disabled = not secret_unlocked
	_elevator_secret_button.modulate = Color(1.0, 1.0, 1.0) if secret_unlocked \
		else Color(1.0, 1.0, 1.0, 0.45)
	_elevator_hint.visible = not secret_unlocked
	_elevator_pass.visible = golden_pass
	if golden_pass:
		_elevator_pass.text = "ЗОЛОТОЙ ПРОПУСК 1.5: ПОЛУЧЕН"
	_elevator_overlay.visible = true
	var floor2 := _elevator_overlay.find_child("Floor2Button", true, false) as Control
	if floor2 != null:
		floor2.grab_focus()


func hide_elevator() -> void:
	if _elevator_overlay != null:
		_elevator_overlay.visible = false


func is_elevator_visible() -> bool:
	return _elevator_overlay != null and _elevator_overlay.visible


func is_secret_unlocked() -> bool:
	return _elevator_unlocked


func secret_button_enabled() -> bool:
	return _elevator_secret_button != null and not _elevator_secret_button.disabled


func elevator_hint_visible() -> bool:
	return _elevator_hint != null and _elevator_hint.visible


func _on_secret_pressed() -> void:
	if _elevator_unlocked:
		elevator_floor_selected.emit(FLOOR_SECRET)


## Геймпад на лифте: направления переключают фокус, A/Cross нажимает кнопку в
## фокусе. Клавиши [1]/[2] и Esc обрабатывает main.gd, чтобы выбор не зависел
## от того, оказался ли фокус на кнопке.
func _unhandled_input(event: InputEvent) -> void:
	if not is_elevator_visible():
		return
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		get_viewport().set_input_as_handled()
		_move_elevator_focus()
		return
	if event.is_action_pressed("ui_accept") or _is_joy_button(event, JOY_BUTTON_A):
		var focus := get_viewport().gui_get_focus_owner()
		if focus == _elevator_secret_button:
			get_viewport().set_input_as_handled()
			_on_secret_pressed()
		elif focus is Button:
			get_viewport().set_input_as_handled()
			(focus as Button).pressed.emit()


func _move_elevator_focus() -> void:
	var floor2 := _elevator_overlay.find_child("Floor2Button", true, false) as Control
	if floor2 == null:
		return
	var current := get_viewport().gui_get_focus_owner()
	var target: Control = _elevator_secret_button if current != _elevator_secret_button else floor2
	if target == _elevator_secret_button and _elevator_secret_button.disabled:
		target = floor2
	target.grab_focus()


func _is_joy_button(event: InputEvent, button: int) -> bool:
	return event is InputEventJoypadButton \
		and (event as InputEventJoypadButton).button_index == button


func _pulse_secret_button() -> void:
	if _elevator_secret_button == null:
		return
	var wave := 0.5 + 0.5 * sin(TAU * fmod(_beat_time, BEAT_PERIOD * 2.0) / (BEAT_PERIOD * 2.0))
	_elevator_secret_button.modulate = Color(1.0, 1.0, 1.0).lerp(COLOR_WARM, 0.25 * wave)


func hide_complete() -> void:
	_complete_overlay.visible = false


func is_complete_visible() -> bool:
	return _complete_overlay.visible
