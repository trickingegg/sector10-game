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
- **Одна геометрия у обеих панелей.** `DialogueBox` и `NarrationBox` считают
  вёрстку одним кодом — `scripts/ui/dialogue_layout.gd` (`class_name DialogueLayout`):
  `apply(panel, viewport_size, text, font_size)` растягивает панель по фактической
  высоте текста, `fit_blocks(...)` ставит квадратные портреты по краям и поля
  текста, `content_size(...)` берёт размер от offsets (а не от `inner.size`,
  который на первом кадре нулевой), `set_hud_hidden(box, hidden)` прячет HUD на
  время диалога. Подписей под портретами нет ни на одном уровне (ноды `Name`
  удалены из tscn) — кто говорит, видно по `SpeakerLabel`. Любая правка вёрстки
  диалогов делается **только здесь**, обе панели подхватят её сами.
- **HUD на время диалога скрыт.** `CanvasLayer` HUD рисуется поверх панели, из-за
  чего температура и портрет куратора просвечивали сквозь диалог. Скрывается весь
  слой (`visible = false`), состояние детей не трогаем; `main._load_level`,
  `_show_elevator`, `_show_final` закрывают оба диалога перед показом оверлеев.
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
  `cold_delivery`, `hot_delivery`. `data/comics/*.json` — комиксы `intro`, `floor2`, `finale`.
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
- **`ComicPlayer` (слой 30).** Непрозрачный `Backdrop #05070F`, 1600×900,
  масштабируется под окно. `play()`, `advance()`, `skip()`, `is_playing()`,
  `panel_count()`, `visible_panels()`, `page_index()`, `page_count()`,
  `page_layout(page)`, `is_awaiting_panel()`, сигнал `finished(skipped)`.
  Управление: `Space/Enter/ЛКМ/A` — следующий шаг/кадр, `Esc/Start/B` — пропуск.
  Арт берётся из `assets/comic/<id>/panel_XX_base.<ext>` и слоёв `panel_XX_N.<ext>`
  (png/jpg/jpeg/webp); текст и облачка — часть картинки, UI-облачков нет.
  Если слоёв нет, кадр живёт одним шагом с базой; если нет и базы — заглушка.
- **Пауза между кадрами.** Кончились реплики кадра — новый кадр не выезжает
  сразу: `advance()` включает ожидание (`_awaiting_panel`, твин `PANEL_HOLD = 5 с`),
  следующее нажатие открывает кадр немедленно, иначе он откроется сам через 5 с.
  Таймер на `Tween`, а не на `await create_timer`: твин умирает вместе со сценой.

#### Раскладки страниц (Max Payne)

- Поле `layout` страницы в `data/comics/<id>.json` выбирает пресет из `ComicPlayer.LAYOUTS`:
  `side_by_side` (два кадра рядом во всю высоту, 55/45 — «лицо персонажа не
  теряется»), `two_stacked` (два горизонтальных друг над другом, верхний крупнее),
  `two_split` (два рядом 1.2 : 1), `max_payne_mix` (широкий сверху + два под ним),
  `single`. Пресет — таблица «строки → доли ширины», поэтому новая композиция
  добавляется одной записью в `LAYOUTS`, плеер не правится.
- Страница 1 интро — `side_by_side`, страница 2 — `two_split`, страница 3 —
  `max_payne_mix`, страница 4 — `two_stacked`.
- Сборка: `VBoxContainer` (строки) → `HBoxContainer` (кадры), `PanelContainer`
  с долей `size_flags_stretch_ratio`. Кадр кладётся прямо в строку: промежуточный
  `Control` не передаёт контейнеру минимальный размер ребёнка.
- Фон страницы — процедурная текстура (`_make_page_background`): `#05070F`,
  диагональная полутоновая сетка и виньетка. Кадры — толстая светлая рамка
  (5 px) и тень 10 px, поэтому поля читаются как страница комикса, а не как
  чёрные провалы.
- Арт — `TextureRect` с `STRETCH_KEEP_ASPECT_COVERED` на всю карточку: полей
  внутри кадра нет, «полос» не бывает.

#### Пошаговая выдача: одно предложение за нажатие

- **Шаг = одно предложение реплики.** `_build_steps` режет все `plaques` кадра
  через `_split_sentences` (`.`/`!`/`?`/`…`, внутри парных кавычек не рвётся).
  Одно нажатие `Space/Enter/ЛКМ/A` показывает ровно одно предложение: прежняя
  плашка гаснет, новая появляется на её месте. Когда предложения кончились —
  открывается следующий кадр, затем страница, затем `finished(false)`.
- **Кадры выезжают по очереди.** Кадр держит своё место в раскладке с самого
  начала, но `modulate.a = 0`, пока не придёт его очередь — `_open_panel`
  проявляет его через `_fade_in_later`. Так соседний кадр не растягивается на
  всю ширину и сетка не прыгает. **Не** используй `visible = false`: скрытый
  ребёнок выпадает из контейнера, и раскладка пересчитывается.
- Картинка шага — `panel_XX_N.png`, если файлы появятся; иначе кадр остаётся
  на базовом арте (`picture` шага = 0).
- Плашки: `line` + `tail` — речевое облачко с хвостом; `thought`/`speaker` —
  подложка без рамки. Высота облачка считается по **полному** тексту реплики,
  поэтому новые предложения не раздувают плашку и не сдвигают соседей.
  `_avoid_overlap` разводит плашки: вверх, иначе вниз, иначе по горизонтали.
- **Ловушка:** в первом кадре `_layout_bubbles` вызывается до layout-прохода,
  когда `art.size` ещё нулевой. В этом случае расчёт откладывается через
  `call_deferred` — без этого облачко остаётся нулевым и невидимым.
