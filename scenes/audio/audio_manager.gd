class_name AudioManager
extends Node

## Аудио-движок прототипа: две шины (Music с low-pass фильтром и SFX),
## процедурный синт-луп на 125 BPM и процедурные звуковые эффекты.
##
## Если в res://assets/audio/ появляется готовый трек или sfx-файлы,
## они подхватываются автоматически — код править не нужно.

const BPM := 125.0
const BEAT_PERIOD := 60.0 / BPM
const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"
const MUSIC_PATH := "res://assets/audio/bgm_sector10.ogg"
const SFX_DIR := "res://assets/audio/sfx/"
const NORMAL_CUTOFF := 20000.0
const AIM_CUTOFF := 700.0
## Интерком [L]: музыка приглушается мягко — ниже обычного, но выше прицела.
const INTERCOM_CUTOFF := 900.0
const AIM_FADE := 0.08
const INTERCOM_FADE := 0.25
const MUSIC_VOLUME_DB := -11.0
const SFX_VOLUME_DB := -5.0
const SAMPLE_RATE := 22050
const SFX_POOL := 6
const RHYTHM_SYNC_INTERVAL := 2.0

var _music_player: AudioStreamPlayer = null
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_next := 0
var _lowpass: AudioEffectLowPassFilter = null
var _music_bus := 0
var _sfx_bus := 0
var _filter_tween: Tween = null
var _sfx_cache: Dictionary = {}
var _muted := false
## Приоритет фильтров: прицел важнее интеркома. Оба флага независимы,
## итоговый cutoff каждый раз вычисляется в _apply_filters().
var _aim_active := false
var _intercom_active := false
var _sync_elapsed := 0.0


func _ready() -> void:
	_ensure_buses()
	_setup_music()
	_setup_sfx()


## Подстраивает общий ритм-клок к реальной позиции трека: медленно, раз в 2 сек,
## чтобы фаза визуала не уплывала от музыки на длинных сессиях.
func _process(delta: float) -> void:
	_sync_elapsed += delta
	if _sync_elapsed >= RHYTHM_SYNC_INTERVAL:
		_sync_elapsed = 0.0
		sync_rhythm_to_music()


## Аккуратное отключение: глушим твин фильтра, останавливаем плееры и снимаем
## ссылки на потоки, чтобы они не оставались висеть в AudioServer.
func _exit_tree() -> void:
	if _filter_tween != null and _filter_tween.is_valid():
		_filter_tween.kill()
	_filter_tween = null
	if _music_player != null:
		_music_player.stop()
		_music_player.stream = null
	for player in _sfx_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_sfx_players.clear()
	_sfx_cache.clear()


# ---------------------------------------------------------------- публичный API

func start_music() -> void:
	if _music_player == null or _music_player.stream == null:
		return
	if not _music_player.playing:
		_music_player.play()
		RhythmSync.reset_clock()


## Переопределение BPM / корня / гаммы под новый трек или секцию.
## Пример: apply_rhythm_config({"bpm": 128.0, "root_semitone": 2,
## "scale_semitones": [0, 2, 3, 5, 7, 8, 10]}).
func apply_rhythm_config(cfg: Dictionary) -> void:
	RhythmSync.set_config(cfg)


func apply_rhythm_preset(preset_name: String) -> bool:
	return RhythmSync.use_preset(preset_name)


func rhythm_config() -> Dictionary:
	return RhythmSync.config()


func bpm() -> float:
	return RhythmSync.bpm()


func beat_phase() -> float:
	return RhythmSync.beat_phase()


func beat_index() -> int:
	return RhythmSync.beat_index()


func eighth_index() -> int:
	return RhythmSync.eighth_index()


func beat_pulse() -> float:
	return RhythmSync.beat_pulse()


func play_sfx(id: String, pitch: float = 1.0) -> void:
	if _sfx_players.is_empty():
		return
	var stream := _sfx_stream(id)
	if stream == null:
		return
	_play_stream(stream, pitch, SFX_VOLUME_DB)


