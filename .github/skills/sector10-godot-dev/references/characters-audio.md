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
- **Low-pass интеркома.** `set_intercom_filter(true)` → 900 Гц за 0.25 с,
  `false` → 20000. Приоритет в `_apply_filters()`: прицел (700) > интерком (900) >
  норма (20000). `is_intercom_filter_active()` читают тесты.
  `_apply_filters()` зовётся из `_kill_anims()`, поэтому undo/рестарт фильтр снимает.

## Нарратив (сценарий V2)

- **Данные.** `data/narrative/narrative.json` — по каждому `level_XX` есть
  `intro` (пауза, 2–4 строки), `entry_toast` (3.0 с, без паузы),
  `intercom_1` / `intercom_2`. `barks.json` — `drywall`, `heater`, `jam`,
  `cold_delivery`, `hot_delivery`. `comic.json` — 2 страницы × 4 кадра.
  Всё грузится через `NarrativeData` (`scripts/core/narrative_data.gd`):
  `load_json`, `level_lines(db, level_id, section)`, `pick(list)`,
  `line_text(line)`, `speaker_name(line)`, `speaker_color(who)`.
- **Цвета спикеров.** КУРЬЕР `#FF2E43` (в UI-подписях `#FF6B7A` — читаемость),
  АЛИСА `#00E5FF`, БОРИС `#FFAA00`, МАРГО `#B36BFF`.
- **`NarrationBox` (слой 12).** Интро и интерком в одной панели: слева портрет
  курьера, справа — первый не-курьер. `show_intro(level_id)`,
  `open_intercom(level_id, slot)`, `toggle_intercom(level_id)` (1→2→1 с фолбэком
  на единственный слот), `advance()`, `close()`, `has_intro/has_intercom`,
  `mode()` (`""`/`intro`/`intercom`), `line_count()`, сигналы
  `narration_opened(mode, level_id)` / `narration_closed`. Typewriter
  `TYPE_SPEED = 46` симв/с, клик/Enter сразу дописывает строку.
  Раскладка портретов пересчитывается на `Inner.resized` — **не полагайся на
  `_inner.size` сразу в `_ready()`**: контейнер получает размер только после
  первого layout-прохода.
- **`CornerToast` (два экземпляра).** `CornerToast` — слой 14, `placement = "toast"`,
  верх-право; `BarkToast` — слой 13, `placement = "bark"`, низ-лево.
  `show_line(kind, line) -> bool` (пустая строка / открытый оверлей / кулдаун → `false`),
  `hide_now()`, `is_visible_now()`, `bark_ready_in_msec()`. Держок: тост 3.0 с,
  барк 2.7 с; кулдаун барков глобальный — 25 с (`BARK_COOLDOWN_MSEC`).
  Смещение анимируется через `offset_top/offset_bottom`, а не `position`:
  у узла включены анкоры, `position` пересчитывается движком.
- **`IntroComic` (слой 30).** Непрозрачный `Backdrop #05070F`, 1600×900,
  масштабируется под окно. `play()`, `advance()`, `skip()`, `is_playing()`,
  `panel_count()`, `visible_panels()` (открытые кадры), `page_index()`,
  `page_count()`, сигнал `finished(skipped)`. Управление:
  `Space/Enter/ЛКМ/A` — следующий шаг/кадр, `Esc/Start/B` — пропуск.
  PNG берётся из `assets/comic/panel_01..08.png`, иначе процедурная заглушка.

#### Пошаговое раскрытие (Max Payne)

- Кадр дробится на `steps`: сначала `description` (весь текст описания),
  затем каждая плашка — по предложениям (`.`, `!`, `?`, `…` с сохранением знаков).
  Длинный внутренний монолог так раскрывается частями, каждая реплика
  разных персонажей — отдельный шаг.
- `advance()` двигает шаг внутри кадра; когда шаги кончились — открывает
  следующий кадр (при необходимости листая страницу); после последнего шага
  8-го кадра испускает `finished(false)` и отдаёт управление `level_01`.
- Новый шаг проявляется мягко: `modulate.a` 0.55 → 1.0 за `STEP_FADE = 0.18`.
- Чтение состояния: `current_panel()`, `current_step()` (1-based),
  `current_panel_steps()`, `steps_visible()`, `step_count()`,
  `panel_steps(page, panel)`, `current_step_data()`.

#### Хуки под музыку и озвучку

| Сигнал | Когда | Зачем |
|---|---|---|
| `page_started(page, title)` | открылась страница | старт фоновой музыки страницы |
| `panel_started(page, panel, title)` | открылся кадр | смена музыкальной темы/акцента |
| `step_started(page, panel, step, data)` | раскрылся шаг | озвучка реплики, SFX-акцент |

В `data` шага лежат `voice_id` и `sfx_id` (в JSON по умолчанию пустые строки,
ключи обязательны — это проверяет тест), а также `kind`, `who`, `speaker`,
`text` (накопленный текст реплики), `new_text` (только новый фрагмент),
`plaque`, `sentence`. Комикс **не** обращается к `AudioManager` и шинам,
поэтому `low-pass` интеркома и прицела не затрагиваются.

#### Вёрстка кадров

- Кадр (`PanelContainer`) лежит **прямо в `GridContainer`**: промежуточный
  `Control`-слот не умеет сообщать контейнеру минимальный размер ребёнка, и
  кадр получал высоту больше ячейки, из-за чего `clip_contents` срезал низ.
- `clip_contents = true` у страницы, у каждого кадра и у арта; внутренние
  отступы `FRAME_PADDING = 14`, зазоры сетки `GRID_GAP = 18`.
- Арт — `SIZE_EXPAND_FILL` с `custom_minimum_size.y = 40`; заголовок, описание
  и контейнер плашек стоят в `SIZE_FILL` и получают собственный минимум первыми.
  Поэтому арт забирает только остаток и **никогда** не выдавливает текст.
- `autowrap_mode = AUTOWRAP_WORD_SMART` у заголовка, описания, имени спикера и
  реплики; `clip_text`/`max_lines_visible` **не** используются — фраза не
  обрывается на середине слова.
- `test_narrative` проверяет это напрямую: `clip_contents`, отсутствие
  пересечений кадров, отсутствие выхода за страницу и
  `column.get_combined_minimum_size().y <= frame.size.y`.
- **Гейты в `main.gd`.** `_is_overlay_open()` = диалог ∨ нарратив ∨ комикс;
  пока он открыт, тосты молча не показываются (`is_blocked`), реалтайм-таймер
  не тикает, игровой ввод игнорируется. Комикс по дизайну **не** гейтит
  debug-переключение уровней в тестах.
- **Триггеры.** `_maybe_show_intro` (один раз на уровень, `_shown_intros`),
  `_maybe_show_entry_toast`, `_show_dialogue_for_current` (`level_01`/`level_06` —
  `DialogueBox` из `proto_dialogues.json`, иначе `NarrationBox.toggle_intercom`),
  `_bark(key)` — 3-й рестарт в комнате, разрушение гипсокартона, подбор
  подогревателя, клин ротатора, финиш 1–24 °C и ≥35 °C.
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
