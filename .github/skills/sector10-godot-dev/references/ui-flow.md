# UI-поток: HUD, лифт, финал

## HUD и температура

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

## Тестовые зацепки

`Button` не имеет `is_empty()` — проверяй `disabled`/`visible`. Тексты читаются
через `_label_text_at(path)`; клавиши подаются через `_key_event(code)`.
