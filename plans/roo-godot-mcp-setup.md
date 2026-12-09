# Подключение Godot MCP и скиллов к Roo

> **Статус: выполнено и проверено.** `google-drive` в итоге включён (был выключен в
> первом варианте плана): вместо `"disabled": true` используется `"disabledTools"` со
> ~124 именами, доступны 7 читающих инструментов. Проверено живыми вызовами
> `listGoogleDocs` и `getDocumentInfo` после `Developer: Reload Window`.

## Проблема

У Copilot доступ к `godot` (14 инструментов) и `google-drive` (5 инструментов) идёт из
проектного [`.mcp.json`](../.mcp.json). Roo читает **свой** конфиг и сейчас видит пустой
`mcpServers` в
`C:\Users\trick\AppData\Roaming\Code\User\globalStorage\rooveterinaryinc.roo-cline\settings\mcp_settings.json`.

Скилл [`SKILL.md`](../.github/skills/sector10-godot-dev/SKILL.md) лежит в `.github/`, который Roo
нативно не читает; `AGENTS.md` подхватился только потому, что это стандартный файл правил.

## Целевая архитектура

```mermaid
flowchart LR
    subgraph ProjectRepo[Репозиторий sector10]
        ROOMCP[.roo/mcp.json]
        ROORULES[.roo/rules/*.md]
        ROOSKILL[.roo/skills/sector10-godot-dev/]
        SHARED[.github/skills/... SKILL.md]
    end
    subgraph Global[Глобально на G:]
        GODOTBIN[godot-mcp build/index.js]
        DRIVEBIN[google-drive-mcp dist/index.js]
        GODOTEXE[Godot 4.7.2 console exe]
    end
    ROOMCP --> GODOTBIN --> GODOTEXE
    ROOMCP --> DRIVEBIN
    ROOSKILL --> SHARED
    ROORULES --> ROOSKILL
```

Ключевые отличия Roo от Copilot:

| Возможность | Copilot | Roo |
|---|---|---|
| Файл MCP | `.mcp.json` в корне | `.roo/mcp.json` в проекте (или глобальный `mcp_settings.json`) |
| Белый список инструментов | поле `tools: ["*"]` | поля нет, есть чёрный список `disabledTools: []` |
| Правила | `AGENTS.md` | `.roo/rules/*.md` (читаются рекурсивно, по алфавиту) |
| Скиллы | `.github/skills/` | `.roo/skills/<name>/SKILL.md` |

## Шаг 1. Создать `.roo/mcp.json`

Проектный конфиг предпочтительнее глобального: он версионируется вместе с репозиторием и не
навязывает серверы другим проектам.

Содержимое (обратите внимание на двойные обратные слэши — это JSON):

```json
{
  "mcpServers": {
    "godot": {
      "command": "node",
      "args": [
        "G:\\programs\\npm-global\\node_modules\\@coding-solo\\godot-mcp\\build\\index.js"
      ],
      "env": {
        "GODOT_PATH": "G:\\programs\\Godot\\4.7.2\\Godot_v4.7.2-stable_win64_console.exe",
        "DEBUG": "false"
      },
      "alwaysAllow": [
        "get_project_info",
        "list_projects",
        "get_debug_output"
      ],
      "disabled": false,
      "timeout": 120
    },
    "google-drive": {
      "command": "node",
      "args": [
        "G:\\programs\\npm-global\\node_modules\\@piotr-agier\\google-drive-mcp\\dist\\index.js"
      ],
      "env": {
        "XDG_CONFIG_HOME": "G:\\programs\\config",
        "GOOGLE_DRIVE_MCP_AUTH_PORT": "3000"
      },
      "disabled": true,
      "disabledTools": [],
      "timeout": 120
    }
  }
}
```

Почему `google-drive` выключен:

- у Roo нет поля `tools`, которым Copilot урезает сервер до 5 инструментов;
- полный Drive-сервер = 131 инструмент ≈ **40 500 токенов в каждом запросе** (см.
  [`AGENTS.md`](../AGENTS.md:36) и [`docs/ai-integrations.md`](../docs/ai-integrations.md:204));
- поэтому сервер ставим в `"disabled": true`, а включаем по необходимости через панель
  **MCP Servers** → включить и сразу заполнить `disabledTools` именами, которые не нужны.

Чтобы получить имена для `disabledTools`: включить сервер на панели Roo, открыть его список
инструментов, отметить нужные пять (`search`, `getDocumentInfo`, `readGoogleDoc`,
`getGoogleDocContent`, `listFolder`) как разрешённые, а остальные вписать в `disabledTools`.
После правки — `Developer: Reload Window`.

## Шаг 2. Правила для Roo — `.roo/rules/01-project-rules.md`

Копия [`AGENTS.md`](../AGENTS.md) (Roo читает `.roo/rules/` рекурсивно). Текст ниже —
дословно текущий `AGENTS.md`, плюс одна строка про Roo-конфиг.

````md
# Правила работы в этом репозитории

Короткие правила для ИИ-агентов (Copilot, Gemini CLI, Roo). Конвенции по самой игре —
в `.roo/skills/sector10-godot-dev/SKILL.md` (копия `.github/skills/sector10-godot-dev/`).

## Делегирование субагентам

Главный критерий: **объём работы заметно больше объёма нужного мне ответа → делегируй.**
Субагент тратит свой контекст, а возвращает только выжимку.