## Звук игрового события с музыкальной привязкой: pitch_scale подбирается по
## гамме трека для event_id, а если событие попало близко к доле/восьмой —
## сверху добавляется тихий гармонический «подхват в долю». Основной звук
## стартует сразу, без задержки ввода.
func play_rhythm_sfx(event_id: String, variant: int = 0) -> void:
	if _sfx_players.is_empty():
		return
	var stream := _sfx_stream(event_id)
	if stream == null:
		return
	_play_stream(stream, RhythmSync.pitch_for_event(event_id, variant), SFX_VOLUME_DB)
	if RhythmSync.in_pocket():
		var accent_stream := _sfx_stream("pocket_accent")
		if accent_stream != null:
			var accent_pitch := RhythmSync.pitch_for_event("magnet", variant + 1)
			_play_stream(accent_stream, accent_pitch, SFX_VOLUME_DB - 8.0)


func _play_stream(stream: AudioStream, pitch: float, volume_db: float) -> void:
	var player := _sfx_players[_sfx_next]
	_sfx_next = (_sfx_next + 1) % _sfx_players.size()
	player.stream = stream
	player.pitch_scale = maxf(pitch, 0.01)
	player.volume_db = volume_db
	player.play()


## Текущая позиция фонового трека в секундах (0, если музыка ещё не играет).
func music_position() -> float:
	if _music_player == null or not _music_player.playing:
		return 0.0
	return _music_player.get_playback_position()


## Фаза доли 0.0..1.0 от реальной позиции проигрывания трека.
func music_beat_phase() -> float:
	return RhythmSync.phase_from_position(music_position())


## Подтянуть общий ритм-клок к позиции реального трека (после старта/перемотки).
## На dummy-драйвере (headless) позиция всегда 0 — клок тогда остаётся на тиках.
func sync_rhythm_to_music() -> void:
	if _music_player == null or not _music_player.playing:
		return
	var pos := _music_player.get_playback_position()
	if pos <= 0.05:
		return
	RhythmSync.sync_clock_to_position(pos)


## DJ-фильтр: при прицеливании Music уводится в 700 Hz за 0.08 сек,
## при отпускании или после рывка резко возвращается на 20000 Hz.
## Приоритет: прицел > интерком > обычный звук.
func set_aim_filter(active: bool) -> void:
	_aim_active = active
	_apply_filters()


## Мягкий low-pass под голос по интеркому [L].
func set_intercom_filter(active: bool) -> void:
	_intercom_active = active
	_apply_filters()


func is_intercom_filter_active() -> bool:
	return _intercom_active


## Пересчитывает целевой cutoff с учётом приоритетов и применяет его.
func _apply_filters() -> void:
	if _lowpass == null:
		return
	if _filter_tween != null and _filter_tween.is_valid():
		_filter_tween.kill()
	_filter_tween = null
	if _aim_active:
		_filter_tween = create_tween()
		_filter_tween.tween_method(_apply_cutoff, _lowpass.cutoff_hz, AIM_CUTOFF, AIM_FADE)
		return
	if _intercom_active:
		_filter_tween = create_tween()
		_filter_tween.tween_method(_apply_cutoff, _lowpass.cutoff_hz,
			INTERCOM_CUTOFF, INTERCOM_FADE)
		return
	_lowpass.cutoff_hz = NORMAL_CUTOFF


func toggle_mute() -> bool:
	set_muted(not _muted)
	return _muted


func set_muted(value: bool) -> void:
	_muted = value
	AudioServer.set_bus_mute(0, _muted)


func is_muted() -> bool:
	return _muted


func is_aiming() -> bool:
	return _lowpass != null and _lowpass.cutoff_hz < NORMAL_CUTOFF * 0.5


func current_cutoff() -> float:
	return _lowpass.cutoff_hz if _lowpass != null else 0.0


func lowpass_filter() -> AudioEffectLowPassFilter:
	return _lowpass


func music_bus_index() -> int:
	return _music_bus


func sfx_bus_index() -> int:
	return _sfx_bus


func music_stream() -> AudioStream:
	return _music_player.stream if _music_player != null else null


