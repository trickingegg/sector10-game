extends Node

## Headless-проверки нарративной системы: данные, комикс, NarrationBox,
## тосты/барки и интеграция с main. Старые тесты (stage2–stage4) не правим.

const MAIN_SCENE := "res://scenes/main/main.tscn"
const COMIC_SCENE := "res://scenes/comic_player.tscn"
const NARRATION_SCENE := "res://scenes/ui/narration_box.tscn"

var _checks := 0
var _failures := 0


func _ready() -> void:
	print("=== Sector-10: нарратив (комикс, интро, тосты, барки) ===")
	_check_narrative_data()
	_check_barks_data()
	_check_comic_data()
	_check_proto_dialogues()
	await _check_dialogue_layout()
	await _check_comic_direct()
	await _check_narration_direct()
	await _check_main_flow()
	print("---")
	if _failures == 0:
		print("ИТОГ: %d проверок пройдено" % _checks)
	else:
		printerr("ИТОГ: %d из %d проверок провалено" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------ данные

func _check_narrative_data() -> void:
	print("-- narrative.json --")
	var db := NarrativeData.load_json(NarrativeData.NARRATIVE_PATH)
	_check("narrative.json читается", not db.is_empty())
	_check("narrative.json: 10 уровней", db.size() == 10)
	var all_present := true
	for i in range(1, 11):
		var level_id := "level_%02d" % i
		if not db.has(level_id):
			all_present = false
	_check("narrative.json: level_01…level_10 на месте", all_present)
	_check("level_02: entry_toast",
		NarrativeData.has_level_block(db, "level_02", "entry_toast"))
	_check("level_02: intercom_1 и intercom_2",
		NarrativeData.has_level_block(db, "level_02", "intercom_1")
		and NarrativeData.has_level_block(db, "level_02", "intercom_2"))
	_check("level_03: intro из 2 реплик",
		NarrativeData.level_lines(db, "level_03", "intro").size() == 2)
	_check("level_01 без intro", not NarrativeData.has_level_block(db, "level_01", "intro"))
	_check("level_06 без intro", not NarrativeData.has_level_block(db, "level_06", "intro"))
	_check("level_10: intro из 2 реплик",
		NarrativeData.level_lines(db, "level_10", "intro").size() == 2)
	var empty_lines := false
	for raw_key in db.keys():
		var level_id: String = raw_key
		for raw_block in (db[level_id] as Dictionary).keys():
			var block := NarrativeData.level_entry(db[level_id], str(raw_block))
			for raw_line in NarrativeData.lines(block):
				var line: Dictionary = raw_line
				if str(line.get("text", "")).is_empty() or str(line.get("who", "")).is_empty():
					empty_lines = true
	_check("narrative.json: у всех реплик есть who и text", not empty_lines)
	_check("цвет Алисы #00E5FF", NarrativeData.speaker_color("alice") == Color("#00E5FF"))
	_check("цвет КУРЬЕРА #FF2E43", NarrativeData.speaker_color("courier") == Color("#FF2E43"))
	_check("неизвестный говорящий — оранжевый по умолчанию",
		NarrativeData.speaker_color("nobody") == NarrativeData.DEFAULT_COLOR)


func _check_barks_data() -> void:
	print("-- barks.json --")
	var barks := NarrativeData.load_json(NarrativeData.BARKS_PATH)
	_check("barks.json: 8 ключей", barks.size() == 8)
	var expected := [
		"restart_floor1", "restart_floor2", "restart_floor3",
		"drywall", "heater", "jam", "cold_delivery", "hot_delivery",
	]
	for raw_key in expected:
		var key: String = raw_key
		var entries = barks.get(key, [])
		var ok := typeof(entries) == TYPE_ARRAY and not (entries as Array).is_empty()
		if ok:
			var line: Dictionary = NarrativeData.pick(entries)
			ok = not line.is_empty() and not NarrativeData.line_text(line).is_empty()
		_check("barks: %s — непустой текст" % key, ok)


func _check_comic_data() -> void:
	print("-- data/comics/intro.json --")
	var db := NarrativeData.load_json(NarrativeData.COMIC_PATH)
	var raw_pages = db.get("pages", [])
	var pages: Array = raw_pages if typeof(raw_pages) == TYPE_ARRAY else []
	_check("intro.json: 4 страницы по 2 кадра", pages.size() == 4)
	var indices: Array[int] = []
	var texts_ok := true
	var plaques_total := 0
	var hooks_ok := true
	for raw_page in pages:
		var page: Dictionary = raw_page
		if str(page.get("title", "")).is_empty():
			texts_ok = false
		var raw_panels = page.get("panels", [])
		if typeof(raw_panels) != TYPE_ARRAY:
			texts_ok = false
			continue
		for raw_panel in raw_panels:
			var panel: Dictionary = raw_panel
			indices.append(int(panel.get("index", 0)))
			if str(panel.get("title", "")).is_empty():
				texts_ok = false
			# Хуки под музыку/озвучку: ключи обязаны существовать.
			if not panel.has("voice_id") or not panel.has("sfx_id"):
				hooks_ok = false
			var raw_steps = panel.get("steps", [])
			if typeof(raw_steps) != TYPE_ARRAY or (raw_steps as Array).is_empty():
				texts_ok = false
				continue
			for raw_step in raw_steps:
				var step: Dictionary = raw_step
				plaques_total += 1
				if str(step.get("text", "")).is_empty() \
						or str(step.get("speaker", "")).is_empty():
					texts_ok = false
				if not step.has("voice_id") or not step.has("sfx_id"):
					hooks_ok = false
	var ordered := indices.size() == 8
	for i in range(indices.size()):
		if indices[i] != i + 1:
			ordered = false
	_check("intro.json: 8 кадров с индексами 1..8", ordered)
	_check("intro.json: у страниц и кадров есть заголовки и текст", texts_ok)
	_check("intro.json: шагов-реплик не меньше 8", plaques_total >= 8)
	_check("intro.json: у кадров и шагов есть хуки voice_id/sfx_id", hooks_ok)


func _check_proto_dialogues() -> void:
	print("-- proto_dialogues.json (не тронут) --")
	var db := NarrativeData.load_json("res://data/dialogues/proto_dialogues.json")
	_check("proto_dialogues: только level_01 и level_06",
		db.size() == 2 and db.has("level_01") and db.has("level_06"))


# ----------------------------------------------------- геометрия диалогов

## Общая вёрстка обеих панелей: на любом окне и любой длине реплики
## портрет целиком внутри панели, а текст влезает в отведённую ему высоту.
func _check_dialogue_layout() -> void:
	print("-- DialogueLayout: единая геометрия --")
	var packed := load("res://scenes/ui/dialogue_box.tscn") as PackedScene
	if packed == null:
		_fail("диалоги: сцена для проверки геометрии загружена")
		return
	var box: DialogueBox = packed.instantiate()
	add_child(box)
	var panel := box.get_node("Root/Panel") as PanelContainer
	var text_label := box.get_node("Root/Panel/Inner/TextLabel") as Label
	var short_text := "Пицца стынет."
	var long_text := "Так-так-так... Камеры не врут. Ты реально заехал в карантинную зону " \
		+ "на моём экспериментальном магнитном погрузчике?! Входная дверь заблокировалась. " \
		+ "На полу плазма. В заказе написано: доставить лично в руки в Сектор-10."
	var sizes: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]
	var fit_ok := true
	var grows := true
	var inside_ok := true
	var clear_ok := true
	for raw_size in sizes:
		var viewport_size: Vector2 = raw_size
		var short_content := DialogueLayout.apply(panel, viewport_size,
			short_text, DialogueBox.TEXT_FONT_SIZE)
		var short_h := panel.offset_bottom - panel.offset_top
		DialogueLayout.apply(panel, viewport_size, long_text, DialogueBox.TEXT_FONT_SIZE)
		var long_h := panel.offset_bottom - panel.offset_top
		var pad := DialogueLayout.style_pad(panel)
		var block := DialogueLayout.block_side(short_content.x)
		var margin := DialogueLayout.text_margin(short_content.x, block)
		var inner_w := maxf(short_content.x - 2.0 * margin, 1.0)
		var text_h := DialogueLayout.text_height(long_text, inner_w,
			DialogueBox.TEXT_FONT_SIZE)
		# Текст, имя и подсказка обязаны поместиться внутри панели.
		var needed := pad + DialogueLayout.NAME_LINE_H + DialogueLayout.GAP \
			+ text_h + DialogueLayout.HINT_LINE_H
		if needed > long_h + 1.0:
			fit_ok = false
		# Портрет — квадрат внутри содержимого панели.
		if block > short_content.y + 1.0:
			inside_ok = false
		# Поле текста шире портрета: реплика не налезает на фото.
		if margin < block:
			clear_ok = false
		# Длинная реплика не может дать панель ниже короткой, даже если
		# высоту задаёт квадратный портрет, а не текст.
		if long_h < short_h:
			grows = false
	_check("диалоги: длинная реплика не выходит за панель на всех окнах", fit_ok)
	_check("диалоги: портрет влезает в панель по высоте", inside_ok)
	_check("диалоги: панель не ужимается под длинную реплику", grows)
	_check("диалоги: текст не налезает на портреты", clear_ok)
	_check("диалоги: поле текста применяется к метке",
		text_label.offset_left > 0.0)
	box.queue_free()
	await get_tree().process_frame


