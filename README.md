# Roguelike UI Redesign

Косметический UI-мод (FAF, SCFA 3841) на базе мода **Roguelike Mode** от
Nuggets, плюс интерактивный макет, чтобы обсуждать дизайн до запуска игры.

Идея из переписки: вместо текстового списка статов — горизонтальная таблица,
где у каждого стата своя иконка, под иконкой значение, а на наведении —
описание. Вид подстраивается под монитор (или фиксируется игроком), панель
прячется вместе с HUD и в катсцене, а карты не всплывают, пока катсцена идёт.
Убрать панель с карты можно маленькой стрелкой-табом на границе экрана — как у
базовых панелей FA.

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
reference/roguelikemode-v32-ui/  НЕТРОНУТЫЕ копии UI-части оригинала (автор Nuggets)
                             + MANIFEST.txt (sha256 каждого файла)
preview/                      интерактивный макет (HTML/JS, ничего не устанавливает)
tools/                        генератор иконок, экспорт каталога, стражи Lua 5.0
tests/                        mock-MAUI смоук-тест + раннер
docs/                         DESIGN, INTEGRATION, ENGINE-NOTES, EVIDENCE
```

## Скачать

Готовый архив: `releases/RoguelikeUI-5.zip` в этом репозитории (52 файла).
Внутри одна папка **`roguelike_ui_redesign`** — распаковать в
`...\my games\Gas Powered Games\Supreme Commander Forged Alliance\mods\`,
должно получиться `mods\roguelike_ui_redesign\mod_info.lua`.
Происхождение и контрольная сумма — `releases/README.md`.

Имя папки не меняется от версии к версии: обновление — это распаковка нового
архива **поверх** старого. Номер версии живёт только в `mod_info.lua`
(`version` и цифра в `uid`).

Собрать самому: `python3 tools/make_archive.py` (архив кладётся в `dist/`,
в git не попадает; в `releases/` лежит уже собранный).

В архив идёт только наш мод. Копии UI-файлов оригинала из `reference/` в него
**не попадают** — они принадлежат Nuggets; скрипт сборки это проверяет.

## Быстрый старт

```bash
python3 tests/run_tests.py        # страж Lua 5.0 + mock-MAUI (196 проверок)
python3 tools/make_icons.py       # перегенерировать DDS и PNG-копии иконок
python3 tools/make_archive.py     # собрать архив мода для установки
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
| `docs/REFERENCE-UI.md` | принципы UI-части оригинала (панель, карты, кит), метрики и палитра, что оттуда стоит довести |
| `docs/REQUIREMENTS.md` | сверка с условиями «UI» из переписки: пункт → статус → где → чем проверено |
| `docs/EVIDENCE.md` | что проверено по исходнику и тестами, что обязательно проверить в игре |

Лицензия: MIT на **наш** код, см. `mods/current/RoguelikeUI/LICENSE`. Хуки FAF/GPG
сохраняют свои права.

Код и текстуры Roguelike Mode — **собственность Nuggets**, файла лицензии в его
архиве нет (значит права сохранены за автором). В `reference/` лежат только
нетронутые копии для изучения, они не входят в сборку нашего мода; статус и
правила — `reference/README.md`.
