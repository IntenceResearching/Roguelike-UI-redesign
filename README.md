# Roguelike UI Redesign

Косметический UI-мод (FAF, SCFA 3841) на базе мода **Roguelike Mode** от
Nuggets, плюс интерактивный макет, чтобы обсуждать дизайн до запуска игры.

Идея из переписки: вместо текстового списка статов — горизонтальная таблица,
где у каждого стата своя иконка, под иконкой значение, а на наведении —
описание. Вид подстраивается под монитор (или фиксируется игроком), панель
прячется вместе с HUD и в катсцене, а карты не всплывают, пока катсцена идёт.

## Что лежит в репозитории

```
mods/current/RoguelikeUI/     сам мод (устанавливается целиком)
  mod_info.lua                карточка FAF: ui_only = true, без сим-зависимостей
  hook/lua/ui/game/gamemain.lua   CreateUI + HideGameUI + NISMode
  hook/lua/UserSync.lua       чтение Sync.RLX (единственное место, где он ещё жив)
  lua/ui.lua                  панель, карточки, настройки, видимость (~1100 строк)
  lua/layout.lua              чистая математика раскладки (тестируется без MAUI)
  lua/catalog.lua             49 ячеек статов = строка в строку панель оригинала
  lua/theme.lua               цвета, метрики, редкости
  lua/prefs.lua               настройки в профиле FAF
  lua/provider.lua            источники: Sync.RLX через бридж / Push / автообнаружение / демо
  lua/bridge.lua              разбор Sync.RLX, RLX_Pick / RLX_Reroll, замена панелей оригинала
  textures/*.dds              38 иконок 32×32 A8R8G8B8
preview/                      интерактивный макет (HTML/JS, ничего не устанавливает)
tools/                        генератор иконок, экспорт каталога, стражи Lua 5.0
tests/                        mock-MAUI смоук-тест + раннер
docs/                         DESIGN, INTEGRATION, ENGINE-NOTES, EVIDENCE
```

## Быстрый старт

```bash
python3 tests/run_tests.py        # страж Lua 5.0 + mock-MAUI (196 проверок)
python3 tools/make_icons.py       # перегенерировать DDS и PNG-копии иконок
python3 -m http.server --directory preview 8000   # посмотреть макет
```

Моду для просмотра макета нужен живой сервер, потому что `catalog.js`
генерируется из `lua/catalog.lua`:

```bash
pip install lupa
python3 tools/export_catalog.py   # lua/catalog.lua -> preview/catalog.js
```

## Статус

* Проверено: парсинг под стоковую Lua 5.0, исполнение всех файлов на моке MAUI,
  математика раскладки, состояния «HUD скрыт» / «катсцена» / «карты в очереди»,
  разбор реальной схемы `Sync.RLX` (проценты, cost, ветераны, kill-прогресс,
  карты), отправка `RLX_Pick` / `RLX_Reroll`, отказ от чужого payload'а без
  падения.
* **Не проверено в игре.** Список на первый запуск — `docs/EVIDENCE.md`.
* Данные: контракт взят из исходника Roguelike Mode v32 (`roguelikemode.rar` в
  репозитории) — мод читает `Sync.RLX` в `UserSync` и говорит с симуляцией через
  её же `SimCallback`. Подробности: `docs/INTEGRATION.md`. Если мода нет,
  панель уходит на демо-фид с меткой `DEMO FEED`. Наш мод `ui_only`, десинк
  невозможен.

## Документы

| Файл | О чём |
|---|---|
| `docs/DESIGN.md` | требование из переписки → чем закрыто, анатомия ячейки, пресеты, скрытие, карты |
| `docs/INTEGRATION.md` | схема `Sync.RLX`, что делает бридж, двойной UI и его решения, риски |
| `docs/ENGINE-NOTES.md` | правила движка (по ENGINE-RULES из PlatoonSquadGenerator) и сверка с исходниками `FAForever/fa` |
| `docs/EVIDENCE.md` | что проверено mock-тестами, что обязательно проверить в игре |

Лицензия: MIT, см. `mods/current/RoguelikeUI/LICENSE`. Хуки FAF/GPG сохраняют
свои права. Автор мода: MacJoystick (power526).
