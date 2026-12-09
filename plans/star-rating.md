# Звёзды за доставку: расчёт от минимума ходов

## Решение

`par_moves` — минимум ходов до портала, который уже умеет считать `LevelSolver.solve_level(data, true)`
(геометрия без учёта таймера, BFS по `GridSimulator`). Храним его в симуляторе, а не в JSON:
дублировать число в 11 файлах уровня незачем, солвер и так эталон.

```
звёзды = 1, если температура <= temp_cold_threshold (по умолчанию 20 °C)
       = 3, если ходов не больше par_moves
       = 2, иначе (прошёл, но не оптимально)
```

Почему так:

- «прошёл за минимум» — единственный объективный критерий мастерства; температура от него
  становится страховкой, а не основным счётом.
- Порог `par_moves` берётся из того же солвера, которым проверяются уровни, — расхождения
  между балансом и данными нет по построению.
- Если `par_moves` неизвестен (синтетические уровни в тестах), работает старое правило
  «тёплый → 3★, холодный → 1★», чтобы существующие наборы не менялись.
- Уровни с `enabled: false` (I–II) не тратят температуру: `temp_cold_threshold` не мешает им
  получать 3★ за оптимальный маршрут.

## Изменения

| Файл | Что |
|---|---|
| [`grid_simulator.gd`](../../scripts/core/grid_simulator.gd) | поля `par_moves`, `temp_cold_threshold`, `moves_made`; `moves_made += 1` в commit; `_stars_for(temp)` вместо тернарника |
| [`grid_simulator.gd`](../../scripts/core/grid_simulator.gd) | `temp_cold_threshold` читается из `temp.cold_threshold` (опционально, по умолчанию 20) |
| [`level_registry.gd`](../../scripts/core/level_registry.gd) | `load_simulator()` кладёт `sim.par_moves` из `LevelSolver.solve_level(data, true).min_moves` |
| [`hud.gd`](../../scenes/ui/hud.gd) | `show_victory_stars(n)` — дописывает «★★★» к метке уровня |
| [`main.gd`](../../scenes/main/main.gd) | на победе вызывает `_hud.show_victory_stars(res.stars)`; `_restart_session()` чистит `_shown_intros` и `_shown_dialogues` |
| [`run_level_checks.gd`](../../tests/run_level_checks.gd) | проверка: эталонный маршрут даёт 3★, `par_moves` совпадает с длиной эталона |
| [`run_stage2_checks.gd`](../../tests/run_stage2_checks.gd) | проверка: длиннее par → 2★, температура ниже порога → 1★, без par → старое правило |

## Что не меняем

- `temp_warm_threshold` (25 °C) остаётся порогом «тёплой доставки» для лифта и финального экрана —
  это отдельный контракт, звёзды его не касаются.
- Дизайн уровней и эталонные маршруты не трогаем: все они по-прежнему дают 3★.
- `# shortcut` не нужен: правило покрыто тестами целиком.
