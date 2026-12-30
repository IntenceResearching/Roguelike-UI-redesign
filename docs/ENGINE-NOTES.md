# ENGINE-NOTES — на что опирается код и чем это сверено

Правила взяты из `docs/ENGINE-RULES.md` в репозитории PlatoonSquadGenerator
(там же указаны логи и `файл:строка`). Здесь — только те, что реально повлияли
на этот мод, и то, чем они подтверждены **для этого мода**.

| Правило (по PSG) | Как применено здесь | Чем сверено |
|---|---|---|
| E-2: `import()` возвращает окружение модуля, `return` никто не видит | каждый файл отдаёт глобальные функции (`Create`, `RoguiPlan`, `RoguiRefresh`, `Read`), хуки читают их из окружения | mock загружает модули так же (`loadfile(..., env)`) |
| E-3: строгие глобалы, чтение отсутствующего имени бросает | все необязательные глобалы читаются `rawget(_G, ...)`: `Prefs`, `Sync`, `__active_mods`, `__language`, `LOG`, `WARN` | mock-окружение специально бросает на незнакомое имя — тест падает, если забыть `rawget` |
| E-4: в UI-окружении нет сим-глобалов | мод не вызывает `GetGameTick`, `SimCallback`, `GetFocusArmy` и прочее сим-API; вся логика — на `GetFrame(0)`, `Sync`, `Prefs` | grep по `lua/` + mock без сим-глобалов |
| E-16: MAUI `LazyVar`, контрол-родитель сам себе — фатальный дамп | позиции задаются `LayoutHelpers.AtLeftTopIn/AtTopIn/AtHorizontalCenterIn/FillParent`, без ручных `Top:Set(function() ... parent ... end)` на самого себя | mock повторяет семантику LazyVar |
| E-17: обход штатного `HandleEvent` ломает доставку `ButtonRelease` | все интерактивные элементы возвращают `true` только на свои события и не подменяют цепочку «насовсем»; драг — через `PostDragger` | mock вызывает `HandleEvent` вручную, как движок |
| E-18: `SetTexture('')` → `Invalid name` | текстура ставится только из каталога, путь всегда `<location>/textures/<icon>.dds`; пустых строк нет | `tools/make_icons.py` генерирует ровно те имена, что в `catalog.lua` |
| E-19: неограниченный лог = лаг | `WARN_ONCE` и счётчик `failures <= 3`; `LOG` только на старте и на выборе карты | mock: 134 проверки, ни одного лишнего WARN |
| E-21: Lua 5.0 — 32 upvalue, нет `goto`, `arg` вместо `select` | состояние в одной таблице `S`, а не в десятках замыканий; `select` не используется | `tools/lua50_guard.py` + mock на Lua |
| E-41/E-42: нет `%`, `#`, `string.match`, `math.huge`, `table.unpack/pack`; `#` в движке — комментарий | весь код держится стоковой 5.0; найденный `%` в `CycleConfig` заменён на явный перенос индекса | `tools/lua50_guard.py` (стрипает строки/комментарии, поэтому `'%d'` в `string.format` не ложно-срабатывает) |
| E-43: переменные `for` одни на все итерации, замыкание видит финальное значение | индекс карты копируется в локальную (`local index = i`) перед замыканием; ячейки и рельсы хранят `entry` в локальной переменной, а не в переменной цикла | mock создаёт 4 карты и 48 ячеек — каждая кликабельна своей картой/своим статом |

## Что сверено с исходниками FAF (`FAForever/fa`, ветка develop на 30.12.2026)

| API | Где в `fa` | Как используется |
|---|---|---|
| `HideGameUI(state)` — глобал из `lua/ui/game/gamemain.lua` | `gamemain.lua:878` | хук в `hook/lua/ui/game/gamemain.lua`; панель прячется вместе с HUD |
| `NISMode(state)` + глобал `NISActive` — переключатель катсцен | `gamemain.lua:944` | хук: катсцена прячет панель и ставит карты в очередь |
| `Tooltip.CreateMouseoverDisplay(parent, {text=, body=}, delay, extended, width, forced)` | `lua/ui/game/tooltip.lua:33` | подсказки ячеек |
| `LayoutHelpers.ScaleNumber/SetDimensions/AtLeftTopIn/AtHorizontalCenterIn/FillParent/GetPixelScaleFactor` | `lua/maui/layouthelpers.lua` | вся геометрия; единицы — проектные, не пиксели |
| `Text.Width` следует за `TextAdvance()`, если не включён клип | `lua/maui/text.lua:52` | значение центрируется под иконкой без ручного измерения |
| `Prefs.GetFromCurrentProfile / SetToCurrentProfile` | `lua/user/prefs.lua:91,116` | настройки панели в профиле; без профиля (реплей) — дефолты, без падения |
| `PostDragger` обязателен для перетаскивания | `psg/ui.lua` (рабочий приём) | перетаскивание панели за шапку |
| `__active_mods[i].uid/location` | `lua/ui/lobby/ModsManager.lua` | поиск своей папки по uid-шаблону |

## Чего эти заметки не доказывают

* Ни одна строка здесь не подтверждена запуском в игре. Первый прогон —
  `docs/EVIDENCE.md`.
* MAUI-заглушки не воспроизводят рендер: они доказывают, что код *исполняется*
  и что видимость/страницы/состояния меняются как задумано, а не что панель
  выглядит правильно. Внешний вид сверяется макетом (`preview/`) до игры.