# -------------------------------------------------------------- ComicPlayer

func _check_comic_direct() -> void:
	print("-- ComicPlayer --")
	var packed := load(COMIC_SCENE) as PackedScene
	_check("comic_player.tscn загружена", packed != null)
	if packed == null:
		return
	var comic: ComicPlayer = packed.instantiate()
	add_child(comic)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("комикс: 8 кадров на 4 страницах",
		comic.panel_count() == 8 and comic.page_count() == 4)
	_check("комикс: до play() не играет", not comic.is_playing())
	_check("комикс: шагов больше, чем кадров (база + слои)",
		comic.step_count() > comic.panel_count())

	var flags: Array = []
	var step_events: Array = []
	comic.finished.connect(func(skipped: bool) -> void: flags.append(skipped))
	comic.step_started.connect(
		func(page: int, panel: int, step: int, data: Dictionary) -> void:
			step_events.append([page, panel, step, data]))

	# Кадр: шаг 0 — базовая картинка без текста, дальше слои с репликами.
	var panel0 := comic.panel_steps(0, 0)
	_check("комикс: кадр 1 — база и хотя бы два слоя", panel0.size() >= 3)
	var base_step: Dictionary = panel0[0]
	_check("комикс: шаг 0 — базовая картинка без текста",
		str(base_step.get("text", "")).is_empty()
			and not str(base_step.get("image", "")).is_empty())
	var no_ui_bubbles := true
	for raw_step in panel0:
		var step: Dictionary = raw_step
		if str(step.get("kind", "")) == "description":
			no_ui_bubbles = false
	_check("комикс: описание сцены не выводится шагом", no_ui_bubbles)

	# Текст накапливается по слоям: каждый следующий длиннее и начинается с прежнего.
	var grows := true
	var previous := ""
	for i in range(1, panel0.size()):
		var step: Dictionary = panel0[i]
		var text := str(step.get("text", ""))
		if text.is_empty():
			grows = false
		if not previous.is_empty() and not text.begins_with(previous):
			grows = false
		previous = text
	_check("комикс: текст реплики дописывается слой за слоем", grows)
	# Реплика-цитата «…«ЭЙ! СТОЯТЬ!»…» остаётся одним слоем над базой.
	var panel6 := comic.panel_steps(3, 0)
	_check("комикс: кадр 7 — база и один слой с цитатой", panel6.size() == 2)
	var hooks_ok := true
	for raw_step in panel0:
		var step: Dictionary = raw_step
		if not step.has("voice_id") or not step.has("sfx_id") \
				or not step.has("bgm_hint"):
			hooks_ok = false
	_check("комикс: шаг несёт voice_id, sfx_id и bgm_hint", hooks_ok)
	_check("комикс: у страницы есть раскладка из пресета",
		comic.page_layout(0) == "side_by_side" and comic.page_layout(2) == "max_payne_mix")

	# Первые семь кадров имеют арт-файлы, а не заглушку (8-й пока заглушка).
	var art_ready := true
	for raw_step in panel0:
		var step: Dictionary = raw_step
		var img := str(step.get("image", ""))
		if img.is_empty() or not ResourceLoader.exists(img):
			art_ready = false
	_check("комикс: картинки-слои кадра 1 найдены в папке арта", art_ready)

	comic.play()
	_check("комикс: play() запускает с первого кадра",
		comic.is_playing() and comic.visible_panels() == 1)
	_check("комикс: на старте раскрыт шаг 1", comic.current_step() == 1)
	_check("комикс: step_started сработал на первый шаг", step_events.size() == 1)

	var before_step := comic.current_step()
	var before_panels := comic.visible_panels()
	comic.advance()
	_check("комикс: advance() внутри кадра двигает шаг, а не кадр",
		comic.current_step() == before_step + 1
		and comic.visible_panels() == before_panels
		and comic.current_panel() == 0)
	_check("комикс: step_started на новом шаге", step_events.size() == 2)

	# Догоняем шаги первого кадра до перехода на второй.
	_advance_until_panel(comic, 2)
	_check("комикс: после шагов кадра 1 открылся кадр 2",
		comic.visible_panels() == 2 and comic.current_panel() == 1
		and comic.current_step() == 1)

	# Страниц четыре, по два кадра: 3, 5 и 7 — первые кадры новых страниц.
	_advance_until_panel(comic, 3)
	_check("комикс: переход на вторую страницу после 2 кадров",
		comic.page_index() == 1 and comic.visible_panels() == 3)
	_advance_until_panel(comic, 5)
	_check("комикс: переход на третью страницу после 4 кадров",
		comic.page_index() == 2 and comic.visible_panels() == 5)
	_advance_until_panel(comic, 7)
	_check("комикс: переход на четвёртую страницу после 6 кадров",
		comic.page_index() == 3 and comic.visible_panels() == 7)
	_advance_until_panel(comic, 8)
	_check("комикс: все 8 кадров", comic.visible_panels() == 8)
	# Последний кадр открыт, но его шаги ещё не все — добиваем до конца.
	_advance_until_all_steps(comic)
	_check("комикс: все шаги раскрыты",
		comic.steps_visible() == comic.step_count())
	_check("комикс: step_started на каждый шаг",
		step_events.size() == comic.step_count())
	_check("комикс: комикс ещё не закрыт после последнего шага", comic.is_playing())

	comic.advance()
	await get_tree().create_timer(0.5).timeout
	_check("комикс: досмотрен до конца (finished(false))",
		not comic.is_playing() and flags.size() == 1 and flags[0] == false)

	comic.play()
	_check("комикс: повторный play()", comic.is_playing() and comic.visible_panels() == 1)
	_check("комикс: повторный play() сбрасывает шаг", comic.current_step() == 1)
	await get_tree().process_frame
	await get_tree().process_frame
	# Видимость кадров меняет их минимальные размеры — даём layout устояться.
	await get_tree().create_timer(0.25).timeout

	# Вёрстка: кадры изолированы и не вылезают за страницу.
	var geometry := _comic_geometry(comic)
	_check("вёрстка: страница и кадры режут содержимое (clip_contents)",
		bool(geometry.get("clip", false)))
	_check("вёрстка: кадры не перекрываются",
		int(geometry.get("overlaps", -1)) == 0)
	_check("вёрстка: кадры не выходят за страницу",
		int(geometry.get("outside", -1)) == 0)
	_check("вёрстка: у кадров есть внутренние отступы и они крупные",
		bool(geometry.get("sized", false)))
	_check("вёрстка: арт заполняет кадр без пустых полей",
		bool(geometry.get("fills", false)))
	_check("комикс: в кадре только картинки-слои, без UI-облачков",
		_no_ui_bubbles_in_frames(comic))

	await _check_comic_geometry_stability()

	# Пауза перед новым кадром: последний шаг кадра не открывает следующий
	# кадр мгновенно — ждём PANEL_HOLD секунд, и клик прерывает ожидание.
	comic.play()
	await get_tree().process_frame
	var steps_in_panel := comic.current_panel_steps()
	for i in range(steps_in_panel):
		comic.advance()
	_check("комикс: после последнего шага кадра ждём, а не открываем следующий",
		comic.is_awaiting_panel() and comic.visible_panels() == 1)
	_check("комикс: ожидание подкреплено таймером PANEL_HOLD",
		comic.get("_hold_tween") != null)
	comic.advance()
	_check("комикс: клик во время ожидания открывает следующий кадр",
		comic.visible_panels() == 2 and not comic.is_awaiting_panel())

	comic.skip()
	await get_tree().create_timer(0.4).timeout
	_check("комикс: skip() даёт finished(true)",
		flags.size() == 2 and flags[1] == true)

	comic.queue_free()
	await get_tree().process_frame


