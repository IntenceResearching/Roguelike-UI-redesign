-- Stat catalogue: the vocabulary the panel draws.
--
-- One entry per cell. `id` is stable and is also the key of the data payload,
-- `stat` names the underlying stat so the same icon can be reused across
-- categories (land health and navy health are different cells, same stat).
-- `kind` tells the formatter what the number means.
--
-- Engine rules: Lua 5.0 only. No '#', no '%', no goto, no string.match.

local function en(us, ru)
    return { us = us, ru = ru }
end

-- Categories follow the roguelike mod's own grouping (its lobby options use
-- the same names), so a player maps cards to cells without a legend.
local categoryOrder = { 'land', 'navy', 'air', 'structures', 'drops', 'economy', 'special', 'acu' }

local categoryNames = {
    land       = en('Land', 'Земля'),
    navy       = en('Navy', 'Флот'),
    air        = en('Air', 'Авиация'),
    structures = en('Structures', 'Постройки'),
    drops      = en('Unit drops', 'Дропы'),
    economy    = en('Economy', 'Экономика'),
    special    = en('Special', 'Особое'),
    acu        = en('ACU', 'КДУ'),
}

local categoryIcons = {
    land = 'cat_land', navy = 'cat_navy', air = 'cat_air', structures = 'cat_structures',
    drops = 'cat_drops', economy = 'cat_economy', special = 'cat_special', acu = 'cat_acu',
}

local statIcons = {
    health = 'health', damage = 'damage', rof = 'rof', range = 'range',
    projspeed = 'projspeed', splash = 'splash', speed = 'speed', buildpower = 'buildpower',
    mass = 'mass', energy = 'energy', regen = 'regen', shield = 'shield',
    dropsize = 'dropsize', dropinterval = 'dropinterval', cost = 'cost',
}

local statNames = {
    health       = en('Health', 'Прочность'),
    damage       = en('Damage', 'Урон'),
    rof          = en('Rate of fire', 'Скорострельность'),
    range        = en('Range', 'Дальность'),
    projspeed    = en('Projectile speed', 'Скорость снаряда'),
    splash       = en('Splash radius', 'Радиус разлёта'),
    speed        = en('Move speed', 'Скорость хода'),
    buildpower   = en('Build power', 'Скорость постройки'),
    mass         = en('Mass income', 'Приход массы'),
    energy       = en('Energy income', 'Приход энергии'),
    regen        = en('Health regen', 'Регенерация'),
    shield       = en('Shield', 'Щит'),
    dropsize     = en('Squad size', 'Размер отряда'),
    dropinterval = en('Drop interval', 'Интервал дропа'),
}

local statDescs = {
    health = en(
        'Hit points of every unit in this category. Applies to finished units only: a unit under construction keeps its base scale until it completes.',
        'Прочность всех юнитов этой категории. Действует только на достроенные юниты: недострой держит базовое значение, пока не завершится.'),
    damage = en(
        'Damage per shot of every weapon on these units.',
        'Урон за выстрел у каждого оружия этих юнитов.'),
    rof = en(
        'Shots per second. Rate of fire is worth roughly three times health per point, so a rate-of-fire card is usually a smaller number.',
        'Выстрелов в секунду. Скорострельность стоит примерно втрое дороже прочности, поэтому карта на неё даёт меньшее число.'),
    range = en(
        'Weapon range. The range ring on the map grows with this value.',
        'Дальность оружия. Кольцо дальности на карте растёт вместе с этим значением.'),
    projspeed = en(
        'How fast projectiles travel. Does not change damage or range.',
        'Скорость полёта снарядов. Не меняет ни урон, ни дальность.'),
    splash = en(
        'Radius of area damage. Ground fire on the map shows the real radius.',
        'Радиус урона по площади. Разметка на земле показывает реальный радиус.'),
    speed = en(
        'Movement speed of these units.',
        'Скорость передвижения этих юнитов.'),
    buildpower = en(
        'Build power of everything you own that builds, including engineers, factories, mass extractors and radar.',
        'Скорость постройки у всего, что у тебя строит: инженеры, заводы, массы, радары.'),
    mass = en(
        'Mass income multiplier. Applied to your extractors and mass fabricators.',
        'Множитель прихода массы. Действует на экстракторы и фабрикаторы массы.'),
    energy = en(
        'Energy income multiplier.',
        'Множитель прихода энергии.'),
    regen = en(
        'Health restored per second. Percentage regeneration stacks and compounds.',
        'Прочность в секунду. Процентная регенерация складывается и перемножается.'),
    shield = en(
        'Shield hit points and shield regeneration of shielded units.',
        'Прочность щитов и их регенерация у юнитов со щитом.'),
    dropsize = en(
        'How many units arrive with one reinforcement drop.',
        'Сколько юнитов приходит в одном дропе подкрепления.'),
    dropinterval = en(
        'Time between reinforcement drops. Lower is better.',
        'Время между дропами подкрепления. Меньше — лучше.'),
}

