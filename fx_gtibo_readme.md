# Ветка fx/gtibo-sketchbook — 3D-эффекты gtibo/VFX-sketchbook

Источник: https://github.com/gtibo/VFX-sketchbook-Godot-4.x
Лицензия: MIT (кредит: «… from VFX sketchbook by Thibaud Goiffon»).
Импортированы папки `effects/`, `shared/`, `turner/`, `resources/`, `assets/` (кроме `fur` — 15 МБ,
к нему нет подходящего применения). Оригинальный `readme.md` — `fx_gtibo_readme.md`.

## Как посмотреть

```powershell
$G = 'G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe'
& $G --path . res://scenes/debug/demo_gtibo_fx.tscn
```

Витрина листает оригинальные preview-сцены: стрелки / A-D или клавиши 1–8, Esc — выход.

## Что внутри

| Эффект | Сцена |
|---|---|
| Портал (сквозь два портала, SubViewport) | `effects/portal/portal_preview.tscn` |
| Воронка-портал (тянет частицы) | `effects/tornado_portal/portal_preview.tscn` |
| Силовое поле (гексагоны, шейдер) | `effects/force_field/force_field_preview.tscn` |
| Огненный шар | `effects/fireball/fireball_preview.tscn` |
| Земляной удар | `effects/earth_attack/earth_attack_preview.tscn` |
| Тыквенный взрыв | `effects/halloween_explosion/halloween_explosion_preview.tscn` |
| Фейерверки | `effects/fireworks/fireworks_preview.tscn` |
| Водяная рука | `effects/water_hand/water_hand_preview.tscn` |
| Бабочки / цветочное поле | `effects/butterflies_particles/…`, `effects/flower_field/…` |

## Замечания

- Эффекты рассчитаны на перспективную камеру (внутри preview — `turner/turner.tscn`),
  наш проект — ортокадр 53°; при переносе в игру масштаб и палитру придётся подгонять.
- `assets/ground_checkerboard.gdshader`, `assets/checkerboard.svg`, `assets/dummy/` — вспомогательные
  ассеты превью; в игру их тащить не нужно.
- Рабочая ветка `main` не затронута: всё лежит только в этой ветке.