## В кадрах не должно быть панелей-облачков: только TexturedRect-слои.
func _no_ui_bubbles_in_frames(comic: ComicPlayer) -> bool:
	var page_host := comic.get_node("Root/Stage/PageHost") as Control
	if page_host == null:
		return false
	for page_node in page_host.get_children():
		var page := page_node as Control
		if page == null or not page.visible:
			continue
		for frame_node in _page_frames(page):
			var frame := frame_node as Control
			var art := _frame_art(frame)
			if art == null:
				return false
			for child in art.get_children():
				if child is PanelContainer:
					return false
				var rect := child as TextureRect
				if rect == null:
					return false
	return true


## Геометрия не должна «догонять» layout: при пошаговом раскрытии слоёв
## кадры остаются на своих местах, а высота арта не меняется.
func _check_comic_geometry_stability() -> void:
	print("-- ComicPlayer: стабильность сетки --")
	var packed := load(COMIC_SCENE) as PackedScene
	if packed == null:
		_fail("комикс: сцена для проверки стабильности загружена")
		return
	var comic: ComicPlayer = packed.instantiate()
	add_child(comic)
	await get_tree().process_frame
	await get_tree().process_frame
	comic.play()
	# Кадр проявляется твином PANEL_FADE — без паузы он ещё прозрачен.
	await get_tree().create_timer(ComicPlayer.PANEL_FADE + 0.15).timeout

	var start := _comic_frame_state(comic)
	# Кадры выезжают по очереди: на старте открыт и виден только первый.
	_check("комикс: на старте виден только первый кадр страницы",
		int(start.get("count", 0)) == 2
			and int(start.get("visible", 0)) == 1)
	var arts: Array = start.get("arts", [])
	var arts_sane := not arts.is_empty()
	for raw in arts:
		if float(raw) < 200.0:
			arts_sane = false
	_check("комикс: у открытого кадра крупная область арта", arts_sane)

	# Шагаем внутри первого кадра: кадр не должен ни сдвигаться, ни менять
	# размер арта, пока выехал только он.
	var boxes_changed := false
	var arts_changed := false
	var guard := 0
	while comic.visible_panels() < 2 and comic.is_playing() and guard < 100:
		comic.advance()
		await get_tree().create_timer(0.05).timeout
		# Второй кадр выехал — его появление и есть ожидаемое изменение.
		if comic.visible_panels() >= 2:
			break
		var now := _comic_frame_state(comic)
		if now.get("boxes", []) != start.get("boxes", []):
			boxes_changed = true
		if now.get("arts", []) != start.get("arts", []):
			arts_changed = true
		guard += 1
	_check("комикс: смена слоёв не сдвигает кадр",
		not boxes_changed and guard > 0)
	_check("комикс: смена слоёв не сжимает арт", not arts_changed)

	comic.queue_free()
	await get_tree().process_frame


