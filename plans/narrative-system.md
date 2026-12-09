# План: полная нарративная система «Срочная доставка в Сектор-10»

Источник текстов: Google Doc «Сценарий, диалоги и раскадровка комикса — Сектор-10 (V2)»
(id `1nR70mfk2un2yFqH4SfKWsHZ-8_HvDMQzzcXFPanvKTY`). Тексты ниже перенесены дословно — это
единственный источник истины для реализации, менять буквы нельзя.

---

## 0. Главное ограничение: старые тесты не редактируем

Решение пользователя: **«Комикс каждый раз при нажатии ИГРАТЬ, старые тесты оставляем как есть»**.

`tests/run_stage3_checks.gd` и `tests/run_stage4_checks.gd` остаются **байт-в-байт**.
Из их кода выведены жёсткие инварианты, которые нарратив обязан соблюсти:

| # | Инвариант из теста | Следствие для реализации |
|---|---|---|
| 1 | `proto_dialogues.json`: только `level_01` + `level_06`, по 4 реплики, точные тексты, `not data.has("level_04")` | Файл **не трогаем вообще**. Новые тексты — в отдельный JSON |
| 2 | `box.has_dialogue("level_02") == false`, `show_dialogue("level_99") == false` | `DialogueBox.DATA_PATH` не переключаем на новый файл |
| 3 | `main.call("_show_dialogue_for_current")` на `level_02` → `not box.is_open()` | `[L]` на level_02 обязан открыть **другой** компонент, не `DialogueBox` |
| 4 | `main._load_level(2)` (level_03) → `not box.is_open()` | Авто-intro level_03 идёт в **другой** компонент |
| 5 | `start.press_play()` + `await process_frame` → `box.is_open() and box.current_key()=="level_01"` | Комикс **не отменяет** синхронный показ level_01 в `DialogueBox`. Комикс — аддитивный оверлей сверху |
| 6 | После `box.skip()` и `_load_level(1)` (level_02) ход через `main.call("_unhandled_input", ...)` обязан сработать | `_load_level` **закрывает** нарративные оверлеи; гейт `main._unhandled_input` по ним безопасен |
| 7 | `_update_realtime(0.5)` на `level_1_5` после `_assembly_left=0` обязан тикать | На `level_1_5` **не** должно быть авто-intro; тест `[L]` там не жмёт |
| 8 | `audio.current_cutoff() ≈ 20000` после рывка/отпускания прицела | Low-pass интеркома включается только по `[L]`, и проверки cutoff идут раньше этого места в тесте |

**Вывод:** новый UI — отдельные `CanvasLayer`-компоненты. `DialogueBox` и его JSON не меняем.
Прямые вызовы `main.call("_unhandled_input", ...)` из тестов обходят пайплайн ввода,
поэтому оверлеи могут «съедать» реальный ввод (пауза геймплея), не ломая тесты.

### 0.1 Подтверждённые решения (согласовано с пользователем)

1. **Стык комикса и диалога.** `IntroComic` полностью непрозрачен и перекрывает весь экран.
   `DialogueBox` с `level_01` открывается **синхронно** в `_on_start_pressed` (инвариант
   stage4) и всё это время лежит под комиксом. После 8-го кадра или `Esc` комикс затухает
   и игрок сразу видит открытый диалог Алисы. Никаких отложенных `show_dialogue`.
2. **Комикс каждый раз при «ИГРАТЬ»** — флага «уже видел» нет, `play()` вызывается
   в каждом `_on_start_pressed`.
3. **Интерком `[L]`** — цикл `1 → 2 → 1` при повторных нажатиях (в режиме `intercom`).
4. **Старые тесты не правим** — `tests/run_stage3_checks.gd`, `tests/run_stage4_checks.gd`
   остаются без изменений.

---

## 1. Архитектура

```mermaid
graph TD
    A[StartScreen layer 20] -->|started iso| B[main._on_start_pressed]
    B --> C[IntroComic layer 30]
    B --> D[DialogueBox level_01 layer 10]
    C -->|finished или Esc| E[игра level_01]
    D --> E
    F[main._load_level index] --> G{intro в narrative.json}
    G -->|да| H[NarrationBox intro]
    G -->|нет| I[тишина]
    J[KEY_L или Back] --> K{proto имеет ключ}
    K -->|да| D
    K -->|нет| L[NarrationBox intercom 1 и 2]
    M[события игры] --> N[BarkToast с кулдауном 25 с]
    G -->|toast в narrative.json| O[CornerToast 3.5 с без паузы]
```

Слои отрисовки: HUD 0, DialogueBox 10, NarrationBox 12, BarkToast 13, CornerToast 14,
StartScreen 20, IntroComic 30. Порядок детей в `main.tscn` — новый оверлей добавляем
**последним**, чтобы он получал `_unhandled_input` раньше остальных (Godot идёт по дереву
в обратном порядке).

