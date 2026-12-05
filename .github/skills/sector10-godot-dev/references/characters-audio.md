# Персонажи, диалоги, звук

- **Темп важнее красоты**: сборку комнаты (`board.play_assembly()`) играем только
  при загрузке новой комнаты; при `R` и `Z` вызывается `_kill_anims()` →
  `board.kill_anims()`, который мгновенно доигрывает сборку. Никаких пауз > 0.05 с.
- **Портреты.** Единственный источник — `Portraits.get_portrait(key)`:
  если `res://assets/art/portrait_<key>.png` существует, берётся PNG, иначе
  рисуется процедурная текстура с инициалами. Ключи: `courier`, `alice`, `boris`,
  `margo`. Код подхвата не правится при появлении PNG — только положить файл и
  прогнать `--import`.
- **Диалоги.** Данные — `data/dialogues/proto_dialogues.json` (ключ = id уровня).
  `DialogueBox.show_dialogue(key)` → `true`, если диалог найден. Пока
  `is_open()`, `main.gd` игнорирует игровой ввод (WASD/стрелки/Z/R), но `Esc`
  и `Space`/`Enter`/ЛКМ обрабатывает сама панель. Автопоказ — `AUTO_DIALOGUES`
  в `main.gd` (`level_01` — Алиса, `level_06` — Борис), повторно по `L`.
  Защита от повторов — `_shown_dialogues`.
- **Звук.** `AudioManager` — дочерний узел `main`, **не автозагруз**. Шины
  `Music`/`SFX` создаются программно (`_ensure_buses()`), на `Music` висит
  `AudioEffectLowPassFilter`. Если `res://assets/audio/bgm_sector10.ogg` есть —
  играет он, иначе процедурный синт-луп 125 BPM (`BEAT_PERIOD = 0.48`).
- **SFX.** Кэш `_sfx_cache`, доступ через `_sfx_stream(id)`. Восемь id:
  `magnet`, `bump`, `crack`, `rotator`, `jam`, `gate`, `defeat`, `heater`.
- **DJ-фильтр.** `set_aim_filter(true)` уводит `cutoff_hz` к 700 за 0.08 с,
  `set_aim_filter(false)` возвращает 20000 мгновенно. Сброс фильтра обязателен
  в `_kill_anims()`, иначе он «залипнет» после undo/рестарта.
- **Бит-синхронизация** считается независимо от `AudioServer`:
  `Time.get_ticks_msec()` / 480 мс → фаза; её используют `platform_3d._process`
  (пружинка курьера, пульс неона) и `hud._process` (подёргивание портрета).
- `KEY_L`/`KEY_M` **не в Input Map** — читаются напрямую как `KEY_L`, `KEY_M`.
  `project.godot` из-за них не меняем.
- Эффекты: `board.kick_camera(dir)` (толчок ~2° с возвратом),
  `board.screen_shake(strength)` (микро-тряска при ударе/разрушении),
  `platform.spark(dir)` (искры + вспышка со стороны активной катушки),
  `board.flash_rotator(cell)` (вспышка при развороте на `R`).
- В тестах: `audio.call("_sfx_stream", "heater")`; `AudioStreamWAV` утекает на
  dummy-драйвере — это штатное предупреждение headless-прогона.