- Чтение состояния: `current_panel()`, `current_step()` (1-based),
  `current_panel_steps()`, `steps_visible()`, `step_count()`,
  `panel_steps(page, panel)`, `current_step_data()`.

#### Хуки под музыку и озвучку

| Сигнал | Когда | Зачем |
|---|---|---|
| `page_started(page, title)` | открылась страница; `title` — `bgm_hint` из JSON | старт фоновой музыки страницы |
| `panel_started(page, panel, title)` | открылся кадр | смена музыкальной темы/акцента |
| `step_changed(page, panel, step, data)` | сменилась картинка кадра | озвучка, SFX-акцент |
| `step_started(...)` | алиас `step_changed` | обратная совместимость, тесты |

В `data` шага лежат `voice_id`, `sfx_id` и `bgm_hint` (в JSON по умолчанию
пустые строки, ключи обязательны — это проверяет тест), а также `index`,
`kind`, `text`. Комикс **не** обращается к `AudioManager` и шинам, поэтому
`low-pass` интеркома и прицела не затрагиваются.

#### Вёрстка кадров

- Кадр (`PanelContainer`) лежит **прямо в строке `HBoxContainer`**: промежуточный
  `Control`-слот не умеет сообщать контейнеру минимальный размер ребёнка.
- `clip_contents = true` у страницы, у каждого кадра и у арта; внутренние
  отступы `FRAME_PADDING = 8`, зазоры `FRAME_GAP = 16`, отступ страницы 12.
- Арт — `SIZE_EXPAND_FILL` / `SIZE_FILL` и занимает всю карточку; текстовых
  элементов внутри кадра нет вообще.
- `test_narrative` проверяет: `clip_contents`, отсутствие пересечений кадров,
  отсутствие выхода за страницу и заполнение карточки артом.
- **Гейты в `main.gd`.** `_is_overlay_open()` = диалог ∨ нарратив ∨ комикс;
  пока он открыт, тосты молча не показываются (`is_blocked`), реалтайм-таймер
  не тикает, игровой ввод игнорируется. Комикс по дизайну **не** гейтит
  debug-переключение уровней в тестах.
- **Триггеры.** `_maybe_show_intro` (один раз на уровень, `_shown_intros`),
  `_maybe_show_entry_toast`, `_show_dialogue_for_current` (`level_01`/`level_06` —
  `DialogueBox` из `proto_dialogues.json`, иначе `NarrationBox.toggle_intercom`),
  `_bark(key)` — 3-й рестарт в комнате, разрушение гипсокартона, подбор
  подогревателя, клин ротатора, финиш 1–24 °C и ≥35 °C.
- **Бит-синхронизация** — `scenes/audio/rhythm_sync.gd` (`class_name RhythmSync`):
  общие ритм-часы (по умолчанию 125 BPM, натуральный минор от корня 0) и гамма.
  `beat_phase()`, `beat_pulse()`, `beat_wave()`, `phase_from_position()`,
  `beat_index_from_position()`, `eighth_phase_from_position()`. Фаза считается
  от `Time.get_ticks_msec()` (работает в headless); `AudioManager` раз в 2 сек
  подтягивает клок к позиции трека (`sync_rhythm_to_music()`), а в headless
  `music_position()` = 0, поэтому клок остаётся на тиках. Её используют
  `board_3d._process` (пульс портала, манипуляторы, подогреватели),
  `platform_3d._process` (пружинка курьера, пульс неона) и `hud._process`
  (портрет, кнопка лифта).
- **Тональность/события.** `RhythmSync.EVENT_DEGREES` — диапазон ступеней гаммы
  на событие: `bump`/`defeat` 0–1, `crack` 0–2, `jam` 1–2, `magnet` 4–6,
  `rotator` 4–5, `gate`/`heater` 5–6. `pitch_for_event(id, variant)` берёт
  ступень со сдвигом по `variant`, `semitone_for_degree()` продолжает гамму в
  октавы вверх/вниз. `AudioManager.play_rhythm_sfx(event, variant)` ставит
  `pitch_scale` и мгновенно играет основной SFX; если `in_pocket()` (событие
  ближе `POCKET_WINDOW = 0.08` доли к доле/восьмой) — сверху тихий
  `pocket_accent` (SFX-пул `-8 dB`), без задержки ввода. `main.gd` вызывает
  `play_rhythm_sfx` для `magnet`, `bump`, `crack`, `rotator`, `jam`, `gate`,
  `defeat`, `heater`; `play_sfx(id)` остался для комиксов/внешних файлов.
- **Подмена трека.** Правь `RhythmSync.PRESETS` (или `--` словарь в
  `apply_rhythm_config({"bpm", "root_semitone", "scale_semitones"})`) — `BPM`
  в `AudioManager` остаётся только для процедурного синт-лупа.
- Проверка: `res://scenes/debug/test_rhythm.tscn` (35 проверок: фаза, гамма,
  переопределение конфига, привязка AudioManager, `play_rhythm_sfx`).
- `KEY_L`/`KEY_M` **не в Input Map** — читаются напрямую как `KEY_L`, `KEY_M`.
  `project.godot` из-за них не меняем.
- Эффекты: `board.kick_camera(dir)` (толчок ~2° с возвратом),
  `board.screen_shake(strength)` (микро-тряска при ударе/разрушении),
  `platform.spark(dir)` (искры + вспышка со стороны активной катушки),
  `board.flash_rotator(cell)` (вспышка при развороте на `R`).
- В тестах: `audio.call("_sfx_stream", "heater")`; `AudioStreamWAV` утекает на
  dummy-драйвере — это штатное предупреждение headless-прогона.
