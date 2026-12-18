class_name RhythmSync
extends RefCounted

## Ритм-часы и музыкальная тональность событий.
##
## Один общий источник фазы бита для AudioManager и визуала (доска, платформа,
## HUD), чтобы пульсация не разъезжалась с музыкой. Расчёт не зависит от
## AudioServer: в headless-режиме (dummy-драйвер) время берётся из
## Time.get_ticks_msec(), а при реальном проигрывании фазу можно уточнить по
## позиции трека (phase_from_position / sync_clock_to_position).

const DEFAULT_BPM := 125.0
const DEFAULT_ROOT_SEMITONE := 0
## Натуральный минор: ступени в полутонах от корня.
const DEFAULT_SCALE := [0, 2, 3, 5, 7, 8, 10]

## Готовые пресеты трека/секции: чтобы подстроиться под финальный саундтрек,
## поправьте bpm/root_semitone/scale_semitones здесь или передайте свой словарь
## в AudioManager.apply_rhythm_config() / RhythmSync.set_config().
const PRESETS := {
	"sector10": {
		"bpm": 125.0,
		"root_semitone": 0,
		"scale_semitones": [0, 2, 3, 5, 7, 8, 10],
	},
}

## Допустимые ступени гаммы по типам событий: [низ, верх] включительно.
## Тяжёлые удары и разрушения — нижние ступени, рывок/разворот/портал — верхние.
const EVENT_DEGREES := {
	"bump": [0, 1],
	"crack": [0, 2],
	"jam": [1, 2],
	"defeat": [0, 1],
	"magnet": [4, 6],
	"rotator": [4, 5],
	"gate": [5, 6],
	"heater": [5, 6],
}

## Окно «подхвата в долю» в долях бита (четверть/восьмая): ~0.04 с на 125 BPM.
const POCKET_WINDOW := 0.08

static var _bpm := DEFAULT_BPM
static var _root_semitone := DEFAULT_ROOT_SEMITONE
static var _scale: Array[int] = [0, 2, 3, 5, 7, 8, 10]
static var _clock_origin_msec := 0


# -------------------------------------------------------------- конфиг тональности

static func bpm() -> float:
	return _bpm


static func beat_period() -> float:
	return 60.0 / _bpm


static func root_semitone() -> int:
	return _root_semitone


static func scale_semitones() -> Array[int]:
	return _scale.duplicate()


static func config() -> Dictionary:
	return {
		"bpm": _bpm,
		"root_semitone": _root_semitone,
		"scale_semitones": _scale.duplicate(),
	}


## Переопределение BPM и гаммы трека/секции. Неизвестные ключи игнорируются,
## некорректные значения (bpm <= 0, пустая гамма) не ломают текущий конфиг.
static func set_config(cfg: Dictionary) -> void:
	if cfg.has("bpm"):
		var value: float = float(cfg["bpm"])
		if value > 0.0:
			_bpm = value
	if cfg.has("root_semitone"):
		_root_semitone = int(cfg["root_semitone"])
	if cfg.has("scale_semitones"):
		var raw = cfg["scale_semitones"]
		if raw is Array and not (raw as Array).is_empty():
			var next: Array[int] = []
			for item in (raw as Array):
				next.append(int(item))
			next.sort()
			_scale = next


static func reset_config() -> void:
	_bpm = DEFAULT_BPM
	_root_semitone = DEFAULT_ROOT_SEMITONE
	var next: Array[int] = []
	for item in DEFAULT_SCALE:
		next.append(int(item))
	_scale = next


static func use_preset(preset_name: String) -> bool:
	if not PRESETS.has(preset_name):
		return false
	var cfg = PRESETS[preset_name]
	if not (cfg is Dictionary):
		return false
	set_config(cfg as Dictionary)
	return true


# --------------------------------------------------------------------- ритм-часы