## Позиции и размеры кадров видимой страницы + высоты их областей арта.
func _comic_frame_state(comic: ComicPlayer) -> Dictionary:
	var state := {"boxes": [], "arts": [], "count": 0, "visible": 0}
	var page_host := comic.get_node("Root/Stage/PageHost") as Control
	if page_host == null:
		return state
	for page_node in page_host.get_children():
		var page := page_node as Control
		if page == null or not page.visible:
			continue
		var boxes: Array = state["boxes"]
		var arts: Array = state["arts"]
		for frame_node in _page_frames(page):
			var frame := frame_node as Control
			if frame == null:
				continue
			state["count"] = int(state["count"]) + 1
			# Кадры, ещё не вступившие в игру, прозрачны: место в раскладке они
			# держат, но показанными не считаются.
			if frame.modulate.a <= 0.01:
				continue
			state["visible"] = int(state["visible"]) + 1
			boxes.append(frame.position)
			boxes.append(frame.size)
			arts.append(_comic_art_height(frame))
	return state


## Высота области арта внутри карточки: первый Control внутри MarginContainer.
func _comic_art_height(frame: Control) -> float:
	var art := _frame_art(frame)
	return art.size.y if art != null else -1.0


## Крутим advance(), пока не откроется нужное число кадров.
func _advance_until_panel(comic: ComicPlayer, target: int) -> void:
	var guard := 0
	while comic.visible_panels() < target and comic.is_playing() and guard < 200:
		comic.advance()
		guard += 1