**Делегируй:**
- археологию в больших, минифицированных или сгенерированных файлах;
- чтение логов, трейсов, стектрейсов, вывода упавших тестов;
- вопросы «как устроено X» по многим файлам сразу и широкий поиск по репозиторию;
- длинные сборки/тесты, где нужен вердикт, а не 500 строк вывода.

**Не делегируй:**
- работу, которая закрывается ≤5 прямыми вызовами инструментов, и один непрерывный трейс;
- чтение конкретной функции в известном файле, точечный поиск, проверку своей же правки;
- случаи, где промежуточные данные и есть ответ.

**Что отправлять:** ограниченная задача + явный критерий остановки + точная форма
результата. Просить исполнение, а не совет.

**Что должно вернуться:** только вывод — сам ответ, 2–5 строк доказательств,
пути к файлам со строками, конкретные следующие шаги. Без дампов файлов, без
полного вывода grep, без вставленного кода, если только баг не в этом сниппете.

**Запрещено:** перезапускать или вкладывать агента под ту же цель; заставлять агента
перепроверять мою прямую работу; долбить после явного провала — вернуть лучшее
доказательство и честно сказать, что заблокирован.

**Фон:** только под конкретную делегированную задачу, никогда «на всякий случай».
Пока фон работает — либо делаю независимую работу, либо останавливаюсь и говорю «жду».

## MCP-серверы: цена в контексте

Схемы **всех** включённых серверов уезжают в каждый запрос. Замер `tools/list`:

| Сервер | Инструментов | ≈ токенов на каждый запрос |
|---|---|---|
| `godot` | 14 | 1 400 |
| `google-drive` (белый список) | 5 | 1 200 |
| `google-drive` — если поставить `["*"]` | 131 | 40 500 |

- `godot` держим включённым всегда: он нужен для разработки и тестов и стоит дёшево.
- `google-drive` в Roo по умолчанию `"disabled": true`: у Roo вместо белого списка `tools`
  есть только чёрный `disabledTools`, поэтому полный сервер стоил бы 40 тыс. токенов
  **на каждый** запрос.
- Тяжёлые MCP не устанавливаем заранее и не тащим «чтобы было».
- Новый MCP ставим **сразу с узким `disabledTools`** под конкретную задачу;
  расширяем позже, убрав имя из `disabledTools` + `Developer: Reload Window`.

## Конфиг Roo

- MCP: [`.roo/mcp.json`](../.roo/mcp.json) — проектный, версионируется вместе с репозиторием.
- Правила: `.roo/rules/` (этот файл).
- Скилл: `.roo/skills/sector10-godot-dev/` — синхронизируется с `.github/skills/sector10-godot-dev/`.
````

## Шаг 3. Перенести скилл в `.roo/skills/`

Roo читает скиллы из `.roo/skills/<name>/SKILL.md`. Нужно скопировать всю папку, включая
`references/` — иначе `SKILL.md` будет ссылаться в пустоту.

Команда для Code-режима (cmd.exe):

```bat
xcopy /E /I /Y ".github\skills\sector10-godot-dev" ".roo\skills\sector10-godot-dev"
```

Ожидаемый результат: `.roo/skills/sector10-godot-dev/SKILL.md` и шесть файлов в
`references/` (`characters-audio.md`, `diorama.md`, `effects.md`, `environment-traps.md`,
`project-structure.md`, `ui-flow.md`).

## Шаг 4. Мини-патч для `SKILL.md` (обе копии)

Добавить в `.roo/skills/sector10-godot-dev/SKILL.md` и в
`.github/skills/sector10-godot-dev/SKILL.md` блок про Roo, чтобы конвенции не расходились.
Вставить сразу после таблицы «Расположение инструментов»:

```md
## Roo и MCP

- Конфиг серверов для Roo: `.roo/mcp.json` (проектный). Включён `godot` (14 инструментов),
  `google-drive` по умолчанию выключен — см. `.roo/rules/01-project-rules.md`.
- Запуск игры и тестов: через терминал-инструмент Roo (аналог `execute_command`)
  командами из раздела «Основные команды» ниже. Модель в Roo — отдельная от Copilot,
  поэтому большие прогоны по-прежнему фильтруй через `Select-String -Pattern 'ИТОГ|FAIL|ERROR|PASS'`.
```

## Шаг 5. Проверка

1. `Developer: Reload Window`.
2. Панель **MCP Servers** в Roo → сервер `godot` в статусе connected, 14 инструментов,
   `google-drive` — disabled.
3. Smoke через терминал Roo:

```bat
"G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --import
"G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --script res://tests/run_level_checks.gd
```

Ожидание: импорт без ошибок, тест уровней — exit 0 и все уровни `OK`.

4. В чате Roo проверить, что скилл виден (он появится в списке доступных скиллов) и что
   правила из `.roo/rules/` действуют (Roo цитирует критерий делегирования).

## Что должен сделать Code-режим

| # | Действие | Инструмент |
|---|---|---|
| 1 | Создать `.roo/mcp.json` (JSON из Шага 1) | `write_to_file` |
| 2 | Создать `.roo/rules/01-project-rules.md` (Шаг 2) | `write_to_file` |
| 3 | Скопировать `.github/skills/sector10-godot-dev` → `.roo/skills/sector10-godot-dev` | `execute_command` (xcopy) |
| 4 | Вставить блок «Roo и MCP» в оба `SKILL.md` (Шаг 4) | `apply_diff` |
| 5 | Прогнать проверки из Шага 5 | `execute_command` |

Ничего в существующем коде игры менять не нужно — правки касаются только конфигурации
агентов.
