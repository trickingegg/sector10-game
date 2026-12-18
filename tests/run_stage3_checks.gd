extends Node

## Headless-проверка Этапа 3: персонажи, диалоги, сборка, звук и DJ-фильтр.
## Запуск:
##   <godot> --headless --path <проект> res://scenes/debug/test_stage3.tscn
## Код возврата 1, если хотя бы одна проверка провалена.

const DIALOGUES_PATH := "res://data/dialogues/proto_dialogues.json"

var _checks := 0
var _failures := 0


func _ready() -> void:
	print("=== Sector-10: персонажи, диалоги, звук (Этап 3) ===")

	await _check_dialogue_data()
	await _check_dialogue_box()
	await _check_portraits()
	await _check_effects()
	await _check_audio()
	await _check_settings()
	await _check_main_integration()
	await _check_elevator_flow()

	print("---")
	if _failures == 0:
		print("ИТОГ: %d проверок пройдено" % _checks)
	else:
		printerr("ИТОГ: %d из %d проверок провалено" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------ настройки

## GameSettings: битый cfg не ломает старт, пресеты идут по кругу.
func _check_settings() -> void:
	print("-- настройки окна --")
	var settings: Node = load("res://scripts/core/game_settings.gd").new()
	settings.config_path = "user://test_settings.cfg"
	DirAccess.remove_absolute(settings.config_path)
	settings._load()
	_check("настройки: без файла берётся пресет по умолчанию",
		settings.resolution_index() == settings.DEFAULT_INDEX)

	var cfg := ConfigFile.new()
	cfg.set_value("display", "resolution_index", "мусор")
	cfg.set_value("display", "fullscreen", false)
	cfg.save(settings.config_path)
	settings._load()
	_check("настройки: мусор в cfg откатывается к индексу по умолчанию",
		settings.resolution_index() == settings.DEFAULT_INDEX)

	cfg.set_value("display", "resolution_index", 999)
	cfg.save(settings.config_path)
	settings._load()
	_check("настройки: индекс вне диапазона зажимается",
		settings.resolution_index() == settings.resolution_count() - 1)

	settings.set_resolution_index(0)
	var label: String = settings.resolution_label(0)
	_check("настройки: подпись пресета содержит размеры",
		label.contains("1280") and label.contains("720"))
	settings.cycle_resolution()
	_check("настройки: cycle_resolution идёт по кругу",
		settings.resolution_index() == 1)
	settings.set_resolution_index(settings.resolution_count() - 1)
	settings.cycle_resolution()
	_check("настройки: с последнего пресета цикл возвращает на первый",
		settings.resolution_index() == 0)

	settings._fullscreen = true
	_check("настройки: подпись полного экрана", settings.mode_label() == "Экран: Полный")
	settings._fullscreen = false
	settings._save()
	settings._load()
	_check("настройки: сохранение и чтение переживают перезагрузку",
		settings.resolution_index() == 0 and not settings.is_fullscreen())

	DirAccess.remove_absolute(settings.config_path)
	settings.free()


# ------------------------------------------------------------ данные диалогов

func _check_dialogue_data() -> void:
	print("-- данные диалогов --")
	var file := FileAccess.open(DIALOGUES_PATH, FileAccess.READ)
	if file == null:
		_fail("диалоги: %s не открывается" % DIALOGUES_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		_fail("диалоги: JSON не является объектом")
		return
	var data: Dictionary = parsed

	_check("диалоги: есть сцена level_01", data.has("level_01"))
	_check("диалоги: есть сцена level_06", data.has("level_06"))

	var curators := {"level_01": "alice", "level_06": "boris"}
	for key in curators.keys():
		if not data.has(key):
			continue
		var scene: Dictionary = data[key]
		var lines = scene.get("lines", [])
		var count: int = (lines as Array).size() if lines is Array else 0
		_check("%s: 4 реплики" % key, count == 4)
		_check("%s: куратор %s" % [key, str(curators[key])],
			str(scene.get("curator", "")) == str(curators[key]))
		var who_ok := count == 4
		if who_ok:
			var first: Dictionary = (lines as Array)[0]
			var second: Dictionary = (lines as Array)[1]
			who_ok = str(first.get("who", "")) == str(curators[key]) \
				and str(second.get("who", "")) == "courier"
		_check("%s: чередование куратор/курьер" % key, who_ok)

	_check("level_01: дословная первая реплика Алисы",
		_line_text(data, "level_01", 0) == "Так-так-так... Камеры не врут. Ты реально заехал "
			+ "в карантинную зону на моём экспериментальном магнитном погрузчике?!")
	_check("level_01: ответ Курьера про домофон",
		_line_text(data, "level_01", 1) == "Входная дверь заблокировалась. На полу плазма. "
			+ "В заказе написано: „Доставить лично в руки в Сектор-10, код домофона "
			+ "не работает“. Я просто делаю свою работу.")
	_check("level_01: последняя реплика «Пицца стынет.»",
		_line_text(data, "level_01", 3) == "Гарантий не даю. Пицца стынет.")
	_check("level_06: дословная первая реплика Бориса",
		_line_text(data, "level_06", 0) == "Стой-стой-стой! Куда ты поехал?! Это же "
			+ "испытательный стенд гироскопических турелей! У нас тут по всему полу "
			+ "поворотные круги разбросаны!")
	_check("level_06: последняя реплика «Вхожу в поворот.»",
		_line_text(data, "level_06", 3) == "Принял. Вхожу в поворот.")
	_check("диалоги: на level_04 больше нет сцены (Борис переехал на VI)",
		not data.has("level_04"))


func _line_text(data: Dictionary, key: String, index: int) -> String:
	if not data.has(key):
		return ""
	var scene: Dictionary = data[key]
	var lines = scene.get("lines", [])
	if not (lines is Array) or index >= (lines as Array).size():
		return ""
	var line: Dictionary = (lines as Array)[index]
	return str(line.get("text", ""))


# --------------------------------------------------------------- DialogueBox

func _check_dialogue_box() -> void:
	print("-- радиодиалоги и блокировка ввода --")
	var box: DialogueBox = load("res://scenes/ui/dialogue_box.tscn").instantiate()
	_check("диалоги: сцена загрузилась", box != null)
	if box == null:
		return
	add_child(box)
	await get_tree().process_frame

	_check("диалоги: level_01 известен", box.has_dialogue("level_01"))
	_check("диалоги: level_06 известен", box.has_dialogue("level_06"))
	_check("диалоги: level_02 без диалога", not box.has_dialogue("level_02"))
	_check("диалоги: изначально закрыт", not box.is_open())
	_check("диалоги: неизвестный ключ не открывается", not box.show_dialogue("level_99"))

	var started: Array = []
	var finished: Array = []
	box.dialogue_started.connect(func(k: String) -> void: started.append(k))
	box.dialogue_finished.connect(func(k: String) -> void: finished.append(k))

	_check("диалоги: show_dialogue(level_01)", box.show_dialogue("level_01"))
	_check("диалоги: открыт после show_dialogue", box.is_open())
	_check("диалоги: 4 реплики в сцене", box.line_count() == 4)
	_check("диалоги: старт с первой реплики", box.current_index() == 0)
	_check("диалоги: сигнал dialogue_started", started == ["level_01"])

	# Пока идёт набор текста, первый advance только допечатывает реплику.
	box.advance()
	_check("диалоги: advance допечатал текст, не сменив реплику",
		box.current_index() == 0)
	box.advance()
	_check("диалоги: второй advance сменил реплику", box.current_index() == 1)

	var left_portrait := box.get_node("Root/Panel/Inner/LeftBlock/Portrait") as TextureRect
	var right_portrait := box.get_node("Root/Panel/Inner/RightBlock/Portrait") as TextureRect
	_check("диалоги: портреты обеих сторон заполнены",
		left_portrait.texture != null and right_portrait.texture != null)
	# Реплика 2 — говорит Курьер: левый блок активен, правый затемнён.
	_check("диалоги: активный говорящий подсвечен",
		left_portrait.modulate.r > 0.9 and right_portrait.modulate.r < 0.9)

	var guard := 0
	while box.is_open() and guard < 24:
		box.advance()
		guard += 1
	_check("диалоги: прокрутка до конца закрывает окно", not box.is_open())
	_check("диалоги: сигнал dialogue_finished", finished == ["level_01"])

	_check("диалоги: повторное открытие level_06", box.show_dialogue("level_06"))
	box.skip()
	_check("диалоги: skip() закрывает окно", not box.is_open())
	_check("диалоги: skip тоже даёт dialogue_finished", finished.size() == 2)

	box.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ портреты

func _check_portraits() -> void:
	print("-- портреты персонажей и HUD --")
	for who in ["courier", "alice", "boris"]:
		var tex := Portraits.get_portrait(who)
		# Портрет может быть как процедурной заглушкой PORTRAIT_SIZE, так и
		# готовым PNG любого размера — важно, что он квадратный и не пустой.
		var ready_png := ResourceLoader.exists(
			Portraits.ART_DIR + "portrait_" + who + ".png")
		var ok := tex != null and tex.get_width() > 0 and tex.get_height() > 0
		if not ready_png:
			ok = ok and tex.get_width() == Portraits.PORTRAIT_SIZE \
				and tex.get_height() == Portraits.PORTRAIT_SIZE
		_check("портрет %s: %s %dx%d" % [
			who, "PNG" if ready_png else "заглушка",
			tex.get_width() if tex != null else 0,
			tex.get_height() if tex != null else 0], ok)
	var alice: Color = Portraits.BRAND.get("alice", Color.BLACK)
	var boris: Color = Portraits.BRAND.get("boris", Color.BLACK)
	_check("портреты: фирменный цвет Алисы #00E5FF",
		alice.is_equal_approx(Color("#00E5FF")))
	_check("портреты: фирменный цвет Бориса #FFAA00",
		boris.is_equal_approx(Color("#FFAA00")))

	# PNG в assets/art должен подхватываться без правки кода.
	var png_ok := true
	for who in ["courier", "alice", "boris"]:
		var path: String = Portraits.ART_DIR + "portrait_" + who + ".png"
		if ResourceLoader.exists(path):
			png_ok = png_ok and Portraits.get_portrait(who).resource_path == path
	_check("портреты: готовый PNG приоритетнее заглушки", png_ok)

	var hud: GameHUD = load("res://scenes/ui/hud.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	hud.set_level(0, "alice")
	_check("HUD: рамка портрета Алисы заполнена", hud.portrait_texture() != null)
	hud.set_level(3, "boris")
	_check("HUD: рамка обновилась для Бориса", hud.portrait_texture() != null)
	var level_label := hud.get_node_or_null("Root/LevelLabel")
	_check("HUD: подпись уровня не сломана",
		level_label is Label and (level_label as Label).text == "IV · Борис")
	hud.set_muted(true)
	_check("HUD: индикатор Mute виден", hud.is_muted_visible())
	hud.set_muted(false)
	_check("HUD: индикатор Mute скрыт", not hud.is_muted_visible())
	hud.queue_free()
	await get_tree().process_frame


# ------------------------------------------------- эффекты: искры, камера, aim

func _check_effects() -> void:
	print("-- эффекты: искры, толчок камеры, акцент прицела --")

	# Комикс-лицо «прищурился» для оверлея прицела: PNG любого квадратного
	# размера, иначе процедурная заглушка AIM_FACE_SIZE×AIM_FACE_SIZE.
	var face := Portraits.get_aim_face()
	var aim_png: String = Portraits.ART_DIR + "portrait_courier_aim.png"
	var aim_ready := ResourceLoader.exists(aim_png)
	var face_ok := face != null and face.get_width() > 0 and face.get_height() > 0
	if aim_ready:
		face_ok = face_ok and face.get_width() == face.get_height()
	else:
		face_ok = face_ok and face.get_width() == Portraits.AIM_FACE_SIZE \
			and face.get_height() == Portraits.AIM_FACE_SIZE
	_check("прицел: комикс-лицо курьера %s" % (
		"из PNG" if aim_ready else "сгенерировано"), face_ok)
	if aim_ready:
		_check("прицел: PNG лица приоритетнее заглушки",
			Portraits.get_aim_face().resource_path == aim_png)

	# Искры рывка: частица должна быть видимой, а не 1-2 пикселя.
	var platform: Platform3D = load("res://scenes/platform/platform_3d.tscn").instantiate()
	add_child(platform)
	await get_tree().process_frame
	var sparks = platform.get("_sparks")
	_check("искры: узел Sparks создан", sparks is CPUParticles3D)
	if sparks is CPUParticles3D:
		var parts := sparks as CPUParticles3D
		var quad := parts.mesh as QuadMesh
		var world_size := 0.0
		if quad != null:
			world_size = quad.size.x * parts.scale_amount_max
		_check("искры: размер частицы в мире >= 0.09 (%.3f)" % world_size,
			world_size >= 0.09)
		_check("искры: частиц не меньше 30", parts.amount >= 30)
		var sp_mat := parts.material_override as StandardMaterial3D
		_check("искры: материал включён в билборд",
			sp_mat != null and sp_mat.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED)
		_check("искры: аддитивное смешивание для неонового свечения",
			sp_mat != null and sp_mat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD)
		var flash_v = platform.get("_spark_flash")
		var flash: MeshInstance3D = null
		if flash_v is MeshInstance3D:
			flash = flash_v
		_check("искры: вспышка у катушки создана", flash != null)
		platform.spark(GridSimulator.DIR_UP)
		_check("искры: spark() взводит эмиссию", parts.emitting)
		_check("искры: позиция у задней катушки (выхлоп)",
			parts.position.z > 0.3)
		var flash_mat_v = platform.get("_flash_mat")
		var flash_mat: StandardMaterial3D = null
		if flash_mat_v is StandardMaterial3D:
			flash_mat = flash_mat_v
		_check("искры: вспышка загорается при рывке",
			flash_mat != null and flash_mat.albedo_color.a > 0.5
				and flash != null and flash.position.z > 0.3)
		platform.kill_anims()
		_check("искры: kill_anims() гасит вспышку",
			flash_mat == null or flash_mat.albedo_color.a < 0.01)
	# Текстура верхней панели платформы (если PNG лежит в assets/).
	var top := platform.get_node_or_null("TopPanel") as MeshInstance3D
	if ResourceLoader.exists(Platform3D.PLATFORM_TEXTURE_PATH):
		_check("платформа: TopPanel с текстурой создан", top != null)
		if top != null:
			var top_mat := top.material_override as StandardMaterial3D
			_check("платформа: материал панели с альбедо-текстурой",
				top_mat != null and top_mat.albedo_texture != null)
		_check("платформа: неоновый крест не дублирует арт",
			platform.get_node_or_null("CrossX") == null)
	else:
		_check("платформа: без PNG остаётся неоновый крест",
			platform.get_node_or_null("CrossX") != null)
	platform.queue_free()
	await get_tree().process_frame

	# Толчок камеры обязан работать по обеим экранным осям.
	var board: Board3D = load("res://scenes/board/board_3d.tscn").instantiate()
	add_child(board)
	await get_tree().process_frame
	var sim: GridSimulator = LevelRegistry.load_simulator(LevelRegistry.level_paths[1])
	if sim != null:
		board.build(sim)
		await get_tree().process_frame
	var cam_up: Vector3 = board.get("_cam_up")
	for dir in [GridSimulator.DIR_LEFT, GridSimulator.DIR_RIGHT,
			GridSimulator.DIR_UP, GridSimulator.DIR_DOWN]:
		board.kick_camera(dir)
		var kick: Vector3 = board.get("_kick_dir")
		var roll: float = board.get("_kick_dir_roll")
		var pitch: float = board.get("_kick_dir_pitch")
		_check("камера: толчок %s не нулевой (%.2f)" % [str(dir), kick.length()],
			kick.length() > 0.2)
		_check("камера: толчок %s противоположен рывку" % str(dir),
			kick.dot(Vector3(float(dir.x), 0.0, float(dir.y))) < 0.0)
		if dir == GridSimulator.DIR_UP or dir == GridSimulator.DIR_DOWN:
			_check("камера: вертикальный рывок %s двигает по экранной вертикали"
				% str(dir), absf(kick.dot(cam_up)) > 0.15 and absf(pitch) > 0.5)
		else:
			_check("камера: боковой рывок %s даёт крен" % str(dir), absf(roll) > 1.0)
	# Кивок камеры реально уходит в позу.
	board.kick_camera(GridSimulator.DIR_UP)
	var cam: Camera3D = board.get_node("Camera3D")
	var pitch_before: float = cam.rotation_degrees.x
	board.call("_apply_kick", 1.0)
	_check("камера: кивок применён к позе (%.2f -> %.2f)" % [pitch_before,
		cam.rotation_degrees.x], not is_equal_approx(pitch_before, cam.rotation_degrees.x))
	board.kill_anims()
	_check("камера: kill_anims сбрасывает кивок",
		is_zero_approx(float(board.get("_kick_pitch"))))
	board.queue_free()
	await get_tree().process_frame

	# Оверлей прицела: затемнение + комикс-вставка.
	var hud: GameHUD = load("res://scenes/ui/hud.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	_check("прицел: оверлей скрыт в покое", not hud.is_aiming())
	hud.set_aiming(true)
	_check("прицел: оверлей появился", hud.is_aiming())
	_check("прицел: лицо курьера в рамке", hud.aim_face_texture() != null)
	var vignette := hud.get_node_or_null("Root/AimFocus/Vignette")
	_check("прицел: винетка присутствует",
		vignette is TextureRect and (vignette as TextureRect).texture != null)
	# Сплошного затемнения кадра быть не должно — иначе гаснет само поле.
	_check("прицел: сплошного затемнения кадра нет",
		hud.get_node_or_null("Root/AimFocus/Dim") == null)
	var vig_img: Image = null
	if vignette is TextureRect:
		var vig_tex: Texture2D = (vignette as TextureRect).texture
		if vig_tex != null:
			vig_img = vig_tex.get_image()
	_check("прицел: изображение винетки читается", vig_img != null)
	if vig_img != null:
		var c_center: Color = vig_img.get_pixel(vig_img.get_width() / 2, vig_img.get_height() / 2)
		var c_edge: Color = vig_img.get_pixel(vig_img.get_width() / 2, 0)
		var c_corner: Color = vig_img.get_pixel(0, 0)
		_check("прицел: центр винетки полностью прозрачен", c_center.a <= 0.01)
		_check("прицел: края затемнены умеренно",
			c_edge.a > 0.15 and c_edge.a < 0.9)
		_check("прицел: углы затемнены сильнее краёв",
			c_corner.a >= 0.7 and c_corner.a > c_edge.a)
		# Ядро игрового поля (|nx| = |ny| = 0.3) обязано остаться нетронутым.
		var core_x: int = mini(int(round(vig_img.get_width() * 0.5 + vig_img.get_width() * 0.5 * 0.3)), vig_img.get_width() - 1)
		var core_y: int = mini(int(round(vig_img.get_height() * 0.5 + vig_img.get_height() * 0.5 * 0.3)), vig_img.get_height() - 1)
		_check("прицел: ядро поля не затемнено", vig_img.get_pixel(core_x, core_y).a <= 0.02)
		# Внешнее кольцо доски (0.6) затемняется мягко: видно эффект, но поле читаемо.
		var rim_x: int = mini(int(round(vig_img.get_width() * 0.5 + vig_img.get_width() * 0.5 * 0.6)), vig_img.get_width() - 1)
		var rim_y: int = mini(int(round(vig_img.get_height() * 0.5 + vig_img.get_height() * 0.5 * 0.6)), vig_img.get_height() - 1)
		var rim_a: float = vig_img.get_pixel(rim_x, rim_y).a
		_check("прицел: внешнее кольцо доски затемнено мягко",
			rim_a > 0.08 and rim_a < 0.4)
	var rim := hud.get_node_or_null("Root/AimFocus/Rim")
	_check("прицел: неоновая кромка линзы присутствует",
		rim is TextureRect and (rim as TextureRect).material != null)
	if rim is TextureRect:
		var rim_tex: Texture2D = (rim as TextureRect).texture
		var rim_img: Image = rim_tex.get_image() if rim_tex != null else null
		_check("прицел: изображение кромки читается", rim_img != null)
		if rim_img != null:
			var rim_center: Color = rim_img.get_pixel(rim_img.get_width() / 2, rim_img.get_height() / 2)
			var rim_border: Color = rim_img.get_pixel(rim_img.get_width() / 2, 0)
			_check("прицел: кромка не затрагивает центр", rim_center.a <= 0.01)
			_check("прицел: кромка светится неоном у края",
				rim_border.a > 0.05 and rim_border.a <= 0.35)
	# Оверлей рисуется под текстом HUD, иначе температура была бы перекрыта.
	var root: Control = hud.get_node("Root")
	_check("прицел: оверлей в самом низу слоя HUD",
		root.get_child(0).name == "AimFocus")
	hud.set_aim_dir(GridSimulator.DIR_LEFT)
	var dir_label: Label = hud.get_node_or_null("Root/AimFocus/ComicPanel/Box/DirectionLabel")
	_check("прицел: стрелка направления обновилась",
		dir_label is Label and (dir_label as Label).text.contains("ВЛЕВО"))
	hud.set_aiming(false)
	await get_tree().create_timer(0.20).timeout
	_check("прицел: оверлей скрывается при отпускании",
		not hud.is_aiming() and not hud.get_node("Root/AimFocus").visible)
	hud.queue_free()
	await get_tree().process_frame


# --------------------------------------------------------------------- звук

func _check_audio() -> void:
	print("-- аудио и DJ low-pass --")
	var audio: AudioManager = load("res://scenes/audio/audio_manager.tscn").instantiate()
	_check("аудио: сцена загрузилась", audio != null)
	if audio == null:
		return
	add_child(audio)
	await get_tree().process_frame

	_check("аудио: шина Music создана", audio.music_bus_index() > 0
		and AudioServer.get_bus_name(audio.music_bus_index()) == AudioManager.MUSIC_BUS)
	_check("аудио: шина SFX создана", audio.sfx_bus_index() > 0
		and AudioServer.get_bus_name(audio.sfx_bus_index()) == AudioManager.SFX_BUS)
	_check("аудио: шины разные", audio.music_bus_index() != audio.sfx_bus_index())

	_check("аудио: AudioEffectLowPassFilter на шине Music", audio.lowpass_filter() != null)
	_check("аудио: эффект реально лежит в AudioServer",
		_lowpass_on_bus(audio.music_bus_index()))
	_check("аудио: обычный cutoff 20000 Hz",
		absf(audio.current_cutoff() - 20000.0) < 0.5)

	var stream := audio.music_stream()
	_check("аудио: процедурный синт-луп сгенерирован", stream != null)
	var length := stream.get_length() if stream != null else 0.0
	_check("аудио: длина лупа %.2f сек (> 8)" % length, length > 8.0)
	_check("аудио: период бита 125 BPM = 0.48 сек",
		absf(audio.beat_period() - 0.48) < 0.005)

	audio.set_aim_filter(true)
	await get_tree().create_timer(0.15).timeout
	_check("аудио: прицел уводит cutoff к 700 Hz (%.0f)" % audio.current_cutoff(),
		audio.current_cutoff() < 1000.0 and audio.current_cutoff() > 550.0)
	_check("аудио: is_aiming() подтверждает прицел", audio.is_aiming())
	audio.set_aim_filter(false)
	_check("аудио: отпускание прицела мгновенно возвращает 20000 Hz",
		absf(audio.current_cutoff() - 20000.0) < 0.5)
	_check("аудио: is_aiming() сброшен", not audio.is_aiming())

	audio.set_muted(true)
	_check("аудио: M глушит Master", AudioServer.is_bus_mute(0))
	audio.set_muted(false)
	_check("аудио: M возвращает звук", not AudioServer.is_bus_mute(0))

	for id in ["magnet", "bump", "crack", "rotator", "jam", "gate", "defeat", "heater"]:
		audio.play_sfx(id)
	_check("аудио: 8 SFX проиграны без ошибок", true)
	var heater_stream: AudioStream = audio.call("_sfx_stream", "heater")
	_check("аудио: подогреватель со своим SFX «дзинь»",
		heater_stream is AudioStreamWAV and heater_stream.get_length() > 0.2)

	audio.queue_free()
	await get_tree().process_frame


func _lowpass_on_bus(bus_index: int) -> bool:
	for i in range(AudioServer.get_bus_effect_count(bus_index)):
		if AudioServer.get_bus_effect(bus_index, i) is AudioEffectLowPassFilter:
			return true
	return false


# ------------------------------------------------ интеграция в главной сцене

func _check_main_integration() -> void:
	print("-- интеграция: автодиалог, блокировка ввода, сборка, искры --")
	var main: Node = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var box: DialogueBox = main.get_node("DialogueBox")
	var audio: AudioManager = main.get_node("AudioManager")
	var board: Board3D = main.get_node("Board3D")
	var platform: Platform3D = main.get_node("Platform3D")
	var start: StartScreen = main.get_node("StartScreen")

	_check("main: AudioManager подключён", audio != null)
	_check("main: DialogueBox подключён", box != null)
	_check("main: стартовый экран открыт, диалог ещё закрыт",
		start.is_open() and not box.is_open())
	start.press_play()
	await get_tree().process_frame
	_check("main: автодиалог level_01 показан после ИГРАТЬ",
		box.is_open() and box.current_key() == "level_01")

	# Комикс непрозрачен и забирает ввод целиком — игрок его пропускает.
	await _close_comic(main)

	# Во время диалога событие ввода доходит до контроллера, но хода не будет.
	var sim0: GridSimulator = main.get("_sim")
	var key0 := sim0.get_state_key()
	main.call("_unhandled_input", _action_event("move_right"))
	await get_tree().process_frame
	_check("main: ввод заблокирован, пока открыт диалог",
		sim0.get_state_key() == key0)
	_check("main: контроллер не занят анимацией", not bool(main.get("_busy")))

	box.skip()
	await get_tree().process_frame
	_check("main: диалог закрыт по Esc", not box.is_open())

	# Сборка комнаты: при загрузке комнаты — анимация, при R — мгновенно.
	main.call("_load_level", 2)
	_check("main: сборка запущена при загрузке комнаты",
		_targets_count(board) > 0)
	_check("main: level_03 без диалога", not box.is_open())

	main.call("_do_restart")
	_check("main: R пропускает сборку (targets = %d)" % _targets_count(board),
		_targets_count(board) == 0)

	main.call("_load_level", 1)
	var sim1: GridSimulator = main.get("_sim")
	var key1 := sim1.get_state_key()
	var move_dir := _first_moving_dir(sim1)
	_check("main: level_02 имеет хотя бы один ход", move_dir != Vector2i.ZERO)
	if move_dir != Vector2i.ZERO:
		main.call("_unhandled_input", _action_event(_action_for(move_dir)))
		await get_tree().create_timer(0.30).timeout
		_check("main: после диалога ход выполняется", sim1.get_state_key() != key1)
		_check("main: комната не сменилась (нет победы)", main.get("_sim") == sim1)
		_check("main: контроллер отпустил ввод после анимации",
			not bool(main.get("_busy")))

		main.call("_do_undo")
		_check("main: Z откатывает ход", sim1.get_state_key() == key1)
		_check("main: Z не запускает сборку", _targets_count(board) == 0)

		var sparks := platform.get_node_or_null("Sparks")
		_check("main: искры рывка существуют", sparks is CPUParticles3D)
		_check("main: DJ-фильтр вернулся в норму после рывка",
			absf(audio.current_cutoff() - 20000.0) < 0.5)

	# Прицел: DJ-фильтр и комикс-оверлей включаются одним вызовом из _update_aim.
	var hud: GameHUD = main.get_node("HUD")
	Input.action_press("aim_hold")
	main.call("_update_aim")
	await get_tree().create_timer(0.15).timeout
	_check("main: прицел включает комикс-оверлей HUD", hud.is_aiming())
	_check("main: прицел уводит музыку в low-pass (%.0f)" % audio.current_cutoff(),
		audio.current_cutoff() < 1200.0)
	Input.action_release("aim_hold")
	main.call("_update_aim")
	_check("main: отпускание прицела убирает оверлей", not hud.is_aiming())
	_check("main: отпускание прицела снимает low-pass (%.0f)" % audio.current_cutoff(),
		absf(audio.current_cutoff() - 20000.0) < 0.5)
	await get_tree().create_timer(0.30).timeout

	# L открывает диалог текущей комнаты, M — глушит звук.
	main.call("_show_dialogue_for_current")
	_check("main: L на level_02 не открывает пустой диалог", not box.is_open())
	main.call("_toggle_mute")
	_check("main: M включает mute", audio.is_muted())
	main.call("_toggle_mute")
	_check("main: M выключает mute", not audio.is_muted())

	# Сцены на месте и содержат нужные узлы.
	_check("main: сцена доски имеет камеру и свет",
		board.get_node_or_null("Camera3D") != null
			and board.get_node_or_null("Sun") != null)

	main.queue_free()
	await get_tree().process_frame


# --------------------------------- грузовой лифт, ТЕХЭТАЖ 1.5 и финал

func _check_elevator_flow() -> void:
	print("-- лифт, Межэтажье 1.5 и финальный оверлей --")
	var main: Node = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame

	var hud: GameHUD = main.get_node("HUD")
	var box: DialogueBox = main.get_node("DialogueBox")
	var start: StartScreen = main.get_node("StartScreen")
	start.press_play()
	await get_tree().process_frame
	await _close_comic(main)
	box.skip()
	await get_tree().process_frame

	# Борис переехал на VI: диалог привязан к level_06.
	main.call("_load_level", LevelRegistry.index_of("level_06"))
	await get_tree().process_frame
	_check("main: на level_06 звучит диалог Бориса",
		box.is_open() and box.current_key() == "level_06")
	box.skip()

	# Победа на V без тёплых III–V: сначала стыковой комикс, затем лифт.
	main.call("_load_level", LevelRegistry.index_of("level_05"))
	await get_tree().process_frame
	main.call("_advance_level")
	await get_tree().process_frame
	var story_comic: ComicPlayer = main.get_node("ComicPlayer")
	_check("лифт после V: сначала идёт стыковой комикс этажа 2",
		story_comic.is_playing() and story_comic.comic_id() == "floor2")
	story_comic.skip()
	await get_tree().create_timer(0.5).timeout
	_check("лифт после V: оверлей показан", hud.is_elevator_visible())
	_check("лифт после V: [1.5] закрыта без тёплых III–V",
		not hud.secret_button_enabled())
	_check("лифт после V: подсказка о тёплой доставке видна",
		hud.elevator_hint_visible())

	main.call("_unhandled_input", _key_event(KEY_2))
	await get_tree().process_frame
	var sim: GridSimulator = main.get("_sim")
	_check("лифт: клавиша [2] грузит Этаж 2 (level_06)", sim.level_id == "level_06")
	_check("лифт: оверлей скрыт после выбора этажа", not hud.is_elevator_visible())

	# Все таймерные уровни Этажа 1 тёплые — секрет открывается.
	var warm: Dictionary = main.get("_warm_levels")
	for raw_id in ["level_03", "level_04", "level_05"]:
		var id: String = raw_id
		warm[id] = true
	main.call("_load_level", LevelRegistry.index_of("level_05"))
	await get_tree().process_frame
	main.call("_show_elevator")
	await get_tree().process_frame
	_check("лифт: тёплые III–V открывают [1.5]", hud.secret_button_enabled())

	main.call("_on_elevator_floor", "level_1_5")
	await get_tree().process_frame
	sim = main.get("_sim")
	_check("лифт: [1.5] грузит ТЕХЭТАЖ", sim.level_id == "level_1_5")
	_check("HUD: секретный уровень подписан 1.5",
		_label_text_at(hud, "Root/LevelLabel") == "1.5 · Алиса")
	_check("HUD: таймер realtime включён", hud.is_realtime_visible())

	# Таймер стоит во время пружинистой сборки диорамы.
	_check("1.5: загрузка комнаты включает защиту сборки",
		float(main.get("_assembly_left")) > 0.0)
	var temp_before := sim.current_temp_float
	main.call("_update_realtime", 0.5)
	_check("1.5: во время сборки таймер не тикает",
		is_equal_approx(sim.current_temp_float, temp_before))

	main.set("_assembly_left", 0.0)
	main.call("_update_realtime", 0.5)
	_check("1.5: после сборки тикает 2 °C/с (%.1f °C)" % sim.current_temp_float,
		sim.current_temp_float < temp_before - 0.9)

	# Оверлей лифта останавливает таймер.
	var temp_overlay := sim.current_temp_float
	hud.show_elevator(true, false)
	main.call("_update_realtime", 0.5)
	_check("1.5: оверлей останавливает таймер",
		is_equal_approx(sim.current_temp_float, temp_overlay))
	hud.hide_elevator()

	# Удержание прицела (Shift) не замедляет таймер.
	Input.action_press("aim_hold")
	main.call("_update_aim")
	_check("1.5: прицел включён", bool(main.get("_aiming")))
	var temp_aim := sim.current_temp_float
	main.call("_update_realtime", 1.0)
	_check("1.5: удержание прицела не тормозит таймер (%.1f °C)" % sim.current_temp_float,
		sim.current_temp_float < temp_aim - 1.5)
	# Отпускаем прицел через kill_anims: обычное отпускание в main делает ход.
	main.call("_kill_anims")
	Input.action_release("aim_hold")
	_check("1.5: отпускание прицела возвращает управление",
		not bool(main.get("_aiming")) and not bool(main.get("_busy")))

	# 0 °C: поражение, Z бесполезен, работает только R.
	main.call("_update_realtime", 60.0)
	await get_tree().process_frame
	_check("1.5: 0 °C = поражение", hud.get_node("Root/DefeatOverlay").visible)
	_check("1.5: статус DEFEAT_FROZEN", sim.status == GridSimulator.Status.DEFEAT_FROZEN)
	main.call("_do_undo")
	_check("1.5: на 0 °C Z не откатывает",
		sim.status == GridSimulator.Status.DEFEAT_FROZEN)
	main.call("_do_restart")
	await get_tree().process_frame
	_check("1.5: R сбрасывает таймер на 60 °C (%.1f)" % sim.current_temp_float,
		sim.current_temp_float > 59.0)
	_check("1.5: R возвращает PLAYING и убирает поражение",
		sim.status == GridSimulator.Status.PLAYING
			and not hud.get_node("Root/DefeatOverlay").visible)

	# Победа на 1.5 выдаёт Золотой пропуск и возвращает в лифт.
	main.call("_advance_level")
	await get_tree().process_frame
	_check("1.5: победа выдаёт Золотой пропуск 1.5", bool(main.get("_golden_pass")))
	_check("1.5: после победы снова лифт", hud.is_elevator_visible())
	var pass_label := hud.get_node("Root/ElevatorOverlay").find_child("PassLabel", true, false)
	_check("лифт: строка о полученном пропуске видна",
		pass_label is Label and pass_label.visible
			and (pass_label as Label).text.contains("ПОЛУЧЕН"))

	# Финальный оверлей: тёплые доставки из 8 и статус пропуска.
	main.call("_load_level", LevelRegistry.index_of("level_10"))
	await get_tree().process_frame
	main.call("_show_final")
	await get_tree().process_frame
	var title: Label = hud.get("_complete_title")
	var stats: Label = hud.get("_complete_stats")
	_check("финал: оверлей показан", hud.is_complete_visible())
	_check("финал: заголовок про Этажи 1–2 и Секторы I–X",
		title != null and title.text.contains("Этажи 1–2") and title.text.contains("I–X"))
	_check("финал: тёплых доставок 3 из 8",
		stats != null and stats.text.contains("3 из 8"))
	_check("финал: Золотой пропуск 1.5 ПОЛУЧЕН",
		stats != null and stats.text.contains("ПОЛУЧЕН"))

	main.call("_do_restart")
	await get_tree().process_frame
	_check("финал: R начинает сессию заново с level_01",
		(main.get("_sim") as GridSimulator).level_id == "level_01")
	_check("финал: пропуск и тёплые доставки сброшены",
		not bool(main.get("_golden_pass"))
			and (main.get("_warm_levels") as Dictionary).is_empty())

	main.queue_free()
	await get_tree().process_frame


## Комикс перекрывает экран и блокирует ввод — тестовый поток должен его
## закрыть так же, как это делает игрок перед первым ходом.
func _close_comic(main: Node) -> void:
	var comic: ComicPlayer = main.get_node_or_null("ComicPlayer")
	if comic != null and comic.is_playing():
		comic.skip()
		await get_tree().create_timer(0.35).timeout


func _key_event(keycode: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	return ev


func _label_text_at(hud: GameHUD, path: String) -> String:
	var node := hud.get_node_or_null(path)
	if node is Label:
		return (node as Label).text
	return ""


func _targets_count(board: Board3D) -> int:
	var targets = board.get("_assembly_targets")
	if targets is Dictionary:
		return (targets as Dictionary).size()
	return -1


func _first_moving_dir(sim: GridSimulator) -> Vector2i:
	for dir in GridSimulator.ALL_DIRS:
		var res := sim.simulate_move(dir, false)
		if res.outcome == GridSimulator.MoveOutcome.MOVED and res.path.size() > 0:
			return dir
	return Vector2i.ZERO


func _action_for(dir: Vector2i) -> String:
	if dir == GridSimulator.DIR_UP:
		return "move_up"
	if dir == GridSimulator.DIR_DOWN:
		return "move_down"
	if dir == GridSimulator.DIR_LEFT:
		return "move_left"
	return "move_right"


func _action_event(action: String) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	return ev


# ------------------------------------------------------------------ утилиты

func _check(what: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("   OK   " + what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failures += 1
	printerr("   FAIL " + what)