## Добиваем шаги последнего кадра, не закрывая комикс.
func _advance_until_all_steps(comic: ComicPlayer) -> void:
	var guard := 0
	while comic.steps_visible() < comic.step_count() and comic.is_playing() and guard < 200:
		comic.advance()
		guard += 1


## Геометрия видимой страницы: пересечения, выход за страницу, заполнение арта.
## Скрытые страницы не проходят layout, поэтому их не трогаем.
func _comic_geometry(comic: ComicPlayer) -> Dictionary:
	var result := {"clip": true, "overlaps": 0, "outside": 0,
		"sized": true, "fills": true, "art_ratio": 0.0}
	var page_host := comic.get_node("Root/Stage/PageHost") as Control
	if page_host == null:
		result["clip"] = false
		return result
	for page_node in page_host.get_children():
		var page := page_node as Control
		if page == null or not page.visible:
			continue
		result["clip"] = bool(result["clip"]) and page.clip_contents
		var frames := _page_frames(page)
		if frames.is_empty():
			continue
		var rects: Array = []
		for frame_node in frames:
			var frame := frame_node as Control
			if frame == null or not frame.visible:
				continue
			result["clip"] = bool(result["clip"]) and frame.clip_contents
			rects.append(frame.get_global_rect())
			if frame.size.x < 200.0 or frame.size.y < 120.0:
				result["sized"] = false
			# Арт заполняет карточку: разница между рамкой и артом — только
			# внутренние отступы, поэтому «полос» на экране нет.
			var art := _frame_art(frame)
			if art == null or art.size.x <= 1.0 or art.size.y <= 1.0:
				result["fills"] = false
				continue
			result["art_ratio"] = art.size.x / art.size.y
			if art.size.x < frame.size.x - 40.0 or art.size.y < frame.size.y - 40.0:
				result["fills"] = false
		var page_rect := page.get_global_rect()
		for i in range(rects.size()):
			if not _rect_inside(rects[i], page_rect):
				result["outside"] = int(result["outside"]) + 1
			for j in range(i + 1, rects.size()):
				if _rects_overlap(rects[i], rects[j]):
					result["overlaps"] = int(result["overlaps"]) + 1
	return result


