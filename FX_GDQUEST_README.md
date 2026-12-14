# Ветка fx/gdquest-vfx — 3D-эффекты GDQuest godot-4-VFX-assets

Источник: https://github.com/gdquest-demos/godot-4-VFX-assets
Лицензия: **код/шейдеры/сцены — MIT**, **арт-ассеты (текстуры, модели) — CC-BY-NC-SA 4.0**
(некоммерческая; для коммерческой сборки арт нужно заменить или взять другой пак).
Скопированы `effects/3d_flame`, `effects/3d_hologram`, `effects/3d_smoke_explosion`, `shared/mesh`
(2D-эффекты, материалы и paintball-маркер для нашей 3D-сцены не нужны — не копировались).

## Как посмотреть

```powershell
$G = 'G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe'
& $G --path . res://scenes/debug/demo_gdquest_fx.tscn
```

Стрелки / A-D или 1–3 — переключение, Esc — выход.

## Что внутри

- `effects/3d_flame` — пламя на quad-меше с SDF-шейдером (`flame.gdshader`, `flame_sdf.png`).
- `effects/3d_hologram` — голограмма на `godot_head.obj` через visual shader.
- `effects/3d_smoke_explosion` — дымовой взрыв: MeshInstance3D + AnimationPlayer (`poof`), сам удаляется по окончании.

## Замечания

- Preview-камера у пламени и голограммы перспективная (`fov=45`), у нас ортокадр 53° — размеры и
  глубину свечения придётся подгонять.
- `smoke_explosion` одноразовый (`queue_free` после анимации) — для повторного показа нужно перезапускать сцену.
- Рабочая ветка `main` не затронута: всё лежит только в этой ветке.