-- Which stats each category exposes, in cell order.
local categoryStats = {
    land       = { 'health', 'damage', 'rof', 'range', 'projspeed', 'splash', 'speed' },
    navy       = { 'health', 'damage', 'rof', 'range', 'projspeed', 'splash', 'speed' },
    air        = { 'health', 'damage', 'rof', 'range', 'projspeed', 'splash', 'speed' },
    structures = { 'health', 'damage', 'rof', 'range', 'splash', 'buildpower' },
    drops      = { 'dropsize', 'dropinterval' },
    economy    = { 'mass', 'energy', 'buildpower' },
    special    = { 'regen', 'shield' },
    acu        = { 'health', 'damage', 'rof', 'range', 'regen', 'buildpower' },
}

-- Non-percentage stats: their payload value is a plain number, not a delta.
local absoluteStats = { dropsize = true, dropinterval = true }

local stats = {}
local ordered = {}
local byId = {}
local i
for i = 1, table.getn(categoryOrder) do
    local categoryId = categoryOrder[i]
    local list = categoryStats[categoryId]
    local j
    for j = 1, table.getn(list) do
        local stat = list[j]
        local entry = {
            id = categoryId .. '_' .. stat,
            category = categoryId,
            stat = stat,
            icon = statIcons[stat] or stat,
            name = statNames[stat],
            desc = statDescs[stat],
            kind = absoluteStats[stat] and 'absolute' or 'percent',
            order = (i - 1) * 100 + j,
        }
        table.insert(ordered, entry)
        stats[entry.id] = entry
    end
end

--- Category descriptors in display order.
function RoguiCategories()
    local out = {}
    local i
    for i = 1, table.getn(categoryOrder) do
        local id = categoryOrder[i]
        table.insert(out, {
            id = id,
            name = categoryNames[id],
            icon = categoryIcons[id],
        })
    end
    return out
end

--- All stat cells in display order (category-major).
function RoguiStats()
    return ordered
end

--- One stat cell by id, or nil.
function RoguiStat(id)
    return stats[id]
end

--- Number of cells in the catalogue.
function RoguiStatCount()
    return table.getn(ordered)
end

--- Localised text out of a { us = , ru = } pair. `language` is __language,
--- where Russian clients report 'ru'.
function RoguiText(pair, language)
    if type(pair) ~= 'table' then return tostring(pair) end
    if language == 'ru' and pair.ru then return pair.ru end
    return pair.us or pair.ru or ''
end

--- Format a payload value for display.
--- percent stats: 0.15 -> '+15%', -0.08 -> '-8%'
--- absolute stats: 12 -> '12'
function RoguiFormatValue(entry, value)
    if value == nil then return '?' end
    if type(value) ~= 'number' then
        if type(value) == 'string' then return value end
        return '?'
    end
    if entry and entry.kind == 'absolute' then
        if value == math.floor(value) then
            return string.format('%d', value)
        end
        return string.format('%.1f', value)
    end
    local rounded = math.floor(math.abs(value) * 100 + 0.5)
    local sign = '+'
    if value < 0 then sign = '-' end
    if rounded == 0 then sign = '' end
    return sign .. string.format('%d', rounded) .. '%'
end

--- Colour class of a value: 'good', 'bad', 'zero' or 'unknown'.
function RoguiValueTone(value)
    if type(value) ~= 'number' then return 'unknown' end
    if value > 0 then return 'good' end
    if value < 0 then return 'bad' end
    return 'zero'
end
