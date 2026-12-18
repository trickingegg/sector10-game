extends Node

## Headless-проверка ритм-часов и музыкального подбора pitch_scale.
## Запуск:
##   <godot> --headless --path <проект> res://scenes/debug/test_rhythm.tscn
## Код возврата 1, если хотя бы одна проверка провалена.

var _checks := 0
var _failures := 0


func _ready() -> void:
	print("=== Sector-10: ритм-часы и гамма ===")
	_check_phase()
	_check_scale_and_pitch()
	await _check_audio_binding()
	print("---")
	if _failures == 0:
		print("ИТОГ: %d проверок пройдено" % _checks)
	else:
		printerr("ИТОГ: %d из %d проверок провалено" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _check_phase() -> void:
	print("-- фаза бита --")
	RhythmSync.reset_config()
	_check("ритм: BPM по умолчанию 125", is_equal_approx(RhythmSync.bpm(), 125.0))
	_check("ритм: период доли 0.48 с", is_equal_approx(RhythmSync.beat_period(), 0.48))
	_check("ритм: фаза в начале доли 0.0",
		is_zero_approx(RhythmSync.phase_from_position(0.0)))
	_check("ритм: фаза на середине доли 0.5",
		is_equal_approx(RhythmSync.phase_from_position(0.24), 0.5))
	_check("ритм: фаза перед следующей долей ~1.0",
		RhythmSync.phase_from_position(0.479) > 0.99)
	_check("ритм: номер доли от позиции", RhythmSync.beat_index_from_position(0.95) == 1)
	_check("ритм: фаза восьмой на 0.12 с = 0.5",
		is_equal_approx(RhythmSync.eighth_phase_from_position(0.12), 0.5))
	_check("ритм: подхват в долю на старте", RhythmSync.in_pocket_at(0.0))
	_check("ритм: подхват на восьмой тоже в кармане", RhythmSync.in_pocket_at(0.24))
	_check("ритм: между восьмыми — не в кармане", not RhythmSync.in_pocket_at(0.12))
	_check("ритм: окно подхвата настраивается",
		not RhythmSync.in_pocket_at(0.12, 0.01) and RhythmSync.in_pocket_at(0.02, 0.12))
	RhythmSync.reset_clock()
	var phase := RhythmSync.beat_phase()
	_check("ритм: beat_phase() в диапазоне 0..1", phase >= 0.0 and phase < 1.0)
	_check("ритм: beat_pulse() = 1 - фаза",
		is_equal_approx(RhythmSync.beat_pulse(), 1.0 - RhythmSync.beat_phase()))


func _check_scale_and_pitch() -> void:
	print("-- гамма и pitch_scale --")
	RhythmSync.reset_config()
	var scale_degrees := RhythmSync.scale_semitones()
	_check("ритм: натуральный минор по умолчанию",
		scale_degrees == [0, 2, 3, 5, 7, 8, 10])

	_check("ритм: ступень 0 — корень", RhythmSync.semitone_for_degree(0) == 0)
	_check("ритм: ступень 2 — малая терция (3)",
		RhythmSync.semitone_for_degree(2) == 3)
	_check("ритм: ступень 7 — октава (12)",
		RhythmSync.semitone_for_degree(7) == 12)
	_check("ритм: отрицательная ступень ниже корня",
		RhythmSync.semitone_for_degree(-1) == -2)

	var pitch_c4 := RhythmSync.pitch_for_degree(0)
	_check("ритм: pitch корня = 1.0", is_equal_approx(pitch_c4, 1.0))
	var fifth := RhythmSync.pitch_for_degree(4)
	_check("ритм: квинта ~1.498", absf(fifth - 1.4983) < 0.001)

	var bump_pitch := RhythmSync.pitch_for_event("bump")
	var magnet_pitch := RhythmSync.pitch_for_event("magnet")
	var gate_pitch := RhythmSync.pitch_for_event("gate")
	_check("ритм: удар ниже рывка", bump_pitch < magnet_pitch)
	_check("ритм: портал выше рывка", gate_pitch > magnet_pitch)
	_check("ритм: неизвестное событие = 1.0",
		is_equal_approx(RhythmSync.pitch_for_event("unknown"), 1.0))
	var bump_a := RhythmSync.pitch_for_event("bump", 0)
	var bump_b := RhythmSync.pitch_for_event("bump", 1)
	_check("ритм: разброс по варианту даёт разные ступени", not is_equal_approx(bump_a, bump_b))
	_check("ритм: разброс зацикливается",
		is_equal_approx(RhythmSync.pitch_for_event("bump", 2), bump_a))

	RhythmSync.set_config({"bpm": 100.0, "root_semitone": 2,
		"scale_semitones": [0, 2, 4, 5, 7, 9, 11]})
	_check("ритм: переопределение BPM работает", is_equal_approx(RhythmSync.bpm(), 100.0))
	_check("ритм: переопределение корня работает",
		RhythmSync.semitone_for_degree(0) == 2)
	RhythmSync.set_config({"bpm": -1.0, "scale_semitones": []})
	_check("ритм: некорректный конфиг не ломает BPM",
		is_equal_approx(RhythmSync.bpm(), 100.0))
	RhythmSync.reset_config()
	_check("ритм: reset_config возвращает 125 BPM",
		is_equal_approx(RhythmSync.bpm(), 125.0))


func _check_audio_binding() -> void:
	print("-- аудио привязка --")
	var audio: AudioManager = load("res://scenes/audio/audio_manager.tscn").instantiate()
	add_child(audio)
	await get_tree().process_frame
	_check("ритм: AudioManager видит тот же период бита",
		is_equal_approx(audio.beat_period(), RhythmSync.beat_period()))
	audio.apply_rhythm_config({"bpm": 150.0})
	_check("ритм: AudioManager переопределяет BPM",
		is_equal_approx(audio.bpm(), 150.0) and is_equal_approx(audio.beat_period(), 0.4))
	audio.apply_rhythm_preset("sector10")
	_check("ритм: пресет возвращает 125 BPM", is_equal_approx(audio.bpm(), 125.0))

	var stream: AudioStream = audio.call("_sfx_stream", "pocket_accent")
	_check("ритм: акцент подхвата сгенерирован",
		stream is AudioStreamWAV and stream.get_length() > 0.05)

	audio.play_rhythm_sfx("magnet", 0)
	audio.play_rhythm_sfx("bump", 1)
	audio.play_rhythm_sfx("crack", 2)
	_check("ритм: play_rhythm_sfx запускается без ошибок", true)
	var players: Array = audio.get("_sfx_players")
	var non_unity := false
	for player in players:
		var p: AudioStreamPlayer = player
		if p.playing and not is_equal_approx(p.pitch_scale, 1.0):
			non_unity = true
	_check("ритм: проигранные SFX получили pitch != 1.0", non_unity)

	audio.queue_free()
	await get_tree().process_frame


func _check(message: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("PASS: " + message)
	else:
		_failures += 1
		printerr("FAIL: " + message)
