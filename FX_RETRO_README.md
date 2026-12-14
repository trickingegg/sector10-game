# Ветка fx/free-retro-3d — flipbook-эффекты cs5475/free-retro-3d-effects

Источник: https://github.com/cs5475/free-retro-3d-effects
Лицензия: **CC0 1.0** (можно всё, без указания автора).
Папка скопирована целиком в корень как `free-retro-3d-effects/` (сцены ссылаются на этот путь).

## Как посмотреть

```powershell
$G = 'G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe'
& $G --path . res://scenes/debug/demo_retro_fx.tscn
```

Стрелки / A-D или 1–6 — переключение, Esc — выход. Сцена ставит на пол плоскость,
ортокамеру 45° и крутит выбранный `AnimatedSprite3D`.

## Что внутри

| Эффект | Кадры | Сцены |
|---|---|---|
| `explosion` | 8 кадров, 12 fps, once | `explosion-n64.tscn` (linear), `explosion-ps1.tscn` (nearest, 1-bit) |
| `flame` | 12 кадров, 12 fps, loop | `flame-n64.tscn`, `flame-ps1.tscn` |
| `smoke` | 12 кадров, 12 fps, loop | `smoke-n64.tscn`, `smoke-ps1.tscn` |

Каждый эффект — 4×4 атлас 128×128 (кадр 32×32) в трёх вариантах: полный цвет,
1-bit (жёсткая альфа) и серый для тонирования. Рядом JSON с метаданными и `.tres`
`SpriteFrames`.

## Замечания

- Это 2D-биллборды (`AnimatedSprite3D`), как и наш pixelfx-подход; в 3D-диораме они
  сядут в ту же нишу, но с «ретро»-стилистикой N64/PS1, а не пиксель-арт.
- `pixel_size = 0.03125` (32 px = 1 unit); демо-сцена удваивает до 0.0625.
- Взрыв одноразовый — для повтора пересоздайте узел или вызовите `play("default")`.
- Рабочая ветка `main` не затронута.
