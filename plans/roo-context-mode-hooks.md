# План: полноценные хуки context-mode для Roo Code LTS

## Что выяснено

- Roo Code LTS 3.54.5 (`ai-henryalps.roo-code-lts`) — неофициальный LTS-форк
  Roo Code от Henry Alps (Apache-2.0, `henryalps/Roo-Code`). Причина форка:
  апстрим Roo Code перестал получать обновления (команда ушла в Roomote),
  см. `readme.md` и `changelog.md` расширения.
- Хуков (PreToolUse/PostToolUse/SessionStart/PreCompact) в Roo Code LTS нет:
  в `package.json` нет секции hooks, в `dist/extension.js` нет ни hook-runner'а,
  ни чтения `.roo/hooks.json`, ни событий `onPreToolUse`/`onPostToolUse`.
  Инструменты исполняются внутри процесса расширения (классы инструментов
  наследуют общий базовый класс; диспетчеризация — в `presentAssistantMessage`).
- Есть `CustomToolRegistry`: он грузит `.js/.ts`-инструменты из каталогов
  (сборка через `esbuild-wasm`, кэш `os.tmpdir()/dynamic-tools-cache`),
  но это только **новые** инструменты для модели, а не перехват встроенных.
- Значит, включить хуки конфигом нельзя — нужна правка кода Roo либо
  патч установленного бандла.

## Варианты

### A. Патч установленного `dist/extension.js` (быстро, без сборки)

1. Написать адаптер `tools/roo_context_hooks.mjs`: принимает JSON от Roo,
   маппит имена инструментов (`execute_command` → `Bash`, `read_file` → `Read`
   и т.п.) в payload context-mode, вызывает `hook.mjs --agent vscode`
   (или `copilot-cli`), возвращает решение (`deny` + reason) или
   `updated output` для PostToolUse. Fail-open при ошибке хука.
2. В `dist/extension.js` найти одну точку перехвата (предпочтительно базовый
   класс инструмента `ma` / `handle`, а не каждый инструмент) и вставить
   вызов адаптера до и после `execute`.
3. Скрипт-патчер `tools/patch_roo_hooks.mjs`: делает бэкап
   (`extension.js.bak-context-mode`), идемпотентно вставляет код по якорю,
   умеет откатывать. После обновления расширения — запустить заново.
4. Проверка: живая задача Roo, где `cat .c2.log` должен быть перехвачен
   (deny с подсказкой `ctx_execute`), и большой вывод — заменён на указатель;
   `ctx_stats` должен показать экономию.

Минусы: патч минифицированного бандла, слетает при обновлении расширения;
VS Code не гарантирует сохранность локальных правок.

### B. Форк исходников `henryalps/Roo-Code` и своя сборка VSIX (долговечно)

1. Клонировать `henryalps/Roo-Code`, зафиксировать версию 3.54.5.
2. Добавить в TypeScript нормальный hook-диспетчер (по аналогии с Claude
   Code/VS Code: pre/post tool, SessionStart, UserPromptSubmit) и конфиг
   подключения context-mode.
3. Собрать VSIX (`pnpm`, webview, esbuild), установить вместо/рядом с
   расширением, проверить те же сценарии.
4. При обновлениях апстрима — переносить патч.

Минусы: тяжелее (монорепо, сборка), надо поддерживать форк.

### C. Оставить как есть

MCP-инструменты + глобальное правило `~/.roo/rules/context-mode.md`; для
автоматических хуков использовать VS Code Copilot / OpenCode.

## Рекомендация

Начать с A: один тонкий адаптер + минимальный патч базового класса
инструментов, откат и бэкап. Если правка окажется хрупкой (сложно найти
стабильный якорь в минифицированном коде) — перейти к B.