## Кадры страницы: строки Layout → RowN → PanelContainer.
func _page_frames(page: Control) -> Array:
	var out: Array = []
	for child in page.get_children():
		if not (child is MarginContainer):
			continue
		for layout in child.get_children():
			if not (layout is VBoxContainer):
				continue
			for row in layout.get_children():
				for frame in row.get_children():
					if frame is PanelContainer:
						out.append(frame)
	return out


## Арт внутри карточки кадра.
func _frame_art(frame: Control) -> Control:
	for margin in frame.get_children():
		for art in margin.get_children():
			var control := art as Control
			if control != null:
				return control
	return null


## Перекрытие «по-настоящему»: касание из-за пиксельного округления не считаем.
func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	const EPS := 2.0
	var overlap_x := minf(a.end.x, b.end.x) - maxf(a.position.x, b.position.x)
	var overlap_y := minf(a.end.y, b.end.y) - maxf(a.position.y, b.position.y)
	return overlap_x > EPS and overlap_y > EPS


## «Внутри страницы» с допуском 2 px на пиксельное округление layout.
func _rect_inside(inner: Rect2, outer: Rect2) -> bool:
	const EPS := 2.0
	return inner.position.x >= outer.position.x - EPS \
		and inner.position.y >= outer.position.y - EPS \
		and inner.end.x <= outer.end.x + EPS \
		and inner.end.y <= outer.end.y + EPS


# ----------------------------------------------------------- NarrationBox

func _check_narration_direct() -> void:
	print("-- NarrationBox --")
	var packed := load(NARRATION_SCENE) as PackedScene
	_check("narration_box.tscn загружена", packed != null)
	if packed == null:
		return
	var box: NarrationBox = packed.instantiate()
	add_child(box)
	await get_tree().process_frame
	_check("нарратив: база текстов загружена", box.db().size() == 10)
	_check("нарратив: у level_01 нет intro", not box.has_intro("level_01"))
	_check("нарратив: у level_02 есть интерком", box.has_intercom("level_02"))
	_check("нарратив: show_intro(level_03)", box.show_intro("level_03"))
	_check("нарратив: интро открыто на 2 реплики",
		box.is_open() and box.mode() == NarrationBox.MODE_INTRO and box.line_count() == 2)
	await _check_narration_geometry(box)
	_advance_line(box)
	_advance_line(box)
	_check("нарратив: интро закрылось после последней реплики", not box.is_open())

	_check("нарратив: open_intercom(level_02, 1)",
		box.open_intercom("level_02", 1) and box.line_count() == 2)
	var first := NarrativeData.line_text(box.current_line())
	box.toggle_intercom("level_02")
	var second := NarrativeData.line_text(box.current_line())
	_check("нарратив: [L] переключил на intercom_2",
		box.mode() == NarrationBox.MODE_INTERCOM and not second.is_empty() and second != first)
	box.toggle_intercom("level_02")
	var third := NarrativeData.line_text(box.current_line())
	_check("нарратив: [L] вернул на intercom_1", third == first)
	box.close()
	_check("нарратив: close() закрывает панель", not box.is_open())

	box.queue_free()
	await get_tree().process_frame


## Одна реплика: первое нажатие допечатывает, второе листает дальше/закрывает.
func _advance_line(box: NarrationBox) -> void:
	box.advance()
	box.advance()