func beat_period() -> float:
	return RhythmSync.beat_period()


# ------------------------------------------------------------------- шины

func _ensure_buses() -> void:
	_music_bus = _ensure_bus(MUSIC_BUS)
	_sfx_bus = _ensure_bus(SFX_BUS)
	_lowpass = _ensure_lowpass(_music_bus)
	_lowpass.cutoff_hz = NORMAL_CUTOFF
	_lowpass.resonance = 0.0


func _ensure_bus(bus_name: String) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index != -1:
		return index
	AudioServer.add_bus()
	var new_index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(new_index, bus_name)
	AudioServer.set_bus_send(new_index, "Master")
	AudioServer.set_bus_volume_db(new_index, 0.0)
	return new_index


func _ensure_lowpass(bus_index: int) -> AudioEffectLowPassFilter:
	for i in range(AudioServer.get_bus_effect_count(bus_index)):
		var effect := AudioServer.get_bus_effect(bus_index, i)
		if effect is AudioEffectLowPassFilter:
			return effect
	var lowpass := AudioEffectLowPassFilter.new()
	lowpass.cutoff_hz = NORMAL_CUTOFF
	AudioServer.add_bus_effect(bus_index, lowpass)
	return lowpass


func _apply_cutoff(value: float) -> void:
	if _lowpass != null:
		_lowpass.cutoff_hz = value


# ------------------------------------------------------------------ плееры

func _setup_music() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.bus = MUSIC_BUS
	_music_player.volume_db = MUSIC_VOLUME_DB
	_music_player.stream = _load_music_stream()
	add_child(_music_player)
	start_music()


func _setup_sfx() -> void:
	for i in range(SFX_POOL):
		var player := AudioStreamPlayer.new()
		player.name = "Sfx%d" % i
		player.bus = SFX_BUS
		player.volume_db = SFX_VOLUME_DB
		add_child(player)
		_sfx_players.append(player)


func _load_music_stream() -> AudioStream:
	if ResourceLoader.exists(MUSIC_PATH):
		var res = load(MUSIC_PATH)
		if res is AudioStream:
			return res
	return _build_music_stream()


func _sfx_stream(id: String) -> AudioStream:
	if _sfx_cache.has(id):
		var cached = _sfx_cache[id]
		if cached is AudioStream:
			return cached
		return null
	var external := _load_external_sfx(id)
	if external != null:
		_sfx_cache[id] = external
		return external
	var generated := _build_sfx(id)
	if generated != null:
		_sfx_cache[id] = generated
	return generated


func _load_external_sfx(id: String) -> AudioStream:
	for ext in [".wav", ".ogg"]:
		var path := SFX_DIR + id + str(ext)
		if ResourceLoader.exists(path):
			var res = load(path)
			if res is AudioStream:
				return res
	return null


# ---------------------------------------------------------- процедурный звук

func _build_sfx(id: String) -> AudioStream:
	match id:
		"magnet":
			return _sfx_magnet()
		"bump":
			return _sfx_bump()
		"crack":
			return _sfx_crack()
		"rotator":
			return _sfx_rotator()
		"jam":
			return _sfx_jam()
		"gate":
			return _sfx_gate()
		"defeat":
			return _sfx_defeat()
		"heater":
			return _sfx_heater()
		"pocket_accent":
			return _sfx_pocket_accent()
	if COMIC_SFX.has(id):
		var spec: Array = COMIC_SFX[id]
		return _sfx_comic_tone(float(spec[0]), float(spec[1]), float(spec[2]))
	return null