Правило архитектуры проекта не нарушается: ни одной игровой формулы в UI, только данные.

---

## 2. Новые и изменённые файлы

### Новые

| Файл | Роль |
|---|---|
| `data/narrative/narrative.json` | intro / entry_toast / intercom_1 / intercom_2 для уровней |
| `data/narrative/barks.json` | реактивные вбросы по триггерам |
| `data/narrative/comic.json` | 8 кадров: title, description, plaques |
| `assets/comic/.gitkeep` | папка под `panel_01.png … panel_08.png` |
| `scripts/core/narrative_data.gd` | `class_name NarrativeData`: загрузка JSON, цвета говорящих, выбор случайной реплики |
| `scenes/ui/narration_box.gd` + `.tscn` | `class_name NarrationBox`: intro и intercom |
| `scenes/ui/corner_toast.gd` + `.tscn` | `class_name CornerToast`: тост 3.5 с и барк 3.2 с |
| `scenes/intro_comic.gd` + `scenes/intro_comic.tscn` | `class_name IntroComic`: 2 страницы × 4 кадра |
| `scenes/debug/test_narrative.tscn` | обёртка под новый тест (`Node` + `.tscn`, иначе `_ready` не зовётся) |
| `tests/run_narrative_checks.gd` | новый headless-тест, старые не трогаем |

### Изменяемые

| Файл | Что |
|---|---|
| `scenes/main/main.tscn` | + `NarrationBox`, + `CornerToast`, + `IntroComic` |
| `scenes/main/main.gd` | хуки: комикс на PLAY, intro при загрузке, `[L]` → интерком, триггеры барков, гейты |
| `scenes/audio/audio_manager.gd` | `set_intercom_filter(active)` и флаг, чтобы не конфликтовать с aim |
| `scenes/ui/start_screen.gd` | сигнал `started` уже есть — правок достаточно нулевых; при необходимости `is_open()` для гейта |
| `docs/` и `references/` скилла | characters-audio, ui-flow, project-structure: новый слой нарратива |

`DialogueBox` (`scenes/ui/dialogue_box.gd`, `dialogue_box.tscn`) и
`data/dialogues/proto_dialogues.json` — **без изменений**.

---

## 3. Схема данных

### 3.1 `data/narrative/narrative.json`

```json
{
  "level_01": {
    "intercom_1": {
      "lines": [
        { "who": "courier", "speaker": "Курьер", "text": "А ручник тут вообще не предусмотрен, или это платная подписка?" },
        { "who": "alice", "speaker": "Алиса", "text": "Тормоза утяжеляют шасси на 400 грамм! Просто цепляйся краем доски за серверные стойки — она сама остановится." }
      ]
    },
    "intercom_2": {
      "lines": [
        { "who": "alice", "speaker": "Алиса", "text": "Да, и ещё: если врежешься не туда — жми откат фазы (Z). Я встроила локальный микро-откат на один рывок. Не спрашивай, сколько грантов на это ушло." }
      ]
    }
  }
}
```

Ключи уровня совпадают с `id` в `data/levels/level_XX.json`. Блоки:
`intro` (2–4 реплики, пауза), `entry_toast` (1 реплика, без паузы),
`intercom_1` / `intercom_2` (1–2 реплики). Любой блок опционален.
`level_01` и `level_06` получают **только** `intercom_*`: их стартовый диалог
уже лежит в `proto_dialogues.json` и показывается через `DialogueBox`.

### 3.2 `data/narrative/barks.json`

```json
{
  "restart_floor1": [{ "who": "alice", "speaker": "Алиса", "text": "Не переживай, это называется „итеративная калибровка“!" }],
  "restart_floor2": [{ "who": "boris", "speaker": "Борис", "text": "Я уже сбился со счёта, сколько раз ты переписал реальность…" }],
  "restart_floor3": [{ "who": "margo", "speaker": "Марго", "text": "Настойчивость — прекрасное качество. Попробуйте зажать прицел." }],
  "drywall": [
    { "who": "boris", "speaker": "Борис", "text": "Минус восемь тысяч из фонда столовой!" },
    { "who": "courier", "speaker": "Курьер", "text": "Надо было ставить кирпич." }
  ],
  "heater": [
    { "who": "alice", "speaker": "Алиса", "text": "О, плюс пятнадцать градусов! Сыр снова тянется!" },
    { "who": "courier", "speaker": "Курьер", "text": "Как из печи." }
  ],
  "jam": [
    { "who": "boris", "speaker": "Борис", "text": "Я же говорил — заклинит! Места для разворота нет!" },
    { "who": "courier", "speaker": "Курьер", "text": "Тесновато у вас тут." }
  ],
  "cold_delivery": [
    { "who": "courier", "speaker": "Курьер", "text": "Чуть остыла. Надеюсь, у директора есть микроволновка." },
    { "who": "margo", "speaker": "Марго", "text": "Приемлемо. Но на чаевые в следующем секторе придётся постараться." }
  ],
  "hot_delivery": [
    { "who": "alice", "speaker": "Алиса", "text": "Уровень розыска: пять звёзд в приложении!" },
    { "who": "boris", "speaker": "Борис", "text": "Ты вообще тормозить умеешь?!" }
  ]
}
```