## Общая вёрстка интро/интеркома: панель растянута под реплику, портреты
## квадратные и целиком внутри рамки, текст не выходит за панель.
func _check_narration_geometry(box: NarrationBox) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := box.get_node("Root/Panel") as Control
	var left_block := box.get_node("Root/Panel/Inner/LeftBlock") as Control
	var left_portrait := box.get_node("Root/Panel/Inner/LeftBlock/Portrait") as Control
	var right_portrait := box.get_node("Root/Panel/Inner/RightBlock/Portrait") as Control
	var text_label := box.get_node("Root/Panel/Inner/TextLabel") as Control
	var panel_rect := panel.get_global_rect()
	_check("вёрстка нарратива: панель вмещает оба портрета",
		panel_rect.encloses(left_portrait.get_global_rect())
			and panel_rect.encloses(right_portrait.get_global_rect()))
	_check("вёрстка нарратива: портрет квадратный",
		left_portrait.size.x > 16.0
			and absf(left_portrait.size.x - left_portrait.size.y) < 2.0)
	_check("вёрстка нарратива: текст реплики внутри панели",
		panel_rect.encloses(text_label.get_global_rect()))
	_check("вёрстка нарратива: панель внутри окна",
		box.get_viewport().get_visible_rect().encloses(panel_rect))
	_check("вёрстка нарратива: подписей под портретами нет",
		left_block.get_node_or_null("Name") == null)


# ------------------------------------------------------------------- main