## Сброс общего начала отсчёта (при старте музыки/трека).
static func reset_clock(origin_msec: int = -1) -> void:
	_clock_origin_msec = Time.get_ticks_msec() if origin_msec < 0 else origin_msec


## Привязать общий клок к позиции реального проигрывания (секунды от начала).
static func sync_clock_to_position(position_sec: float) -> void:
	_clock_origin_msec = Time.get_ticks_msec() - int(round(position_sec * 1000.0))


static func elapsed_seconds(now_msec: int = -1) -> float:
	var now := Time.get_ticks_msec() if now_msec < 0 else now_msec
	return maxf(float(now - _clock_origin_msec) / 1000.0, 0.0)


## Фаза доли 0.0..1.0 по позиции трека в секундах.
static func phase_from_position(position_sec: float) -> float:
	return fposmod(position_sec / beat_period(), 1.0)


static func beat_index_from_position(position_sec: float) -> int:
	return floori(position_sec / beat_period())


static func eighth_phase_from_position(position_sec: float) -> float:
	return fposmod(position_sec / (beat_period() * 0.5), 1.0)


static func eighth_index_from_position(position_sec: float) -> int:
	return floori(position_sec / (beat_period() * 0.5))


## Фаза доли 0.0..1.0 от общих ритм-часов.
static func beat_phase(now_msec: int = -1) -> float:
	return fposmod(elapsed_seconds(now_msec) / beat_period(), 1.0)


static func beat_index(now_msec: int = -1) -> int:
	return floori(elapsed_seconds(now_msec) / beat_period())


static func eighth_index(now_msec: int = -1) -> int:
	return floori(elapsed_seconds(now_msec) / (beat_period() * 0.5))


## Импульс для визуала: 1.0 на доле, плавно спадает до 0.0 к следующей.
static func beat_pulse(now_msec: int = -1) -> float:
	return 1.0 - beat_phase(now_msec)


## Периодическая волна 0..1 с периодом в `beats` долей.
static func beat_wave(beats: float = 1.0, now_msec: int = -1) -> float:
	var span := beat_period() * maxf(beats, 0.0001)
	return 0.5 + 0.5 * sin(TAU * fposmod(elapsed_seconds(now_msec) / span, 1.0))


## Расстояние в долях до ближайшей доли/восьмой (0 — точно в сетку).
static func pocket_offset_at(position_sec: float) -> float:
	var half_phase := eighth_phase_from_position(position_sec)
	var dist_eighths := minf(half_phase, 1.0 - half_phase)
	return dist_eighths * 0.5


static func in_pocket_at(position_sec: float, window_beats: float = POCKET_WINDOW) -> bool:
	return pocket_offset_at(position_sec) <= window_beats


static func in_pocket(now_msec: int = -1, window_beats: float = POCKET_WINDOW) -> bool:
	return in_pocket_at(elapsed_seconds(now_msec), window_beats)


# --------------------------------------------------------- ступени гаммы / pitch

## Полутон ступени гаммы: ступени за пределами октавы продолжаются вверх/вниз.
static func semitone_for_degree(degree: int) -> int:
	var count := _scale.size()
	if count == 0:
		return _root_semitone + degree * 12
	var octave := floori(float(degree) / float(count))
	var index := posmod(degree, count)
	return _root_semitone + _scale[index] + octave * 12


static func pitch_for_degree(degree: int) -> float:
	return pow(2.0, float(semitone_for_degree(degree)) / 12.0)


## pitch_scale для события: ступень из EVENT_DEGREES[sid] с разбросом по
## `variant`, чтобы повторяющиеся события не звучали монотонно.
static func pitch_for_event(event_id: String, variant: int = 0) -> float:
	if not EVENT_DEGREES.has(event_id):
		return 1.0
	var span: Array = EVENT_DEGREES[event_id]
	var low := int(span[0])
	var high := int(span[1])
	var width := maxi(high - low + 1, 1)
	return pitch_for_degree(low + posmod(variant, width))
