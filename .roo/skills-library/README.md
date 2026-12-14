# Библиотека внешних скиллов

Здесь лежат выбранные скиллы из
[`gamedev-skills/awesome-gamedev-agent-skills`](https://github.com/gamedev-skills/awesome-gamedev-agent-skills)
(лицензия Apache-2.0, см. `LICENSE` и `NOTICE`), снимок коммита
`88cd631ecabee53d1a5d0bdb3e05bfab095249a8`.

Roo сканирует только `.roo/skills/` и `.roo/skills-<mode>/`, поэтому эта папка
для него **невидима** — скиллы по умолчанию выключены и не попадают в контекст.

## Как пользоваться

- **Включить на одну задачу:** прочитать `<name>/SKILL.md` (и при необходимости
  файлы из `<name>/references/`) перед началом работы по теме.
- **Включить на диалог (чтобы Roo видел скилл сам):** скопировать папку в
  `.roo/skills/<name>/`; после задачи удалить копию из `.roo/skills/`.

## Что где

| Скилл | Когда нужен |
|---|---|
| `puzzle` | сетка, undo, солвер, сложность уровней |
| `godot-gdscript-headless-testing` | headless-тесты, ненулевой exit code, CI |
| `save-systems` | сохранение прогресса, атомарная запись, миграции |
| `game-ui-ux` | HUD/меню/бабблы, фокус, доступность |
| `godot-ui-control` | Godot Control: anchors, Theme, focus neighbours |
| `game-feel` | juice: тряска, hit-stop, твины, squash/stretch |
| `audio-design` | шины, дБ, ducking, адаптивная музыка |
| `godot-audio` | Godot AudioStreamPlayer, AudioServer, лупы |
| `dialogue-systems` | диалоги/барки, JSON-граф условий, локализация |
| `game-docs` | ГДД, сверка доков с кодом (`scripts/check_docs.py`) |

## Обновление

Скопировать нужные папки из свежего клона апстрима, обновить коммит в этом
README и заново проверить, что `SKILL.md` каждого скилла имеет `name`,
совпадающий с именем папки (иначе Roo его не загрузит при временном включении).
