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
  hook/lua/UserSync.lua       приём payload'а из Sync
  lua/ui.lua                  панель, карточки, настройки, видимость (~1100 строк)
  lua/layout.lua              чистая математика раскладки (тестируется без MAUI)
  lua/catalog.lua             40 ячеек статов: иконка, имя, описание, категория
  lua/theme.lua               цвета, метрики, редкости
  lua/prefs.lua               настройки в профиле FAF
  lua/provider.lua            источники данных: Push / bridge.lua / автообнаружение / демо
  lua/bridge.lua              единственный файл, который правят под чужой мод
  textures/*.dds              29 иконок 32×32 A8R8G8B8
preview/                      интерактивный макет (HTML/JS, ничего не устанавливает)
tools/                        генератор иконок, экспорт каталога, стражи Lua 5.0
tests/                        mock-MAUI смоук-тест + раннер
docs/                         DESIGN, INTEGRATION, ENGINE-NOTES, EVIDENCE
```

## Быстрый старт

```bash
python3 tests/run_tests.py        # страж Lua 5.0 + mock-MAUI (134 проверки)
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
  отказ от чужого payload'а без падения.
* **Не проверено в игре.** Список на первый запуск — `docs/EVIDENCE.md`.
* Данные Roguelike Mode: исходники мода не публичны, поэтому мод подключается
  через документированный бридж (`docs/INTEGRATION.md`) и до подключения
  показывает демо-фид с явной меткой `DEMO FEED`. Мод `ui_only`, десинк
  невозможен.

## Документы

| Файл | О чём |
|---|---|
| `docs/DESIGN.md` | требование из переписки → чем закрыто, анатомия ячейки, пресеты, скрытие, карты |
| `docs/INTEGRATION.md` | формат payload, три пути подключения к Roguelike Mode, безопасность |
| `docs/ENGINE-NOTES.md` | правила движка (по ENGINE-RULES из PlatoonSquadGenerator) и сверка с исходниками `FAForever/fa` |
| `docs/EVIDENCE.md` | что проверено mock-тестами, что обязательно проверить в игре |

Лицензия: MIT, см. `mods/current/RoguelikeUI/LICENSE`. Хуки FAF/GPG сохраняют
свои права. Автор мода: MacJoystick (power526).