## Хуки комиксов из data/comics/*.json: id -> [базовая частота, длительность, громкость].
## Короткие процедурные акценты, пока художник не положит готовые файлы в
## assets/audio/sfx/ — внешний файл имеет приоритет (см. _load_external_sfx).
const COMIC_SFX := {
	"comic_rain": [140.0, 0.5, 0.18],
	"comic_thought": [523.0, 0.2, 0.22],
	"comic_shop": [392.0, 0.45, 0.28],
	"comic_voice": [330.0, 0.35, 0.30],
	"comic_gate": [110.0, 0.6, 0.34],
	"comic_dock": [196.0, 0.4, 0.24],
	"comic_alarm": [880.0, 0.5, 0.30],
	"comic_platform": [262.0, 0.35, 0.24],
	"comic_spark": [1046.0, 0.2, 0.26],
	"comic_speaker": [440.0, 0.45, 0.32],
	"comic_intercom": [587.0, 0.35, 0.26],
	"comic_intro_theme": [392.0, 0.8, 0.30],
	"comic_tense_theme": [294.0, 0.8, 0.30],
	"comic_action_theme": [440.0, 0.8, 0.32],
	"comic_chase_theme": [494.0, 0.8, 0.32],
}


## Низкоуровневый акцент комикса: треугольная волна с мягким затуханием.
func _sfx_comic_tone(freq: float, dur: float, amp: float) -> AudioStreamWAV:
	var n := maxi(1, int(SAMPLE_RATE * dur))
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var k := t / dur
		var env := sin(PI * clampf(k, 0.0, 1.0)) * (1.0 - k * 0.5)
		var phase := fposmod(t * freq, 1.0)
		var tri := 1.0 - 4.0 * absf(phase - 0.5)
		buf[i] = tri * env * amp
	return _make_wav(buf)


## Короткий гармонический акцент «подхват в долю»: тихий синус-блип,
## который накладывается поверх основного звука события, не задерживая его.
func _sfx_pocket_accent() -> AudioStreamWAV:
	var dur := 0.11
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var k := t / dur
		var env := sin(PI * clampf(k, 0.0, 1.0)) * (1.0 - k * 0.4)
		var a := sin(TAU * 523.25 * t) * 0.5
		var b := sin(TAU * 1046.5 * t) * 0.18
		buf[i] = (a + b) * env
	return _make_wav(buf)


func _sfx_magnet() -> AudioStreamWAV:
	var dur := 0.16
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var k := t / dur
		var freq := 180.0 + 900.0 * k * k
		phase += TAU * freq / float(SAMPLE_RATE)
		var env := sin(PI * clampf(k, 0.0, 1.0))
		buf[i] = (sin(phase) * 0.55 + (randf() * 2.0 - 1.0) * 0.12) * env
	return _make_wav(buf)


func _sfx_bump() -> AudioStreamWAV:
	var dur := 0.18
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 26.0)
		buf[i] = (sin(TAU * 92.0 * t) * 0.7 + (randf() * 2.0 - 1.0) * 0.18) * env
	return _make_wav(buf)


func _sfx_crack() -> AudioStreamWAV:
	var dur := 0.3
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	var prev := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 12.0)
		var noise := randf() * 2.0 - 1.0
		# Разность соседних шумов убирает низ, оставляя сухой треск.
		buf[i] = (noise - prev * 0.85) * env * 0.6
		prev = noise
	return _make_wav(buf)


func _sfx_rotator() -> AudioStreamWAV:
	var dur := 0.13
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 34.0)
		var freq := 620.0 if t < 0.045 else 410.0
		buf[i] = signf(sin(TAU * freq * t)) * env * 0.32
	return _make_wav(buf)


func _sfx_jam() -> AudioStreamWAV:
	var dur := 0.3
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 9.0)
		var wobble := 0.6 + 0.4 * sin(TAU * 24.0 * t)
		buf[i] = signf(sin(TAU * 132.0 * t)) * env * wobble * 0.28
	return _make_wav(buf)


func _sfx_gate() -> AudioStreamWAV:
	var dur := 0.46
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 6.0)
		var a := sin(TAU * 880.0 * t) * 0.4
		var b := sin(TAU * 1320.0 * t) * 0.25 * exp(-t * 3.0)
		buf[i] = (a + b) * env * 0.5
	return _make_wav(buf)