Массив = «выбрать случайную строку». Кулдаун глобальный 25 с, длительность показа 3.2 с.

### 3.3 `data/narrative/comic.json`

```json
{
  "pages": [
    {
      "title": "Последний заказ",
      "panels": [
        {
          "index": 1,
          "title": "Смартфон на руле",
          "description": "Ночной город в расфокусе, дождь на стекле голубого визора. На руле мопеда светится экран приложения: СТРИК 99 / 100 и золотая плашка «+50 000 ₽ ЗА ИДЕАЛЬНУЮ СМЕНУ».",
          "plaques": [
            { "kind": "thought", "who": "courier", "speaker": "Курьер", "text": "Дождь хлестал по визору, как просроченные дедлайны… Ладно, просто моросило. Но до премии оставался один заказ. Один. Последний." }
          ]
        },
        {
          "index": 2,
          "title": "Пиццерия",
          "description": "Тёплый свет кухни. Повар протягивает дымящуюся коробку. Курьер застёгивает красный терморюкзак, на индикаторе лямки загорается оранжевое 60°C.",
          "plaques": [
            { "kind": "line", "who": "chef", "speaker": "Повар", "text": "В „Горизонт“? Там же полчаса назад свет по всему кварталу моргнул…" },
            { "kind": "line", "who": "courier", "speaker": "Курьер", "text": "Хоть каскадный резонанс. Стрик сам себя не закроет." }
          ]
        },
        {
          "index": 3,
          "title": "Главные ворота НИИ «Горизонт»",
          "description": "Монументальный фасад в ночном тумане. Вход закрыт стальными жалюзи, мигают оранжевые маячки, бегущая строка: КАРАНТИН. ПРОТОКОЛ „ОМЕГА“. ВХОД ЗАПРЕЩЁН.",
          "plaques": [
            { "kind": "thought", "who": "courier", "speaker": "Курьер", "text": "«Код домофона не работает». Очень скромная формулировка для стальной гермодвери толщиной в полметра." }
          ]
        },
        {
          "index": 4,
          "title": "Погрузочный док №4",
          "description": "Тёмный служебный переулок, табличка ПОГРУЗОЧНЫЙ ДОК №4, полуоткрытая техническая створка, из щели тянет неоново-голубым светом и лёгким дымом.",
          "plaques": [
            { "kind": "thought", "who": "courier", "speaker": "Курьер", "text": "Если клиент не отменил заказ — значит, есть чёрный ход. Правило курьера №1." }
          ]
        }
      ]
    },
    {
      "title": "Добро пожаловать на борт",
      "panels": [
        {
          "index": 5,
          "title": "Ловушка на складе",
          "description": "Погрузочный склад НИИ. За спиной с грохотом захлопывается гермодверь, загорается красный индикатор блокировки. По плитам пола пробегает трещина, из провалов вспыхивает оранжево-жёлтый разряд плазмы.",
          "plaques": [
            { "kind": "thought", "who": "courier", "speaker": "Курьер", "text": "Дверь сзади заблокировалась. Пол решил стать смертельно опасным. Классическая пятница." }
          ]
        },
        {
          "index": 6,
          "title": "Прототип МП-21",
          "description": "Крупный план. У самых ног курьера парит прямоугольная магнитная платформа 2x1, светится неоново-голубая крестовина кнопок, болтается жёлтая бирка: ПРОТОТИП МП-21. ОСТОРОЖНО: БЕЗ ТОРМОЗОВ.",
          "plaques": [
            { "kind": "thought", "who": "courier", "speaker": "Курьер", "text": "Идти пешком — минус ботинки и минус жизнь. А эта штука хотя бы держится над полом." }
          ]
        },
        {
          "index": 7,
          "title": "Старт",
          "description": "Динамичный ракурс снизу. Курьер запрыгивает на платформу, красный шарф развевается, кроссовки встают на голубую крестовину, торцевые катушки высекают синие искры. Под потолком поворачивается камера наблюдения.",
          "plaques": [
            { "kind": "line", "who": "speaker", "speaker": "Динамик на стене", "text": "*ПШШШ* — ЭЙ! СТОЯТЬ!" }
          ]
        },
        {
          "index": 8,
          "title": "Выход на связь",
          "description": "Сплит-панель. Слева удивлённая Алиса на мониторе пункта охраны роняет стилус. Справа невозмутимый курьер подбирает тех-рацию, цепляет на плечо и смотрит на светящийся оранжевый портал Сектора-1.",
          "plaques": [
            { "kind": "thought", "who": "courier", "speaker": "Курьер", "text": "Тридцать минут, пока не остыла. Поехали." }
          ]
        }
      ]
    }
  ]
}
```

