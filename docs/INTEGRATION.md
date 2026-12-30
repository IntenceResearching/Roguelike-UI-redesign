# INTEGRATION — как панель получает данные Roguelike Mode

Это единственное место, где мод касается чужого мода. Исходники Roguelike Mode
не публичны, поэтому гадать о его внутренностях нельзя: панель умеет три
источника и честно показывает, какой из них работает (`DEMO FEED` в шапке или
пусто при живом бридже).

Приоритет источников (`lua/provider.lua`):

1. `RoguelikeUI.Push(payload)` — публичная точка входа, самый надёжный путь.
2. `lua/bridge.lua` — файл-заготовка на 10 строк, который читает `Sync`.
3. Автообнаружение: глобалы `ROGUELIKE_UI_DATA`, `ROGUELIKE_DATA`,
   `RoguelikeModeData`, `ROGUELIKE_STATS`, `RoguelikeStats`, `roguelikeStats`
   и таблица `Sync` (ищется таблица, похожая на payload).
4. Демо-фид — детерминированная выборка, помеченная `DEMO FEED`.

## Формат payload

```lua
{
    stats = {                       -- id ячейки -> число
        land_health = 0.35,         -- +35 %, проценты — долями
        land_speed = -0.06,         -- -6 %
        drops_dropsize = 3,         -- абсолютное значение (см. kind в catalog.lua)
    },
    picks = 7,                      -- сколько карт взято (шапка панели)
    offerSerial = 12,               -- растёт, когда приходит НОВОЕ предложение
    offer = {                       -- 1-3 карты, необязательно
        {
            id = 'reinforced_plating',
            title = { us = 'Reinforced Plating', ru = 'Усиленные плиты' },
            category = 'land',
            rarity = 'rare',        -- common|uncommon|rare|epic|legendary
            lines = {
                { text = { us = '+18% land health', ru = '+18% прочности земли' }, tone = 'good' },
                { text = { us = '-6% land speed', ru = '-6% скорости земли' }, tone = 'bad' },
            },
        },
    },
}
```

Ключи `stats` — это `id` из `lua/catalog.lua` (40 штук). Незнакомые ключи
отбрасываются: чужая терминология не может раскрасить случайные ячейки.

## Путь 1. Nuggets добавляет вызов (5 строк)

В своём UI-коде, там где он знает свежие статы, рядом с отрисовкой панели:

```lua
if RoguelikeUI and RoguelikeUI.Push then
    RoguelikeUI.Push({
        stats = myStatsTable,        -- id ячеек = ключи из catalog.lua
        picks = myPicks,
        offerSerial = myOfferId,
        offer = myOfferCards,
    })
end
```

Плюс, если он готов отдавать выбор карты в UI (необязательно):

```lua
RoguelikeUI.OnPick = function(card, index)
    -- вызвать свой обычный путь выбора карты
end
```

Без `OnPick` наши карточки только показывают предложение.

## Путь 2. Свой бридж, не трогая его мод

1. Найти в папке мода (`...\mods\<uid>\`) его UI-файлы: ищи `Sync`,
   `SimCallback`, `OnSync` или название его окна статов.
2. Понять, какая таблица доезжает до UI (обычно `Sync.<что-то>`).
3. Заполнить `mods/current/RoguelikeUI/lua/bridge.lua`:

```lua
function Read(sync)
    if type(sync) ~= 'table' or type(sync.RogueModeStats) ~= 'table' then return false end
    local raw = sync.RogueModeStats
    return {
        stats = raw.buffs,      -- ключи привести к id из catalog.lua
        picks = raw.picks,
        offerSerial = raw.offerId,
        offer = raw.offer,
    }
end
```

`Read` вызывается раз в секунду; вернуть `false` — нормально (нет данных).
Ошибка внутри `Read` ловится `pcall` и логируется одной строкой.

Если его ключи статов называются иначе, перевод делается тут же, в `Read`,
а не в общем коде — так чужая терминология остаётся в одном файле.

## Путь 3. Автообнаружение

Если он уже публикует таблицу с полем `stats`/`offer`/`cards` в глобал или в
`Sync`, панель подхватит её сама. Отключается/включается в шестерёнке
(пункт «Data»), диагностика — `RoguiProviderNote()` (для лога/консоли).

## Что делать, если данных нет вообще

Панель покажет демо-фид с пометкой `DEMO FEED`, чтобы макет можно было смотреть
и обсуждать, но нельзя было спутать с настоящими числами. Демо-фид не влияет
на игру: мод `ui_only`, он не отправляет ни одного сим-сообщения.

## Безопасность

* `ui_only = true` — FAF не требует мод у других игроков, десинк невозможен.
* Никаких `SimCallback`, никаких правок blueprint'ов, никаких хуков сим-файлов.
* Единственные хуки: `CreateUI`, `HideGameUI`, `NISMode`, `OnSync` — все в UI.
* Каждый хук обёрнут в `pcall` и логирует отказ не более трёх раз (правило E-19:
  неограниченный лог сам является источником лага).
