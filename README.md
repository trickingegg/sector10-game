# Sector-10: Emergency Delivery

A 2.5D tactical grid puzzle built with **Godot 4.7** (Forward+ renderer). You drive a
magnetic cargo loader that is exactly **two tiles long**, it slides until something
stops it, and it has to reach the goal before the cargo freezes.

![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)

## What you do

- The platform always occupies **2 cells** (2x1 or 1x2). Its orientation is derived
  from the occupied cells, never stored.
- A move slides **until it hits something**, including through chains of drywall.
- **Edge grab**: if one of the two cells is blocked, the other one may hang over a
  single column, and that is a valid position.
- Rotators turn the platform 90 degrees (`cw` / `ccw`, a full reverse is not allowed).

Tile legend:

| Tile | Meaning |
|---|---|
| `#` | wall |
| `X` | void (defeat) |
| `L` | laser (defeat while active) |
| `D` | drywall (breaks on impact) |
| `R` | rotator |
| `E` | portal (exit / entry to the next room) |
| `B` | button / lock |
| `P` | start |
| `G` | goal |
| `.` | floor |

Temperature: you start at **60 degrees**, every valid move costs `step_cost`
(the final move included). Above `25` you are rated 2-3 stars, `1..25` gives 1 star,
and at `<= 0` the cargo freezes and the run is lost. **Heaters** add `+15` while the
platform slides over them (capped at 60) and disappear from the board. One level runs
in **real time** and drains temperature on a timer instead of per move.

The game ships with **10 main levels plus one real-time secret level**, stitched
together with portals into six acts.

## Controls

| Action | Keys |
|---|---|
| Move | `W` `A` `S` `D` / arrow keys |
| Undo | `Z` |
| Restart room | `R` |
| Comms log / intercom (1 → 2 → 1) | `L` (or gamepad `Back`) |
| Toggle mute | `M` |
| Toggle camera | `C` |
| Aim / highlight target | `Shift` or right mouse button |
| Debug: previous / next level | `[` / `]` |
| Elevator overlay: pick floor | `1` / `2` |
| Dismiss final overlay | `Enter` |
| Intro comic: next text step (then next panel) | `Space` / `Enter` / LMB / gamepad `A` |
| Intro comic: skip the whole comic | `Esc` / gamepad `Start` / `B` |

Movement is bound through the Input Map on physical keycodes, so it does not depend
on the keyboard layout.

## Running

Requires **Godot 4.7** (standard build, Forward+ renderer).

```bash
# Editor
#   open project.godot and press F5

# From a terminal
godot --path . res://scenes/main/main.tscn
```

Main scene: `res://scenes/main/main.tscn`.
Windows export steps (editor and CLI) are in [docs/export_windows.md](docs/export_windows.md).

## Tests

All checks are headless scenes or scripts, so they run in CI or locally without a
window. Replace `godot` with your console binary:

```bash
godot --headless --path . --import                          # reimport assets
godot --headless --path . --script res://tests/run_level_checks.gd
godot --headless --path . res://scenes/debug/test_solver.tscn
godot --headless --path . res://scenes/debug/test_stage2.tscn
godot --headless --path . res://scenes/debug/test_stage3.tscn
godot --headless --path . res://scenes/debug/test_stage4.tscn
godot --headless --path . res://scenes/debug/test_narrative.tscn
godot --headless --path . --quit-after 180 res://scenes/main/main.tscn   # smoke test
```

| Suite | Covers | Expected |
|---|---|---|
| `run_level_checks.gd` | BFS route and remaining temperature for every level against the design doc | every level `OK` |
| `test_solver.tscn` | solver, undo after a move and after a defeat | all checks pass |
| `test_stage2.tscn` | 3D diorama: board, platform, HUD, heat visuals, spark exhaust, perimeter walls | 214 checks |
| `test_stage3.tscn` | characters, portraits, dialogues, audio, elevator overlay | 163 checks |
| `test_stage4.tscn` | main screen integration and Input Map | 39 checks |
| `test_narrative.tscn` | intro comic steps/layout, intros, entry toasts, radio barks, intercom low-pass, input gates | 93 checks |
| `test_pixel_fx.tscn` | pixelfx sheets: JSON metadata, AtlasTexture frames, 3D portal sprite, 2D transition overlay | all checks pass |

## Project layout

```
scripts/core/       grid_simulator.gd (all game rules), level_registry.gd, level_solver.gd,
                    narrative_data.gd (narrative JSON + speaker colors)
scenes/main/        entry point and screen flow
scenes/board/       board_3d.gd: grid, walls, props, portals, heaters
scenes/platform/    platform_3d.gd: platform, coils, sparks, aim highlight
scenes/ui/          HUD, dialogue box, narration box (intro/intercom), corner toast, start screen
scenes/             intro_comic.gd: fully opaque 2-page intro comic
scenes/audio/       audio manager (music, SFX, beat sync, aim/intercom low-pass)
scenes/debug/       headless test scenes
scripts/ui/         portraits
data/levels/        level definitions (JSON, 0-based coordinates)
data/localization/  ru / en strings
data/dialogues/     starter radio dialogues (proto_dialogues.json)
data/narrative/     narrative.json, barks.json, comic.json
assets/comic/       panel_01..08.png (procedural placeholders are used when missing)
assets/fx/          pixelfx sprite sheets + Aseprite JSON (MIT, see LICENSE.txt / NOTICE.md)
tests/              level and stage checks
docs/               export guide, simulator reference, AI integration notes
```

The rule of thumb: **all gameplay logic lives in `scripts/core/grid_simulator.gd`**.
Scenes only replay a `MoveResult` and draw state, they never reimplement movement
geometry.

## Documentation

- [docs/grid_simulator.gd.md](docs/grid_simulator.gd.md): core simulation engine reference
- [docs/export_windows.md](docs/export_windows.md): building the Windows binary
- [docs/ai-integrations.md](docs/ai-integrations.md): Google Drive MCP and Gemini CLI setup
- Two Russian-language design documents live in the repo root: the original game
  design document (`ГДД_ Срочная доставка в Сектор-10.md`) and the level tables
  (`Уровни I–VI (JSON, 0-based).md`)

## Notes

- Level JSON coordinates are 0-based and `y` grows downwards.
- Art in `assets/art/` is AI-generated placeholder material.
- The project expects Windows paths for the local Godot install; only `docs/` mentions
  them, everything else is portable.