`kind`: `thought` — тёмная плашка с циановой рамкой; `line` — плашка с цветным бейджем имени.
`who` → цвет из `Portraits.BRAND`; `speaker` — надпись.

---

## 4. Полные тексты уровней для `narrative.json`

### level_01 — только интерком (стартовый диалог берёт `proto_dialogues.json`)

- `intercom_1`: КУРЬЕР «А ручник тут вообще не предусмотрен, или это платная подписка?» →
  АЛИСА «Тормоза утяжеляют шасси на 400 грамм! Просто цепляйся краем доски за серверные стойки — она сама остановится.»
- `intercom_2`: АЛИСА «Да, и ещё: если врежешься не туда — жми откат фазы (Z). Я встроила локальный микро-откат на один рывок. Не спрашивай, сколько грантов на это ушло.»

### level_02 — `entry_toast` + интерком

- `entry_toast`: АЛИСА «Осторожно, впереди разрыв магнитного контура! В эти ямы лучше не залетать — погрузчик погнётся!»
- `intercom_1`: КУРЬЕР «То есть за меня ты вообще не переживаешь?» →
  АЛИСА «У тебя каска… ну, кепка. А мой прототип собирался вручную! Платформа занимает две клетки — можешь свесить один край, если второй надёжно зацепится за стойку.»
- `intercom_2`: КУРЬЕР «Я чувствую себя Сэмом Бриджесом, только вместо хиральной сети тут ямы с током.» →
  АЛИСА «Зато груз не перевешивает! Наверное.»

### level_03 — `intro` (2) + интерком

- `intro`: АЛИСА «Кстати, межкомнатные шлюзы работают как микроволновка — пицца снова 60°C! Но дальше контур просел, с каждым рывком она будет остывать. А вот те тонкие перегородки — дешёвый гипсокартон, пробивай насквозь!» →
  КУРЬЕР «Наконец-то хорошие новости. И про пиццу, и про гипсокартон.»
- `intercom_1`: КУРЬЕР «Выходная дверь какая-то узкая. Я в неё боком не пролезу.» →
  АЛИСА «Естественно! Это тех-шлюз 1x1 — влетай строго носом вперёд, вдоль длинной стороны доски.»
- `intercom_2`: БОРИС «Алиса! Кто разрешил таранить перегородки склада?! Они списаны только в следующем квартале!» →
  АЛИСА «Ой, помехи, Борис, пропадаешь, *пшш-шш*!»

### level_04 — `entry_toast` + интерком

- `entry_toast`: АЛИСА «Здесь стоит наша лучшая кофемашина. Умоляю, не сноси её — Борис без кофе опаснее протокола „Омега“.»
- `intercom_1`: КУРЬЕР «Гипсокартон держит ровно один удар?» →
  АЛИСА «Ага! Сначала тормозит тебя, потом рассыпается. Используй его как одноразовый тормоз, а потом пролетай через дыру.»
- `intercom_2`: КУРЬЕР «Слушай, у меня сбой в Матрице или я реально катаюсь по одной и той же комнате, где кто-то просто двигает шкафы?» →
  АЛИСА «Типовая застройка! Инвесторы сказали „делайте как в новых ЖК — одинаковые бетонные коробки, но назовите это студиями с открытой планировкой“.»

### level_05 — `intro` (2) + интерком

- `intro`: АЛИСА «Зал побольше! Видишь парящий оранжевый кристалл? Это индукционная термо-ячейка — пролетай прямо сквозь неё, она накинет пицце +15°C без остановки!» →
  КУРЬЕР «Бесконтактный подогрев на скорости. Вот бы такое на мой мопед.»
- `intercom_1`: КУРЬЕР «О, комната вдруг стала шире, и посреди пола светится бонус. По законам жанра сейчас вылезет босс с полоской здоровья на пол-экрана?» →
  АЛИСА «Спокойно, это просто расширенный склад! …Хотя за ту дверь без горячей пиццы я бы всё равно не совалась.»
- `intercom_2`: АЛИСА «Слушай, а ради чего ты вообще так рвёшься? Отменил бы заказ и сидел ждал МЧС.» →
  КУРЬЕР «Девяносто девять из ста в стрике. Сотый даёт премию на новую видюху. Я её жду дольше, чем выхода шестой GTA — никакой карантин меня не остановит.»

### level_06 — только интерком (стартовый диалог берёт `proto_dialogues.json`)

- `intercom_1`: БОРИС «Смотри на стрелку внутри круга! Наезжаешь любым краем — и платформа поворачивается ровно на 90 градусов. Вон в тот узкий коридор иначе не втиснешься.» →
  КУРЬЕР «Заметил. Как дрифт на парковке супермаркета, только с гарантией геометрии.»
- `intercom_2`: АЛИСА «Борис, не мешай парню! У него идеальная телеметрия!» →
  БОРИС «Алиса, твой „парень“ только что поцарапал мне испытательную турель за полмиллиона!»

### level_07 — `entry_toast` + интерком

- `entry_toast`: БОРИС «Два поворотных круга и провал в полу… Господи, мои нервы. Ты хоть прицелом пользуйся, а?»
- `intercom_1`: КУРЬЕР «А если я уже стою на поворотном круге и стартую с него — меня снова закрутит?» →
  БОРИС «Нет! Автоматика отключает круг, с которого ты съезжаешь. Хоть что-то инженеры сделали по-человечески.»
- `intercom_2`: КУРЬЕР «У вас все комнаты на этаже снова под копирку, но на ряд больше, чем внизу. Вы это здание в Симсе строили, пока деньги на счёте росли?» →
  БОРИС «Хуже — его строили по тендеру! На первый этаж хватило на эконом, а ко второму пришёл проверяющий, и пришлось срочно дорисовывать размах!»

### level_08 — `entry_toast` + интерком

- `entry_toast`: БОРИС «Внимание! Тут круги крутят **против** часовой стрелки, а правый вообще вплотную к стене — там тебя заклинит!»
- `intercom_1`: КУРЬЕР «То есть если развернуться некуда — доска просто встаёт колом?» →
  БОРИС «Именно! Защита от защемления. Так что не лезь на правый круг — это ловушка для невнимательных.»
- `intercom_2`: БОРИС «Я эту премию жду уже два года, понимаешь? У меня дача недостроена! Можно хотя бы по стеллажам бить помягче?» →
  КУРЬЕР «Борис, мы оба тут за премией. Но у меня пепперони остывает, а твоя дача никуда не убежит.»

### level_09 — `entry_toast` + интерком

- `entry_toast`: БОРИС «Ох, тут и по часовой, и против… У меня самого голова кружится, когда смотрю на камеры.»
- `intercom_1`: БОРИС «Подогреватель в центре не пропускай, а перегородку у выхода можно разбить даже в упор — с нулевой дистанции. По инструкции так делать нельзя, но тебе же плевать на инструкции.» →
  КУРЬЕР «Приятно, когда тебя понимают с полуслова.»
- `intercom_2`: КУРЬЕР «А зачем вам вообще роборуки, которые качаются в такт музыке?» →
  АЛИСА «Это калибровка сервоприводов на 125 герц! …Ну ладно, мне просто скучно было.»

### level_10 — `intro` (2) + интерком

- `intro`: БОРИС «Последний зал полигона! Тут длинный маршрут — без **обоих** подогревателей привезёшь ледяную подошву. Честно говоря… если ты и это пройдёшь, я сам тебе пять звёзд поставлю.» →
  КУРЬЕР «Ловлю на слове. Готовь ручку для акта.»
- `intercom_1`: БОРИС «Сначала расчисти центр, подбери обе грелки и выкручивайся к верхнему шлюзу. И ради всего святого — не задевай турели… ладно, задевай, всё равно страховка покроет.»
- `intercom_2`: КУРЬЕР «Ты как-то быстро смирился.» →
  БОРИС «Я просто понял: с твоим упрямством проще договориться, чем спорить.»

---

## 5. Компоненты

### 5.1 `NarrativeData` (`scripts/core/narrative_data.gd`)

```gdscript
class_name NarrativeData
extends RefCounted

const NARRATIVE_PATH := "res://data/narrative/narrative.json"
const BARKS_PATH := "res://data/narrative/barks.json"
const COMIC_PATH := "res://data/narrative/comic.json"

static func load_json(path: String) -> Dictionary
static func level_entry(db: Dictionary, level_id: String) -> Dictionary
static func lines(block: Dictionary) -> Array          # block["lines"], безопасно
static func pick(entries) -> Dictionary                # случайная строка массива
static func speaker_color(who: String) -> Color        # Portraits.BRAND, дефолт #FFAA00
static func speaker_name(line: Dictionary) -> String   # line["speaker"] в верхнем регистре
```

`static func` без состояния — соответствует конвенциям `Portraits`.

### 5.2 `NarrationBox` (`scenes/ui/narration_box.gd`, layer 12)

Публичный API:

```gdscript
func has_intro(level_id: String) -> bool
func has_intercom(level_id: String) -> bool
func show_intro(level_id: String) -> bool          # пауза, 2–4 реплики
func open_intercom(level_id: String, slot: int = 1) -> bool
func toggle_intercom(level_id: String) -> bool     # 1 → 2 → 1, если уже открыт
func advance() -> void
func close() -> void
func is_open() -> bool
func mode() -> String                              # "" | "intro" | "intercom"
func line_count() -> int
func current_line() -> Dictionary
```

- Визуал: нижняя панель как у `DialogueBox` (тёмный фон, циановая рамка), два портрета
  `Portraits.get_portrait("courier")` слева и куратора справа, цветной бейдж имени,
  печатная машинка `TYPE_SPEED = 46`.
