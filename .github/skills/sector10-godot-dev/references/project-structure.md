# Структура проекта Sector-10

```
data/levels/level_XX.json     уровни (0-based!): level_01..level_10 + level_1_5 (секрет)
data/dialogues/proto_dialogues.json  радиодиалоги (level_01 — Алиса, level_06 — Борис)
data/localization/{ru,en}.json
scripts/core/grid_simulator.gd  вся игровая логика, class_name GridSimulator
scripts/core/level_solver.gd    BFS + validate_sequence, class_name LevelSolver
scripts/core/level_registry.gd  автозагрузка LevelRegistry
scripts/ui/portraits.gd         Portraits: PNG из assets/art/ или процедурный портрет
scenes/main/main.{gd,tscn}      точка входа: ввод, загрузка уровней, анимации хода
scenes/board/board_3d.{gd,tscn} 3D-доска: пол, стены, пропсы, портал, ротаторы, подогреватели
scenes/platform/platform_3d.{gd,tscn} платформа 2x1 со Sprite3D-курьером
scenes/ui/hud.{gd,tscn}         HUD: температура, номер уровня, портрет, оверлеи лифта и финала
scenes/ui/dialogue_box.{gd,tscn} радиодиалог: панель, портреты, typewriter
scenes/audio/audio_manager.{gd,tscn} музыка 125 BPM, SFX, шины Music/SFX, low-pass
scenes/debug/test_solver.{gd,tscn}  смоук: солвер по I–X + секрет 1.5, undo, подогреватели, realtime
scenes/debug/test_stage2.{gd,tscn}  headless-проверки диорамы (доска/платформа/HUD)
scenes/debug/test_stage3.{gd,tscn}  headless-проверки персонажей, диалогов, звука, лифта
tests/run_level_checks.gd       headless-тесты уровней и ядра
tests/run_stage2_checks.gd      логика проверок диорамы (запускается через test_stage2.tscn)
tests/run_stage3_checks.gd      логика проверок Этапа 3 (запускается через test_stage3.tscn)
tools/godot.cmd                 обёртка над Godot
docs/                           приложения и выгрузки (не игровые данные)
```

Реестр уровней сам обходит `data/levels/*.json` и сортирует их по числовому ключу
`LevelRegistry.sort_key()`: `level_07` → `7.0`, `level_1_5` → `1001.5`, поэтому
секрет всегда стоит в конце списка. Имя файла — источник порядка, поле `order`
не нужно. `main_paths` содержит только 10 основных комнат; секреты отсекает
`is_secret_path()`. Итог в консоли: `LevelRegistry: 11 уровней найдено (10 основных)`.
