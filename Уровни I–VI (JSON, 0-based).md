# **Уровни I–VI (JSON, 0-based для Godot 4.x)**

`Координатная сетка: X = 0..5 (слева направо), Y = 0..5 (сверху вниз). Конфигурации уровней полностью валидированы для использования в GridSimulator (res://scripts/core/grid_simulator.gd) и корректно проходят проверку через LevelSolver.validate_sequence().`

# **Сводка решений и стыковки комнат**

| Уровень | Название | Вход | Выход | Оптимальный маршрут | Температура |
| :---- | :---- | :---- | :---- | :---- | :---- |
| **`01`** | `Тест-драйв без тормозов` | `left (new_act: true)` | `top (2x1 широкая)` | `RIGHT → UP → LEFT → UP (4 хода)` | `Выкл.` |
| **`02`** | `Зацеп краем` | `bottom` | `top (2x1 широкая)` | `RIGHT → UP → LEFT → UP → RIGHT → UP (6 ходов)` | `Выкл.` |
| **`03`** | `Гипсокартон по акции` | `bottom` | `left (1x1 узкая)` | `UP → UP → LEFT (3 хода)` | `36°C (WARM, 3★)` |
| **`04`** | `Разворот на 90 градусов` | `bottom (new_act: true)` | `top (1x1 узкая, вертикально 1x2)` | `UP → RIGHT → UP (3 хода)` | `36°C (WARM, 3★)` |
| **`05`** | `Двойной пируэт (CCW 90°)` | `bottom (вертикально 1x2)` | `top (1x1 узкая, вертикально 1x2)` | `UP → RIGHT → DOWN → RIGHT → UP (5 ходов)` | `35°C (WARM, 3★)` |
| **`06`** | `Карусель диспетчера` | `bottom` | `top (1x1 узкая)` | `UP → LEFT → RIGHT → UP (4 хода)` | `36°C (WARM, 3★)` |

# **res://data/levels/level\_01.json**

```
{
  "id": "level_01",
  "title_key": "lvl_01_title",
  "curator": "alice",
  "grid": { "width": 6, "height": 6 },
  "entry": { "side": "left", "new_act": true },
  "temp": { "start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": false },
  "platform_start": {
    "cells": [[0, 4], [1, 4]]
  },
  "portal": { "cells": [[1, 0], [2, 0]], "side": "top", "active": true },
  "tiles": [],
  "walls": [
    { "pos": [0, 2], "type": "solid" },
    { "pos": [3, 1], "type": "solid" },
    { "pos": [4, 4], "type": "solid" }
  ],
  "buttons": [],
  "lasers": []
}
```

# **res://data/levels/level\_02.json**

```
{
  "id": "level_02",
  "title_key": "lvl_02_title",
  "curator": "alice",
  "grid": { "width": 6, "height": 6 },
  "entry": { "side": "bottom", "new_act": false },
  "temp": { "start": 60, "step_cost": 0, "warm_threshold": 25, "enabled": false },
  "platform_start": {
    "cells": [[2, 5], [3, 5]]
  },
  "portal": { "cells": [[4, 0], [5, 0]], "side": "top", "active": true },
  "tiles": [
    { "pos": [0, 0], "type": "void" },
    { "pos": [1, 0], "type": "void" },
    { "pos": [2, 0], "type": "void" },
    { "pos": [3, 0], "type": "void" }
  ],
  "walls": [
    { "pos": [1, 5], "type": "solid" },
    { "pos": [1, 1], "type": "solid" },
    { "pos": [4, 3], "type": "solid" }
  ],
  "buttons": [],
  "lasers": []
}
```

# **res://data/levels/level\_03.json**

```
{
  "id": "level_03",
  "title_key": "lvl_03_title",
  "curator": "alice",
  "grid": { "width": 6, "height": 6 },
  "entry": { "side": "bottom", "new_act": false },
  "temp": { "start": 60, "step_cost": 8, "warm_threshold": 25, "enabled": true },
  "platform_start": {
    "cells": [[2, 5], [3, 5]]
  },
  "portal": { "cells": [[0, 1]], "side": "left", "active": true },
  "tiles": [],
  "walls": [
    { "pos": [2, 2], "type": "fragile" },
    { "pos": [3, 2], "type": "fragile" },
    { "pos": [0, 3], "type": "solid" },
    { "pos": [5, 3], "type": "solid" },
    { "pos": [3, 0], "type": "solid" }
  ],
  "buttons": [],
  "lasers": []
}
```

# **res://data/levels/level\_04.json**

```json
{
  "id": "level_04",
  "title_key": "lvl_04_title",
  "curator": "boris",
  "grid": { "width": 6, "height": 6 },
  "entry": { "side": "bottom", "new_act": true },
  "temp": { "start": 60, "step_cost": 8, "warm_threshold": 25, "enabled": true },
  "platform_start": {
    "cells": [[0, 5], [1, 5]]
  },
  "portal": { "cells": [[3, 0]], "side": "top", "active": true },
  "tiles": [
    { "pos": [3, 3], "type": "rotator", "direction": "cw" }
  ],
  "walls": [
    { "pos": [0, 2], "type": "solid" },
    { "pos": [2, 5], "type": "solid" },
    { "pos": [2, 0], "type": "solid" },
    { "pos": [2, 1], "type": "solid" },
    { "pos": [4, 0], "type": "solid" },
    { "pos": [4, 1], "type": "solid" }
  ],
  "buttons": [],
  "lasers": []
}
```

# **res://data/levels/level\_05.json**

```json
{
  "id": "level_05",
  "title_key": "lvl_05_title",
  "curator": "boris",
  "grid": { "width": 6, "height": 6 },
  "entry": { "side": "bottom", "new_act": false },
  "temp": { "start": 60, "step_cost": 5, "warm_threshold": 25, "enabled": true },
  "platform_start": {
    "cells": [[1, 4], [1, 5]]
  },
  "portal": { "cells": [[4, 0]], "side": "top", "active": true },
  "tiles": [
    { "pos": [1, 2], "type": "rotator", "direction": "cw" },
    { "pos": [4, 3], "type": "rotator", "direction": "cw" },
    { "pos": [5, 2], "type": "void" }
  ],
  "walls": [
    { "pos": [4, 2], "type": "fragile" },
    { "pos": [3, 4], "type": "solid" },
    { "pos": [3, 0], "type": "solid" }
  ],
  "buttons": [],
  "lasers": []
}
```

# **res://data/levels/level\_06.json**

```
{
  "id": "level_06",
  "title_key": "lvl_06_title",
  "curator": "boris",
  "grid": { "width": 6, "height": 6 },
  "entry": { "side": "bottom", "new_act": false },
  "temp": { "start": 60, "step_cost": 6, "warm_threshold": 25, "enabled": true },
  "platform_start": {
    "cells": [[4, 5], [5, 5]]
  },
  "portal": { "cells": [[4, 0]], "side": "top", "active": true },
  "tiles": [
    { "pos": [1, 3], "type": "rotator", "direction": "ccw" },
    { "pos": [2, 5], "type": "rotator", "direction": "cw" }
  ],
  "walls": [
    { "pos": [4, 2], "type": "fragile" },
    { "pos": [1, 4], "type": "solid" },
    { "pos": [5, 2], "type": "solid" }
  ],
  "buttons": [],
  "lasers": []
}
```
