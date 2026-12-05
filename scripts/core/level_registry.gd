extends Node

## Автозагрузка: реестр уровней и текущее состояние забега.
## Мета-прогресс (звёзды, чаевые, рейтинг) будет жить здесь же.

const LEVELS_DIR := "res://data/levels"
## Секретные межэтажья (level_1_5) в основной прогресс не входят и стоят в конце.
const SECRET_ORDER_BASE := 1000.0

## Все уровни: I–X, затем секретные межэтажья.
var level_paths: Array[String] = []
## Только основные комнаты I–X — по ним идёт прогресс после победы.
var main_paths: Array[String] = []


func _ready() -> void:
	rescan()
	print("LevelRegistry: %d уровней найдено (%d основных)" % [
		level_paths.size(), main_paths.size(),
	])


func rescan() -> void:
	level_paths = _scan_levels()
	main_paths.clear()
	for path in level_paths:
		if not is_secret_path(path):
			main_paths.append(path)


func _scan_levels() -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(LEVELS_DIR)
	if dir == null:
		push_error("LevelRegistry: нет каталога %s" % LEVELS_DIR)
		return out
	for name in dir.get_files():
		if name.ends_with(".json"):
			out.append(LEVELS_DIR + "/" + name)
	# Лексикографическая сортировка поставила бы level_10 перед level_1_5,
	# а level_1_5 перед level_2 — нужен числовой ключ.
	out.sort_custom(func(a: String, b: String) -> bool:
		return sort_key(a) < sort_key(b)
	)
	return out


## Числовой ключ порядка: level_07 -> 7.0, level_1_5 -> 1001.5 (секрет в конце).
static func sort_key(path: String) -> float:
	var raw := path.get_file().get_basename().trim_prefix("level_").replace("_", ".")
	if not raw.is_valid_float():
		return 9999.0
	var value := float(raw)
	if raw.contains("."):
		return SECRET_ORDER_BASE + value
	return value


static func is_secret_path(path: String) -> bool:
	return sort_key(path) >= SECRET_ORDER_BASE


func is_secret(index: int) -> bool:
	if index < 0 or index >= level_paths.size():
		return false
	return is_secret_path(level_paths[index])


## Индекс уровня в полном списке по id ("level_06"), -1 если такого нет.
func index_of(id: String) -> int:
	for i in range(level_paths.size()):
		if level_paths[i].get_file().get_basename() == id:
			return i
	return -1


func path_of(id: String) -> String:
	var idx := index_of(id)
	return "" if idx < 0 else level_paths[idx]


## Индекс в списке основных комнат, -1 для секретов.
func main_index_of(id: String) -> int:
	for i in range(main_paths.size()):
		if main_paths[i].get_file().get_basename() == id:
			return i
	return -1


## id следующей основной комнаты или "" если текущая — последняя.
func next_main_id(id: String) -> String:
	var idx := main_index_of(id)
	if idx < 0 or idx + 1 >= main_paths.size():
		return ""
	return main_paths[idx + 1].get_file().get_basename()


func load_simulator(path: String) -> GridSimulator:
	var sim := GridSimulator.new()
	if not sim.load_from_file(path):
		return null
	return sim