- Управление: `Space` / `Enter` / ЛКМ / `JOY_BUTTON_A` → `advance()`;
  `Esc` / `JOY_BUTTON_START` / `JOY_BUTTON_B` → `close()`; `KEY_L` / `JOY_BUTTON_BACK` →
  `toggle_intercom()` (только в режиме `intercom`).
- Все ветки ввода завершаются `get_viewport().set_input_as_handled()`.
- Сигналы: `narration_opened(mode, level_id)`, `narration_closed(mode, level_id)`.
- Low-pass музыки включает/снимает `main` по этим сигналам (не сам компонент) —
  так проще гарантировать восстановление на `close()` и при загрузке уровня.

### 5.3 `CornerToast` (`scenes/ui/corner_toast.gd`, layer 14 для тоста / 13 для барка)

Один класс, два экземпляра в `main.tscn`:

```gdscript
const KIND_TOAST := "toast"   # 3.5 с, верх-право под LevelLabel
const KIND_BARK := "bark"     # 3.2 с, низ-лево над ControlsLabel

func show_line(kind: String, line: Dictionary) -> void
func hide_now() -> void
func is_visible_now() -> bool
```

- Плашка: цветная полоса слева цветом говорящего, имя, одна строка текста.
- Fade in 0.15 с → hold → fade out 0.25 с через `Tween`, созданный на самом узле
  (`create_tween()`), поэтому `queue_free` корня не оставляет висящих таймеров.
- Если открыт intro/intercom/диалог — `show_line` молча выходит (не мешаем паузам).
- Барк-экземпляр хранит `_last_bark_msec`; кулдаун `BARK_COOLDOWN_MSEC = 25000`.

### 5.4 `IntroComic` (`scenes/intro_comic.gd`, layer 30)

Публичный API:

```gdscript
signal finished(skipped: bool)

func play() -> void                # сброс на страницу 1, кадр 1
func advance() -> void             # следующий кадр / страница / финиш
func skip() -> void                # Esc/Start: finished(true)
func is_playing() -> bool
func panel_count() -> int          # 8
func visible_panels() -> int       # сколько уже показано
```

Поток (`advance`):

| Нажатие | Действие |
|---|---|
| открытие | страница 1, кадр 1 уже виден (slide-in + fade 0.22 с) |
| 1 | кадр 2 страницы 1 |
| 2 | кадр 3 |
| 3 | кадр 4 |
| 4 | переход: страница 1 уезжает влево, страница 2 приезжает, кадр 5 |
| 5–6 | кадры 6, 7 |
| 7 | кадр 8 |
| 8 | `finished(false)` → плавное затухание оверлея |
| Esc / Start | `finished(true)` немедленно |

- Раскладка страницы: тёмный фон `#05070F`, лёгкий halftone (процедурный `Image` в
  `_draw` через `CanvasItem.draw_*` или `NoiseTexture2D` с `modulate.a = 0.05`),
  сетка 2×2, рамки кадров толщиной 4 px (чёрная внешняя + белая внутренняя), тень.
- Текст кадра: крупный заголовок `КАДР 01` моноширинным шрифтом, ниже `title`,
  ниже `description` (маленький, приглушённый).
- Плашки: `thought` — прямоугольник с тёмным фоном и рамкой `#00E5FF`;
  `line` — плашка с цветным бейджем имени по `Portraits.BRAND`.
- Изображение кадра: `res://assets/comic/panel_0N.png` если `ResourceLoader.exists()`;
  иначе процедурный placeholder: фон `#05070F`, диагональная сетка, крупный
  `КАДР 0N` цветом `#00E5FF`, акцентная полоса `#FFAA00`, текст `description` мелким шрифтом.
- Подсказка внизу: `[Space / Enter / ЛКМ / A] Далее • [Esc / Start] Пропустить`.
- Ни ввода мыши по кнопкам, ни фокуса — весь ввод через `_unhandled_input`.

---

## 6. Интеграция в `main.gd`

### 6.1 Новые узлы и поля

```gdscript
@onready var _narration: NarrationBox = $NarrationBox
@onready var _toast: CornerToast = $CornerToast
@onready var _bark: CornerToast = $BarkToast
@onready var _comic: IntroComic = $IntroComic

const NARRATIVE_INTRO := true            # включить авто-intro (level_01/06 — через proto)
var _shown_intros: Dictionary = {}       # id уровня -> true
var _restarts_in_room := 0
var _curator := ""                       # из meta уровня, для bark restart_floorN
```

### 6.2 `_on_start_pressed`

```gdscript
func _on_start_pressed(iso: bool) -> void:
    _gameplay_started = true
    if _board.is_iso() != iso:
        _board.toggle_camera_angle()
    # Инвариант теста stage4: диалог level_01 открывается синхронно.
    _maybe_show_auto_dialogue(_level_index)
    _start.finish()
    # Комикс — аддитивный оверлей ПОВЕРХ уже открытого диалога.
    _comic.play()
```

`_comic.finished` → `_comic` скрывается; если `_level_index == 0`, диалог level_01
уже открыт и просто проявляется. Никаких `_load_level` в обработчике.

### 6.3 Загрузка уровня

```gdscript
func _load_level(index: int, animate := true) -> void:
    ...
    _narration.close()
    _restarts_in_room = 0
    _curator = str(meta.get("curator", ""))
    _maybe_show_auto_dialogue(index)          # как было: level_01 / level_06
    _maybe_show_intro(index)                  # НОВОЕ: level_03 / level_05 / level_10
    _maybe_show_entry_toast(index)            # НОВОЕ: level_02/04/07/08/09
```

`_maybe_show_intro`: только если `_sim.level_id` не из `AUTO_DIALOGUES`, `_shown_intros`
не содержит ключ, и `_narration.has_intro(id)`. `_maybe_show_entry_toast` — тост без паузы,
показывается каждый вход в комнату.

### 6.4 `[L]` и гейты

```gdscript
func _unhandled_input(event: InputEvent) -> void:
    if not _gameplay_started:
        return
    # Комикс ест ввод первым, но защищаемся и здесь.
    if _comic.is_playing():
        return
    if _dialogue.is_open():
        return
    if _narration.is_open():
        return          # клавиши листает NarrationBox (он получает ввод раньше)
    ...
```

`_show_dialogue_for_current()` (имя сохраняем — тест зовёт его напрямую):

```gdscript
func _show_dialogue_for_current() -> void:
    var key := _level_key(_level_index)
    if key.is_empty():
        return
    if _dialogue.has_dialogue(key):
        if _dialogue.show_dialogue(key):
            _show_dialogue_once(key)
        return
    if _narration.has_intercom(key):
        if _narration.is_open():
            _narration.toggle_intercom(key)
        else:
            _narration.open_intercom(key, 1)
```

Для level_02 `_dialogue.has_dialogue` = false → `DialogueBox` остаётся закрытым,
открывается интерком. Инвариант №3 соблюдён.

`_update_realtime`: добавить `if _narration.is_open(): return` рядом с проверкой
`_dialogue.is_open()`. На `level_1_5` авто-intro нет, тест не задевается.

### 6.5 Low-pass интеркома

По `_narration.narration_opened("intercom")` → `_audio.set_intercom_filter(true)`,
по `narration_closed` → `_audio.set_intercom_filter(false)`.

В `AudioManager`:

```gdscript
const INTERCOM_CUTOFF := 900.0
const INTERCOM_FADE := 0.12
var _intercom_on := false

func set_intercom_filter(active: bool) -> void:
    # не спорим с aim-фильтром: он приоритетнее
    if _aim_on:
        _intercom_on = active
        return
    _intercom_on = active
    _tween_cutoff(INTERCOM_CUTOFF if active else NORMAL_CUTOFF, INTERCOM_FADE)

func set_aim_filter(active: bool) -> void:
    ...
    if not active and _intercom_on:
        _tween_cutoff(INTERCOM_CUTOFF, INTERCOM_FADE)   # вернуть «мягкий» режим
    elif not active:
        _lowpass.cutoff_hz = NORMAL_CUTOFF
```

Реализация через общий приватный `_tween_cutoff(value, duration)`; `is_aiming()` и
`current_cutoff()` не меняем. `_apply_aim_filter(false)` из `_kill_anims` **также**
сбрасывает `_intercom_on = false` (чтобы фильтр не залип после R/undo/загрузки).

### 6.6 Триггеры барков

| Место | Условие | Ключ |
|---|---|---|
| `_do_restart` | `_restarts_in_room == 3` | `restart_floor1` (alice) / `restart_floor2` (boris) / `restart_floor3` (margo) |
| `_do_move` | `not res.destroyed_fragile.is_empty()` | `drywall` |
| `_do_move` | `not res.collected_heaters.is_empty()` | `heater` |
| `_do_move` | `res.rotation_jammed` | `jam` |
| `_on_victory` | `1 <= temp <= 24` | `cold_delivery` |
| `_on_victory` | `temp >= 35` | `hot_delivery` |

`_bark(key)` → `NarrativeData.pick(barks[key])` → `_bark.show_line("bark", line)`.
Внутри `CornerToast` кулдаун 25 с и проверка «какой-нибудь оверлей открыт».
Барки не трогают sim, статус, `_busy` — только UI.

---

## 7. Новый тест `tests/run_narrative_checks.gd` (+ `scenes/debug/test_narrative.tscn`)

Не правит старые тесты. Проверяет:

1. **Данные.** `narrative.json`: 10 ключей уровней; у `level_02` есть `entry_toast` и оба
   интеркома; у `level_03` intro из 2 реплик; у `level_01`/`level_06` **нет** `intro`.
   `barks.json`: 8 ключей. `comic.json`: 2 страницы, 8 кадров, индексы 1..8, все с текстом.
   `proto_dialogues.json` по-прежнему содержит только `level_01`/`level_06`.
2. **IntroComic.** `play()` → `is_playing()`, `visible_panels() == 1`; `advance()` ×3 →
   `visible_panels() == 4`; `advance()` → страница 2, `visible_panels() == 5`;
   `advance()` ×3 → 8; `advance()` → `finished(false)`; отдельный прогон `skip()` →
   `finished(true)`.
3. **NarrationBox.** `show_intro("level_03")` → `is_open()`, `mode()=="intro"`,
   `line_count()==2`; `advance()` ×2 → `closed`. `open_intercom("level_02", 1)` →
   `line_count()==2`, затем `toggle_intercom` → второй обмен, затем снова первый.
4. **main + комикс.** `press_play()`, `await process_frame`:
   `box.is_open() and current_key()=="level_01"` **и** `comic.is_playing()`.
   `comic.skip()` → `not comic.is_playing()`, диалог level_01 всё ещё открыт.
5. **main + intro.** `_load_level(index_of("level_03"))` → `not box.is_open()`,
   `narration.is_open()`, `mode()=="intro"`, `audio.current_cutoff() < 2000`.
   `narration.close()` → `current_cutoff() ≈ 20000`.
6. **main + тост.** `_load_level(index_of("level_02"))` → `narration` закрыт,
   `toast` показывал строку (`toast.last_text()` непустой), sim не на паузе.
7. **Барки.** `bark.force_show_for_test(key)` → видим, `hide_now()` → скрыт;
   повторный вызов сразу → кулдаун не даёт показать.
8. **Гейты.** На `level_03` с открытым intro прямой `main.call("_unhandled_input", move)`
   не меняет sim.

Итог печатает `ИТОГ: N проверок пройдено` (как остальные тесты).

---

## 8. Порядок работ

1. `assets/comic/.gitkeep` + `data/narrative/*.json` (полные тексты из §3–4).
2. `scripts/core/narrative_data.gd`.
3. `--headless --import` (новый `class_name`).
4. `scenes/ui/narration_box.tscn/.gd`, `corner_toast.tscn/.gd`, `intro_comic.tscn/.gd`.
5. Правки `audio_manager.gd`, `main.tscn` (три новых узла **последними**), `main.gd`.
6. Новый тест + `.tscn`.
7. Прогоны (§9), затем живое окно.
8. Обновить документацию: `references/characters-audio.md`, `references/ui-flow.md`,
   `references/project-structure.md`, оба `SKILL.md` (кратко), `docs/`.

## 9. Проверка

```powershell
$G = 'G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe'
$P = 'G:\Games\sector10_development'

& $G --headless --path $P --import
& $G --headless --path $P --script res://tests/run_level_checks.gd
& $G --headless --path $P res://scenes/debug/test_solver.tscn
& $G --headless --path $P res://scenes/debug/test_stage2.tscn
& $G --headless --path $P res://scenes/debug/test_stage3.tscn     # 162 проверки, без правок
& $G --headless --path $P res://scenes/debug/test_stage4.tscn
& $G --headless --path $P res://scenes/debug/test_narrative.tscn  # новый
& $G --headless --path $P --quit-after 180 res://scenes/main/main.tscn
& $G --path $P                                                     # живое окно
```

Вывод фильтровать: `Select-String -Pattern 'ИТОГ|FAIL|ERROR|SCRIPT ERROR'`.

Живые сценарии:
1. PLAY → комикс 8 кадров (проверить и при пустой `assets/comic/`), Esc → сразу level_01
   с открытым диалогом Алисы; повторный запуск игры → комикс снова.
2. level_01: intro (proto) → `[L]` → intercom_1 → `[L]` → intercom_2 → `[L]` → снова 1;
   музыка глушится в low-pass, после закрытия возвращается.
3. level_02: тост появляется и исчезает, управление не блокируется; 3 рестарта →
   барк; снос `D`, подбор `H`, заклинивание `R`, холодная/горячая доставка → барки
   с кулдауном.

## 10. Риски

| Риск | Митигация |
|---|---|
| Комикс перехватит ввод во время тестов | Тесты зовут `main._unhandled_input` напрямую; оверлеи только в пайплайне сцены |
| Intro level_03 сломает `_load_level(2)` | Отдельный `NarrationBox`; `DialogueBox` не трогаем |
| Intro на `level_1_5` остановит realtime в тесте | На `level_1_5` авто-intro не показываем |
| Low-pass залипнет после undo/загрузки | Сброс `_intercom_on` в `_kill_anims` |
| Барк во время `queue_free` уронит тест | Tween на узле, `hide_now()` при закрытии, `is_instance_valid` |
| Порядок `_unhandled_input` | Новые узлы — последние дети `Main`; плюс гейт по `is_playing/is_open` |
