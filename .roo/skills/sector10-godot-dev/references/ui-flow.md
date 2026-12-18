# UI-поток: HUD, лифт, финал

## HUD и температура

- Подпись `Root/LevelLabel` в кадре **не видна** (`visible = false`): текст
  `I · Алиса` остаётся для тестов и статистики, но на экран не выводится —
  куратора узнаём по портрету. Звёзды комнаты идут отдельной строкой
  `Root/StarsLabel` над портретом (`show_victory_stars`).
- Пока открыт диалог (`DialogueBox`/`NarrationBox`), весь слой HUD скрыт через
  `DialogueLayout.set_hud_hidden`: иначе температура и портрет куратора
  просвечивают сквозь панель из-за порядка CanvasLayer.
- `hud.set_temp_precise(value: float, enabled: bool, realtime := false, temp_start := 60.0)`
  — основной вызов; `set_temp(int, bool)` — устаревшая двухаргументная форма.
- В `realtime`-комнате температура показывается с десятыми (`48.5°C`), плюс
  бейдж `RealtimeBadge`. Узлы: `Root/TempLabel`, `Root/LevelLabel`,
  `Root/RealtimeBadge`, `Root/TempBarBg/TempBarFill` (полоса — **ребёнок** фона).
- `hud.set_secret_level(curator_key)` — подпись уровня вида `1.5 · Алиса`.
- Шрифт/формат оставляем как есть: тесты сверяют текст через `_label_text_at`.

## Грузовой лифт (после `level_05`)

- `hud.show_elevator(secret_unlocked: bool, golden_pass := false)`; скрытие —
  `hide_elevator()`; состояние читают `is_elevator_visible()`,
  `is_secret_unlocked()`, `secret_button_enabled()`, `elevator_hint_visible()`.
- Узлы: `Root/ElevatorOverlay/Card/Box/Floor2Button` (всегда активна, ведёт на
  `level_06`) и `SecretButton`; подписи — `HintLabel`, `PassLabel`.
- Секрет `[1.5]` открывается, только если **все** уровни `FLOOR1_TIMED`
  (`level_03`, `level_04`, `level_05`) пройдены тёплыми (`>= warm_threshold`).
  Если хоть один остыл — кнопка видна, но заблокирована с подсказкой
  «Требуется тёплая доставка на Этаже 1 (III–V)».
- Пока оверлей виден, `main._update_realtime` не тикает таймер.
- Debug-переключение `[`/`]` проходит и через `level_1_5`.

## Золотой пропуск и финал

- `hud.show_golden_pass_notice()` — уведомление после победы на `level_1_5`;
  факт пропуска хранится в состоянии забега (`main`), не в HUD.
- `hud.show_complete(stars: int, warm_deliveries: int, total_levels: int, golden_pass: bool)`
  — финальный оверлей после `level_10`. Текст: «Прототип пройден!
  (Этажи 1–2: Секторы I–X)», статистика `N из 8` по `MAIN_WARM` и строка
  «Золотой пропуск 1.5: ПОЛУЧЕН / НЕ ПОЛУЧЕН».
- Константы `main.gd`: `ELEVATOR_AFTER = "level_05"`, `FINAL_ID = "level_10"`,
  `SECRET_ID = "level_1_5"`, `FLOOR1_TIMED`, `MAIN_WARM`, `AUTO_DIALOGUES`.
- `R` на финальном оверлее перезапускает забег с `level_01` и обнуляет счётчики
  тёплых доставок и пропуска.

## Порядок слоёв (`main.tscn`)

```
10 DialogueBox      стартовый радиодиалог (proto_dialogues.json)
12 NarrationBox     intro / интерком (2 портрета, typewriter)
13 BarkToast        PlacementMode.BARK — низ-лево, 2.7 с
14 CornerToast      тост входа на уровень — верх-право, 3.0 с
20 StartScreen      ИГРАТЬ / камера
30 ComicPlayer      непрозрачный комикс, перекрывает вообще всё
```

Новые дети добавляются в конец дерева, поэтому `_unhandled_input` они получают
раньше старых. Это и нужно: комикс на слое 30 первым ловит `Esc`, а
`NarrationBox` не даёт прокликать реплики в игровой ход.

## Оверлеи и блокировки

- `main._is_overlay_open()` = `DialogueBox.is_open()` ∨ `NarrationBox.is_open()`
  ∨ `ComicPlayer.is_playing()`.
- Пока оверлей открыт: игровой ввод (WASD/стрелки/Z/R) игнорируется,
  реалтайм-таймер не тикает, тосты не показываются (`CornerToast.is_blocked`).
- `_load_level()` закрывает нарратив и прячет оба тоста — это держит
  stage3/stage4-проверки валидными.
- Комикс **не гейтит** debug-переключение уровней `[`/`]` и `KEY_2` в тестах.

## Комикс на PLAY

- `ComicPlayer` полностью непрозрачен и перекрывает всё; под ним уже открыт
  стартовый диалог `level_01`, игрок видит его сразу после последнего шага
  или `Esc`.
- Внутри кадра текст идёт по шагам: описание, затем реплики по предложениям.
  `advance()` (Space/Enter/ЛКМ/A) двигает шаг; когда шаги кадра кончились —
  открывает следующий кадр, затем листает страницу, затем `finished(false)`.
- Для музыки/озвучки: `page_started(page, title)`, `panel_started(page, panel, title)`,
  `step_started(page, panel, step, data)`; в `data` — `voice_id`, `sfx_id`,
  `who`, `speaker`, `text`, `new_text`, `kind`, `plaque`, `sentence`.
- `test_narrative` проверяет и шаги, и вёрстку: `clip_contents`, отсутствие
  пересечений кадров, отсутствие выхода за страницу, влезание текста в кадр.

## Тестовые зацепки

`Button` не имеет `is_empty()` — проверяй `disabled`/`visible`. Тексты читаются
через `_label_text_at(path)`; клавиши подаются через `_key_event(code)`.
Нарратив проверяется отдельным `test_narrative.tscn` (73 проверки): комикс,
интро, тосты, барки, интерком-фильтр, гейты ввода.