## Звонкий «дзинь» подбора подогревателя: две гармоники с быстрым спадом.
func _sfx_heater() -> AudioStreamWAV:
	var dur := 0.42
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 8.5)
		var a := sin(TAU * 1568.0 * t) * 0.34
		var b := sin(TAU * 2349.0 * t) * 0.20 * exp(-t * 16.0)
		var c := sin(TAU * 392.0 * t) * 0.14 * exp(-t * 22.0)
		buf[i] = (a + b + c) * env * 0.7
	return _make_wav(buf)


func _sfx_defeat() -> AudioStreamWAV:
	var dur := 0.7
	var n := int(SAMPLE_RATE * dur)
	var buf := _buffer(n)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var k := t / dur
		var freq := 420.0 * pow(0.18, k)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env := (1.0 - k) * (1.0 - k)
		buf[i] = (sin(phase) * 0.55 + sin(phase * 0.5) * 0.25) * env
	return _make_wav(buf)


## Бодрый синт-луп на 125 BPM: кик на четверти, хэт на восьмые, бас по
## минорной пентатонике. Без резких частот и с умеренной амплитудой.
func _build_music_stream() -> AudioStreamWAV:
	var bars := 8
	var total := int(float(SAMPLE_RATE) * BEAT_PERIOD * 4.0 * float(bars))
	var buf := _buffer(total)

	for beat_index in range(bars * 4):
		buf = _add_kick(buf, float(beat_index) * BEAT_PERIOD, 0.85)
	for half in range(bars * 8):
		buf = _add_hat(buf, float(half) * BEAT_PERIOD * 0.5 + 0.015, 0.20)

	var pattern := [0, 0, 3, 5, 7, 5, 3, 0]
	for bar in range(bars):
		for step in range(8):
			var semi: int = pattern[step]
			if bar % 2 == 1 and step % 2 == 1:
				semi += 7
			var start := (float(bar) * 4.0 + float(step) * 0.5) * BEAT_PERIOD
			var freq := 55.0 * pow(2.0, float(semi) / 12.0)
			buf = _add_bass(buf, start, BEAT_PERIOD * 0.5, freq, 0.40)

	var wav := _make_wav(buf)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	return wav


func _add_kick(buf: PackedFloat32Array, start: float, amp: float) -> PackedFloat32Array:
	var dur := 0.22
	var n := int(float(SAMPLE_RATE) * dur)
	var offset := int(start * float(SAMPLE_RATE))
	var phase := 0.0
	for i in range(n):
		var index := offset + i
		if index >= buf.size():
			break
		var t := float(i) / float(SAMPLE_RATE)
		var freq := 46.0 + 110.0 * exp(-t * 26.0)
		phase += TAU * freq / float(SAMPLE_RATE)
		buf[index] += sin(phase) * exp(-t * 21.0) * amp
	return buf


func _add_hat(buf: PackedFloat32Array, start: float, amp: float) -> PackedFloat32Array:
	var dur := 0.045
	var n := int(float(SAMPLE_RATE) * dur)
	var offset := int(start * float(SAMPLE_RATE))
	for i in range(n):
		var index := offset + i
		if index >= buf.size():
			break
		var t := float(i) / float(SAMPLE_RATE)
		buf[index] += (randf() * 2.0 - 1.0) * exp(-t * 130.0) * amp
	return buf


func _add_bass(buf: PackedFloat32Array, start: float, dur: float, freq: float, amp: float) -> PackedFloat32Array:
	var n := int(float(SAMPLE_RATE) * dur)
	var offset := int(start * float(SAMPLE_RATE))
	for i in range(n):
		var index := offset + i
		if index >= buf.size():
			break
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 7.0) * minf(1.0, t * 220.0)
		var value := sin(TAU * freq * t) * 0.75
		value += sin(TAU * freq * 2.0 * t) * 0.18
		value += sin(TAU * freq * 3.0 * t) * 0.07
		buf[index] += value * env * amp
	return buf


func _buffer(size: int) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(size)
	buf.fill(0.0)
	return buf


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		var value := clampf(tanh(samples[i] * 1.35) * 0.88, -1.0, 1.0)
		data.encode_s16(i * 2, int(round(value * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav
