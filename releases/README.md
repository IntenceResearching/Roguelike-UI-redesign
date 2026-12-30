# releases — готовые архивы мода

Здесь лежат собранные архивы, чтобы их можно было скачать одной ссылкой прямо
из репозитория. Аплоад файлов через GitHub Releases из этой среды недоступен
(`uploads.github.com` закрыт), поэтому архив хранится в ветке; на странице
релизов он продублирован ссылкой.

| файл | размер | sha256 |
| --- | --- | --- |
| `RoguelikeUI-1.zip` | 54711 байт | `261758985aece56424e89acd42d1cd688d7ea7bc916d248d2a8b6b91b1ff05af` |
| `RoguelikeUI-2.zip` | 56807 байт | `237eff362a1bd9350792e1a535160afa0e4aa96ca018eafead79a3b017f6cd29` |

Версия 2: лист ограничен 12 ячейками в ряд и 26 % высоты экрана, показываются
только взятые статы, рейлы категорий выключены, пустой лист — шапка и строка
подсказки. Папка внутри архива теперь `roguelike_ui_redesign_2` — старую
`roguelike_ui_redesign_1` из `mods\` удалить.

## Что внутри

Одна папка `roguelike_ui_redesign_1/` — uid и версия из `mod_info.lua`, чтобы
распаковка в `...\my games\Gas Powered Games\Supreme Commander Forged Alliance\mods\`
сразу давала `mods\roguelike_ui_redesign_1\mod_info.lua`. 52 файла: наш код
(MIT), README, LICENSE и 40 иконок DDS.

**Чего внутри нет:** копий файлов Roguelike Mode из `reference/` — они
принадлежат Nuggets и не распространяются (см. `reference/README.md`).

## Собрать самому

```bash
python3 tools/make_archive.py      # -> dist/RoguelikeUI-<версия>.zip
```

Скрипт сам откажется собирать архив, если в него попадёт `reference/`,
`preview/`, `tests/`, `tools/` или исходный `.rar`, и если нет `mod_info.lua`
или сгенерированных иконок. После правки `mod_info.lua` (version) имя папки
внутри архива меняется — старую папку в `mods\` надо удалять, иначе FAF
увидит две версии.

## Проверка целостности

```bash
sha256sum releases/RoguelikeUI-1.zip     # должно совпасть с таблицей выше
```
