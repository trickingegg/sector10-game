class_name NarrativeData
extends RefCounted

## Доступ к нарративным данным: интро/тосты/интерком уровней, барки, комикс.
##
## Все методы статические и без состояния — по конвенции Portraits.
## Файлы грузятся из res://data/narrative/ и правятся без изменения кода.

const NARRATIVE_PATH := "res://data/narrative/narrative.json"
const BARKS_PATH := "res://data/narrative/barks.json"
const COMICS_DIR := "res://data/comics/"
const COMIC_PATH := "res://data/comics/intro.json"

## Цвет по умолчанию для неизвестного говорящего (совпадает с Борисом).
const DEFAULT_COLOR := Color("#FFAA00")


## Читает JSON-объект. При любой проблеме возвращает пустой словарь и пишет warning.
static func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("NarrativeData: файл не найден — " + path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("NarrativeData: не удалось открыть — " + path)
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("NarrativeData: ожидался объект JSON в " + path)
		return {}
	return parsed


## Блок уровня из базы (narrative.json / comic.json). Пустой словарь, если нет.
static func level_entry(db: Dictionary, level_id: String) -> Dictionary:
	if db.has(level_id):
		var entry = db[level_id]
		if typeof(entry) == TYPE_DICTIONARY:
			return entry
	return {}


## Массив реплик из блока: block["lines"] с проверкой типа.
static func lines(block: Dictionary) -> Array:
	if block.has("lines"):
		var arr = block["lines"]
		if typeof(arr) == TYPE_ARRAY:
			return arr
	return []


## Реплики конкретного блока уровня: level_lines(db, "level_02", "intercom_1").
static func level_lines(db: Dictionary, level_id: String, key: String) -> Array:
	var block := level_entry(db, level_id)
	if block.is_empty() or not block.has(key):
		return []
	return lines(level_entry(block, key))


## Есть ли у уровня непустой блок с таким ключом.
static func has_level_block(db: Dictionary, level_id: String, key: String) -> bool:
	return not level_lines(db, level_id, key).is_empty()


## Случайная реплика из массива (для барков). Пустой словарь, если массив пуст.
static func pick(entries) -> Dictionary:
	if typeof(entries) != TYPE_ARRAY or entries.is_empty():
		return {}
	var item = entries[randi() % entries.size()]
	if typeof(item) == TYPE_DICTIONARY:
		return item
	return {}


## Фирменный цвет говорящего из Portraits.BRAND, иначе акцентный оранжевый.
static func speaker_color(who: String) -> Color:
	if Portraits.BRAND.has(who):
		return Portraits.BRAND[who]
	return DEFAULT_COLOR


## Имя на бейдже в верхнем регистре: speaker, иначе who.
static func speaker_name(line: Dictionary) -> String:
	var label := str(line.get("speaker", ""))
	if label.is_empty():
		label = str(line.get("who", ""))
	return label.to_upper()


## Текст реплики (пустая строка, если поля нет).
static func line_text(line: Dictionary) -> String:
	return str(line.get("text", ""))