func _check_main_flow() -> void:
	print("-- main: комикс, интро, тост, барки, гейты --")
	var packed := load(MAIN_SCENE) as PackedScene
	_check("main.tscn загружена", packed != null)
	if packed == null:
		return
	var main := packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var start: StartScreen = main.get_node("StartScreen")
	var box: DialogueBox = main.get_node("DialogueBox")
	var comic: ComicPlayer = main.get_node("ComicPlayer")
	var narration: NarrationBox = main.get_node("NarrationBox")
	var toast: CornerToast = main.get_node("CornerToast")
	var bark: CornerToast = main.get_node("BarkToast")
	var audio: AudioManager = main.get_node("AudioManager")
	var sim: GridSimulator = main.get("_sim")
	_check("main: узлы комикса и нарратива на месте",
		comic != null and narration != null and toast != null and bark != null)
	_check("main: до PLAY комикс не идёт", not comic.is_playing())
	if sim == null:
		_fail("main: симулятор создан")
		main.queue_free()
		await get_tree().process_frame
		return

	# 1. PLAY → комикс поверх уже открытого диалога level_01; Esc убирает комикс.
	start.press_play()
	await get_tree().process_frame
	_check("main: PLAY запускает комикс", comic.is_playing())
	_check("main: под комиксом открыт диалог level_01",
		box.is_open() and box.current_key() == "level_01")
	var hud: GameHUD = main.get_node("HUD")
	_check("main: открытый диалог скрывает HUD", not hud.visible)
	comic.skip()
	await get_tree().create_timer(0.35).timeout
	_check("main: Esc/Start закрыл комикс", not comic.is_playing())
	_check("main: диалог level_01 остался открыт", box.is_open())
	box.skip()
	await get_tree().process_frame
	_check("main: после диалога HUD снова виден", hud.visible)
	_check("main: подпись куратора под фото не показывается",
		not (hud.get_node("Root/LevelLabel") as Label).visible)

	# 2. level_03: intro с паузой, музыка не глушится, ввод заблокирован.
	main.call("_load_level", LevelRegistry.index_of("level_03"))
	await get_tree().process_frame
	_check("main: level_03 открывает intro",
		narration.is_open() and narration.mode() == NarrationBox.MODE_INTRO
		and narration.line_count() == 2)
	_check("main: intro не глушит музыку", audio.current_cutoff() > 5000.0)
	var intro_sim: GridSimulator = main.get("_sim")
	_check("main: при intro прямой ход не проходит", _move_blocked(main, intro_sim))
	narration.close()
	await get_tree().process_frame
	_check("main: intro закрыт", not narration.is_open())

	# 3. level_02: тост входа виден и не останавливает игру.
	main.call("_load_level", LevelRegistry.index_of("level_02"))
	await get_tree().create_timer(0.25).timeout
	_check("main: тост входа на level_02 виден", toast.is_visible_now())
	var toast_text: String = (toast.get_node("Root/Holder/Row/Column/Text") as Label).text
	_check("main: текст тоста непустой", not toast_text.is_empty())
	var toast_sim: GridSimulator = main.get("_sim")
	_check("main: тост не останавливает симулятор",
		toast_sim != null and toast_sim.status == GridSimulator.Status.PLAYING)
	_check("main: при тосте narратив закрыт", not narration.is_open())

	# 4. Барки: показ, повторный вызов в кулдауне, hide_now.
	main.call("_bark", "jam")
	await get_tree().create_timer(0.2).timeout
	_check("main: барк «jam» показан", bark.is_visible_now())
	var bark_text: String = (bark.get_node("Root/Holder/Row/Column/Text") as Label).text
	_check("main: текст барка непустой", not bark_text.is_empty())
	main.call("_bark", "heater")
	await get_tree().create_timer(0.1).timeout
	var bark_text2: String = (bark.get_node("Root/Holder/Row/Column/Text") as Label).text
	_check("main: кулдаун 25 с не даёт второй барк", bark_text2 == bark_text)
	bark.hide_now()
	_check("main: hide_now() убирает барк", not bark.is_visible_now())

	# 5. Интерком [L]: low-pass < 2000 Гц, после закрытия — обратно.
	main.call("_load_level", LevelRegistry.index_of("level_05"))
	await get_tree().process_frame
	_check("main: level_05 открывает intro", narration.is_open())
	narration.close()
	await get_tree().process_frame
	main.call("_show_dialogue_for_current")
	await get_tree().create_timer(0.45).timeout
	_check("main: [L] открывает интерком level_05",
		narration.is_open() and narration.mode() == NarrationBox.MODE_INTERCOM)
	_check("main: интерком глушит музыку",
		audio.is_intercom_filter_active() and audio.current_cutoff() < 2000.0)
	narration.close()
	await get_tree().process_frame
	_check("main: после интеркома музыка вернулась", audio.current_cutoff() > 15000.0)

	# 6. Загрузка уровня при включённом low-pass не оставляет фильтр залипшим.
	main.call("_show_dialogue_for_current")
	await get_tree().create_timer(0.4).timeout
	_check("main: low-pass включён повторно", audio.is_intercom_filter_active())
	main.call("_load_level", LevelRegistry.index_of("level_04"))
	await get_tree().process_frame
	_check("main: загрузка уровня сбрасывает low-pass",
		not audio.is_intercom_filter_active() and audio.current_cutoff() > 15000.0)

	# 7. Победа на V: сначала стыковой комикс floor2, затем лифт.
	main.call("_load_level", LevelRegistry.index_of("level_05"))
	await get_tree().process_frame
	narration.close()
	main.call("_advance_level")
	await get_tree().process_frame
	_check("main: после V запускается стыковой комикс floor2",
		comic.is_playing() and comic.comic_id() == "floor2"
			and comic.page_count() >= 1 and comic.panel_count() >= 2)
	comic.skip()
	await get_tree().create_timer(0.5).timeout
	_check("main: после floor2 открылся лифт", hud.is_elevator_visible())
	hud.hide_elevator()
	# Повторный вызов не показывает комикс второй раз — сразу лифт.
	main.call("_advance_level")
	await get_tree().process_frame
	_check("main: floor2 показывается один раз за сессию",
		not comic.is_playing() and hud.is_elevator_visible())
	hud.hide_elevator()

	# 8. Победа на X: сначала финальный комикс, затем экран «Демо пройдено».
	main.call("_load_level", LevelRegistry.index_of("level_10"))
	await get_tree().process_frame
	narration.close()
	main.call("_advance_level")
	await get_tree().process_frame
	_check("main: после X запускается финальный комикс",
		comic.is_playing() and comic.comic_id() == "finale"
			and comic.panel_count() >= 3)
	_check("main: экран финала ещё не показан под комиксом",
		not hud.is_complete_visible())
	comic.skip()
	await get_tree().create_timer(0.5).timeout
	_check("main: после финального комикса показан экран «Демо пройдено»",
		hud.is_complete_visible())

	main.queue_free()
	await get_tree().process_frame


## Прямой вызов _unhandled_input с ходом не должен менять состояние при оверлее.
func _move_blocked(main: Node, sim: GridSimulator) -> bool:
	if sim == null:
		return false
	var before := sim.get_state_key()
	var moves := int(main.get("_session_moves"))
	main.call("_unhandled_input", _action_event("move_right"))
	return sim.get_state_key() == before and int(main.get("_session_moves")) == moves


func _action_event(action: String) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("   OK   %s" % label)
	else:
		_fail(label)


func _fail(label: String) -> void:
	_failures += 1
	printerr("   FAIL %s" % label)
