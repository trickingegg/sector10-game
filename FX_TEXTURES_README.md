# Ветка fx/vfx-textures-3d — текстуры частиц RPicster (CC0)

Источник: https://github.com/RPicster/Godot-particle-and-vfx-textures
Лицензия: **CC0 1.0** (без атрибуции).
Скопированы только альфа-версии 256×256 (12 текстур: 4 `effect_*`, 8 `spotlight_*`) и
несколько примеров из `particle_examples` (`floaty_*`, `offset_glow`, `random_selection`).
`LICENSE.txt` — оригинальная лицензия. Исходный demo-проект и .blend не копировались.

## Как посмотреть

```powershell
$G = 'G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe'
& $G --path . res://scenes/debug/demo_textures_fx.tscn
```

Витрина ставит 6 пресетов `CPUParticles3D` с этими текстурами на ортокамеру 53°,
пол 6×6 как у нашей доски и тёмный фон:
искры (`effect_1`), глоу-вспышка (`spotlight_4`), сфера огня (`effect_2`), звёзды
(`spotlight_6`), вихрь (`effect_4`), вспышка-звезда (`spotlight_7`).
Стрелки / A-D или 1–6, Esc — выход.

## Зачем это нам

Наши текущие искры (`platform_3d.spark`) и вспышки — однотонные квады
(`QuadMesh` + `BLEND_MODE_ADD`). Если заменить `albedo_texture` на эти мягкие
радиальные текстуры, частицы сразу получат глоу-профиль без шейдеров. Это
расходник, а не готовая «сцена эффекта»: сам эффект всё равно собирается из
`CPUParticles3D` в наших сценах.

## Файлы

- `assets/vfx_textures/alpha/` — 256×256 alpha: `effect_1..4.png`, `spotlight_1..8.png`.
- `assets/vfx_textures/extra/` — `floaty_32/64/128.png`, `offset_glow.png`,
  `random_selection.png`.
- `assets/vfx_textures/LICENSE.txt` — CC0.

Рабочая ветка `main` не затронута.
