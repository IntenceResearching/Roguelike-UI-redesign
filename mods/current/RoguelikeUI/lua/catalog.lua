-- Stat catalogue: the vocabulary the panel draws.
--
-- Every cell here mirrors one row of the Roguelike Mode stat panel
-- (modules/ui/stat_panel.lua, SECTIONS) one for one, in the same order and with
-- the same meaning. `source` says exactly where the value lives in the mod's
-- published table (Sync.RLX.Stats[army]); lua/bridge.lua reads it and nothing
-- else decides that mapping, so the redesign cannot drift from the mod.
--
-- kind:
--   'percent'  fraction of a percent-value          -> '+35%'
--   'cost'     fraction, lower is better            -> green on '-6%'
--   'signed'   absolute bonus (splash, veterancy)    -> '+3'
--   'income'   mass per second                       -> '+1.5/s'
--   'count'    plain integer                         -> '12'
--   'killline' { have, need }                        -> '34/60'
--
-- Engine rules: Lua 5.0 only. No '#', no '%', no goto, no string.match.

local function t(us, ru)
    return { us = us, ru = ru }
end

local DOMAIN_RU = {
    LAND = 'земли',
    AIR = 'авиации',
    NAVY = 'флота',
    BASE = 'построек',
    ACU = 'КДУ',
}

local categoryOrder = { 'land', 'air', 'navy', 'structures', 'shields', 'economy', 'regen', 'acu', 'special' }

local categoryNames = {
    land       = t('Land', 'Земля'),
    air        = t('Air', 'Авиация'),
    navy       = t('Navy', 'Флот'),
    structures = t('Structures', 'Постройки'),
    shields    = t('Shields', 'Щиты'),
    economy    = t('Economy', 'Экономика'),
    regen      = t('Regen', 'Регенерация'),
    acu        = t('ACU', 'КДУ'),
    special    = t('Special', 'Особое'),
}

local categoryIcons = {
    land = 'cat_land', air = 'cat_air', navy = 'cat_navy',
    structures = 'cat_structures', shields = 'cat_shield',
    economy = 'cat_economy', regen = 'cat_regen', acu = 'cat_acu',
    special = 'cat_special',
}

-- Descriptions. The domain is substituted so one text serves every domain and
-- cannot drift between land and navy.
local function healthDesc(domain)
    return t(
        'Hit points of every ' .. domain .. ' unit. Applies to finished units only: a unit under construction keeps its base scale until it completes.',
        'Прочность всех юнитов этой категории (' .. (DOMAIN_RU[domain] or '') .. '). Действует только на достроенные юниты: недострой держит базовое значение, пока не завершится.')
end

local function damageDesc(domain)
    return t(
        'Damage per shot of every weapon on these units (' .. domain .. ').',
        'Урон за выстрел у каждого оружия (' .. (DOMAIN_RU[domain] or '') .. ').')
end

local function rangeDesc(domain)
    return t(
        'Weapon range. The range ring on the map grows with this value.',
        'Дальность оружия (' .. (DOMAIN_RU[domain] or '') .. '). Кольцо дальности на карте растёт вместе со значением.')
end

local function speedDesc(domain)
    return t(
        'Movement speed of these units.',
        'Скорость передвижения (' .. (DOMAIN_RU[domain] or '') .. ').')
end

local function rofDesc(domain)
    return t(
        'Shots per second. Rate of fire is the expensive stat: one point of it is worth about three points of health, so a card gives a smaller number here.',
        'Выстрелов в секунду (' .. (DOMAIN_RU[domain] or '') .. '). Скорострельность — дорогой стат: одно очко примерно равно трём очкам прочности, поэтому карта даёт здесь меньшее число.')
end

local function aoeDesc(domain)
    return t(
        'Splash radius. Ground fire on the map shows the real radius, including this bonus.',
        'Радиус разлёта (' .. (DOMAIN_RU[domain] or '') .. '). Разметка на земле показывает реальный радиус с учётом бонуса.')
end

local function vetDesc(domain)
    return t(
        'Veterancy levels granted to newly built units of this category. Free veterancy means more health and damage from the first second.',
        'Уровни ветерана, которые получают только что построенные юниты (' .. (DOMAIN_RU[domain] or '') .. '). Бесплатный ветеран — больше прочности и урона с первой секунды.')
end

local function costDesc(domain)
    return t(
        'Net change of build cost for this category, after cost cards and the cost-increase lobby option. Lower is better: a discount is negative here and green.',
        'Итоговое изменение стоимости постройки (' .. (DOMAIN_RU[domain] or '') .. '), с учётом карт стоимости и лобби-опции удорожания. Меньше — лучше: скидка отрицательная и зелёная.')
end

local naSpeed = t(
    'Air units are deliberately excluded from speed buffs, so no card can change this row. It exists so the absence is visible rather than a missing cell.',
    'Авиация намеренно исключена из бонусов скорости: ни одна карта не меняет эту строку. Ячейка существует, чтобы отсутствие было видно, а не выглядело пропуском.')

local statNames = {
    health = t('Health', 'Прочность'),
    damage = t('Damage', 'Урон'),
    range = t('Range', 'Дальность'),
    speed = t('Speed', 'Скорость'),
    rof = t('Rate of fire', 'Скорострельность'),
    aoe = t('Splash radius', 'Радиус разлёта'),
    vet = t('Spawn veterancy', 'Ветеран при спавне'),
    cost = t('Build cost', 'Стоимость'),
    buildpower = t('Build power', 'Скорость постройки'),
    strength = t('Shield strength', 'Прочность щита'),
    regen = t('Shield regeneration', 'Регенерация щита'),
    size = t('Shield radius', 'Радиус щита'),
    massprod = t('Mass production', 'Производство массы'),
    energyprod = t('Energy production', 'Производство энергии'),
    income = t('Mass income', 'Приход массы'),
    masstotal = t('Mass granted', 'Выдано массы'),
    flat = t('Flat regen', 'Плоская регенерация'),
    pctregen = t('Regen bonus', 'Бонус регенерации'),
    spawned = t('Units spawned', 'Заспавнено юнитов'),
    killline = t('Mass to next pick', 'Массы до выбора'),
}

-- stat icon names live in textures/ (generated by tools/make_icons.py)
local statIcons = {
    health = 'health', damage = 'damage', range = 'range', speed = 'speed',
    rof = 'rof', aoe = 'splash', vet = 'vet', cost = 'cost',
    buildpower = 'buildpower', strength = 'shield', regen = 'regen',
    size = 'shield_size', massprod = 'mass', energyprod = 'energy',
    income = 'income', masstotal = 'mass_total', flat = 'regen_flat',
    pctregen = 'regen', spawned = 'spawned', killline = 'killline',
}

-- [[ category, key, kind, source descriptor, name override, description override ]]
local rowSpec = {
    { 'land', 'health', 'percent', { kind = 'pct', domain = 'LAND', stat = 'HEALTH' } },
    { 'land', 'damage', 'percent', { kind = 'pct', domain = 'LAND', stat = 'DAMAGE' } },
    { 'land', 'range', 'percent', { kind = 'pct', domain = 'LAND', stat = 'RANGE' } },
    { 'land', 'speed', 'percent', { kind = 'pct', domain = 'LAND', stat = 'SPEED' } },
    { 'land', 'rof', 'percent', { kind = 'pct', domain = 'LAND', stat = 'ROF' } },
    { 'land', 'aoe', 'signed', { kind = 'aoe', domain = 'LAND', stat = 'AOE' } },
    { 'land', 'vet', 'signed', { kind = 'vet', domain = 'LAND' } },
    { 'land', 'cost', 'cost', { kind = 'cost', domain = 'LAND' } },

    { 'air', 'health', 'percent', { kind = 'pct', domain = 'AIR', stat = 'HEALTH' } },
    { 'air', 'damage', 'percent', { kind = 'pct', domain = 'AIR', stat = 'DAMAGE' } },
    { 'air', 'range', 'percent', { kind = 'pct', domain = 'AIR', stat = 'RANGE' } },
    { 'air', 'speed', 'na', nil, nil, naSpeed },
    { 'air', 'rof', 'percent', { kind = 'pct', domain = 'AIR', stat = 'ROF' } },
    { 'air', 'aoe', 'signed', { kind = 'aoe', domain = 'AIR', stat = 'AOE' } },
    { 'air', 'vet', 'signed', { kind = 'vet', domain = 'AIR' } },
    { 'air', 'cost', 'cost', { kind = 'cost', domain = 'AIR' } },

    { 'navy', 'health', 'percent', { kind = 'pct', domain = 'NAVY', stat = 'HEALTH' } },
    { 'navy', 'damage', 'percent', { kind = 'pct', domain = 'NAVY', stat = 'DAMAGE' } },
    { 'navy', 'range', 'percent', { kind = 'pct', domain = 'NAVY', stat = 'RANGE' } },
    { 'navy', 'speed', 'percent', { kind = 'pct', domain = 'NAVY', stat = 'SPEED' } },
    { 'navy', 'rof', 'percent', { kind = 'pct', domain = 'NAVY', stat = 'ROF' } },
    { 'navy', 'aoe', 'signed', { kind = 'aoe', domain = 'NAVY', stat = 'AOE' } },
    { 'navy', 'vet', 'signed', { kind = 'vet', domain = 'NAVY' } },
    { 'navy', 'cost', 'cost', { kind = 'cost', domain = 'NAVY' } },

    { 'structures', 'health', 'percent', { kind = 'pct', domain = 'BASE', stat = 'HEALTH' } },
    { 'structures', 'damage', 'percent', { kind = 'pct', domain = 'BASE', stat = 'DAMAGE' } },
    { 'structures', 'range', 'percent', { kind = 'pct', domain = 'BASE', stat = 'RANGE' } },
    { 'structures', 'rof', 'percent', { kind = 'pct', domain = 'BASE', stat = 'ROF' } },
    { 'structures', 'aoe', 'signed', { kind = 'aoe', domain = 'BASE', stat = 'AOE' } },
    { 'structures', 'buildpower', 'percent', { kind = 'bp', stat = 'ALL' } },
    { 'structures', 'cost', 'cost', { kind = 'cost', domain = 'BASE' } },

    { 'shields', 'strength', 'percent', { kind = 'pct', domain = 'SHIELD', stat = 'STRENGTH' } },
    { 'shields', 'regen', 'percent', { kind = 'pct', domain = 'SHIELD', stat = 'REGEN' } },
    { 'shields', 'size', 'percent', { kind = 'pct', domain = 'SHIELD', stat = 'SIZE' } },

    { 'economy', 'massprod', 'percent', { kind = 'pct', domain = 'MASS', stat = 'PRODUCTION' } },
    { 'economy', 'energyprod', 'percent', { kind = 'pct', domain = 'ENERGY', stat = 'PRODUCTION' } },
    { 'economy', 'income', 'income', { kind = 'raw', field = 'income' } },
    { 'economy', 'masstotal', 'count', { kind = 'raw', field = 'massTotal' } },

    { 'regen', 'flat', 'signed', { kind = 'aoe', domain = 'HEALTHREGEN', stat = 'FLAT' } },
    { 'regen', 'pct', 'percent', { kind = 'pct', domain = 'HEALTHREGEN', stat = 'PCT' } },

    { 'acu', 'health', 'percent', { kind = 'pct', domain = 'ACU', stat = 'HEALTH' } },
    { 'acu', 'damage', 'percent', { kind = 'pct', domain = 'ACU', stat = 'DAMAGE' } },
    { 'acu', 'range', 'percent', { kind = 'pct', domain = 'ACU', stat = 'RANGE' } },
    { 'acu', 'speed', 'percent', { kind = 'pct', domain = 'ACU', stat = 'SPEED' } },
    { 'acu', 'rof', 'percent', { kind = 'pct', domain = 'ACU', stat = 'ROF' } },
    { 'acu', 'aoe', 'signed', { kind = 'aoe', domain = 'ACU', stat = 'AOE' } },
    { 'acu', 'buildpower', 'percent', { kind = 'pct', domain = 'ACU', stat = 'BUILDPOWER' } },

    { 'special', 'spawned', 'count', { kind = 'raw', field = 'spawned' } },
    { 'special', 'killline', 'killline', { kind = 'tick' } },
}

local descFor = {
    health = healthDesc, damage = damageDesc, range = rangeDesc,
    speed = speedDesc, rof = rofDesc, aoe = aoeDesc, vet = vetDesc, cost = costDesc,
}

local specialDesc = {
    buildpower = t(
        'Build power of everything you own that builds: engineers, factories, mass extractors and radar.',
        'Скорость постройки у всего, что строит: инженеры, заводы, экстракторы массы, радары.'),
    strength = t(
        'Shield hit points. Shields ignore domains: they sit on structures, land units and a few air units, so the mod reports them in one section.',
        'Прочность щитов. Щиты не привязаны к домену: они есть у построек, части земли и пары воздушных юнитов, поэтому мод держит их отдельной секцией.'),
    regen = t(
        'How fast a shield restores itself.',
        'Как быстро щит восстанавливается.'),
    size = t(
        'Shield radius: a bigger bubble covers more of your army.',
        'Радиус щита: больший купол накрывает больше армии.'),
    massprod = t(
        'Mass production multiplier for your extractors and fabricators.',
        'Множитель производства массы: экстракторы и фабрикаторы.'),
    energyprod = t(
        'Energy production multiplier.',
        'Множитель производства энергии.'),
    income = t(
        'Permanent mass per second from permanent-income cards.',
        'Постоянная масса в секунду от карт постоянного дохода.'),
    masstotal = t(
        'Total mass handed to you instantly by cards this game.',
        'Сколько массы карты выдали мгновенно за эту игру.'),
    flat = t(
        'Health restored per second, flat bonus.',
        'Прочность в секунду, плоская прибавка.'),
    pctregen = t(
        'Percentage health regeneration. Percentage regeneration stacks and compounds.',
        'Процентная регенерация прочности. Процентные бонусы складываются и перемножаются.'),
    spawned = t(
        'Units delivered to you by drop cards and loot trucks.',
        'Сколько юнитов вам выдали карты дропов и грузовики.'),
    killline = t(
        'Kill progress towards the next pick when picks are earned by kills. Empty when that lobby option is off.',
        'Прогресс убийств до следующего выбора, когда выбор даётся за убийства. Пусто, если эта опция лобби выключена.'),
}

local stats = {}
local ordered = {}
local byId = {}

local i
for i = 1, table.getn(rowSpec) do
    local spec = rowSpec[i]
    local category, key, kind, source, nameOverride, descOverride = spec[1], spec[2], spec[3], spec[4], spec[5], spec[6]
    local domain = source and source.domain
    local entry = {
        id = category .. '_' .. key,
        category = category,
        key = key,
        kind = kind,
        source = source,
        icon = statIcons[key] or key,
        name = nameOverride or statNames[key] or t(key, key),
        desc = descOverride
            or (descFor[key] and descFor[key](domain or 'BASE'))
            or specialDesc[key]
            or t('', ''),
        na = kind == 'na' or false,
        invert = kind == 'cost',
        order = i,
    }
    table.insert(ordered, entry)
    byId[entry.id] = entry
end

--- Category descriptors in display order.
function RoguiCategories()
    local out = {}
    local c
    for c = 1, table.getn(categoryOrder) do
        local id = categoryOrder[c]
        table.insert(out, { id = id, name = categoryNames[id], icon = categoryIcons[id] })
    end
    return out
end

--- All stat cells in display order (category-major, same as the mod's panel).
function RoguiStats()
    return ordered
end

--- One cell by id, or nil.
function RoguiStat(id)
    return byId[id]
end

--- Number of cells.
function RoguiStatCount()
    return table.getn(ordered)
end

--- Localised text out of a { us = , ru = } pair or a plain string.
function RoguiText(pair, language)
    if pair == nil then return '' end
    if type(pair) ~= 'table' then return tostring(pair) end
    if language == 'ru' and pair.ru then return pair.ru end
    return pair.us or pair.ru or ''
end

local function trimZero(text)
    return text
end

local function fmtFraction(fraction)
    local percent = math.abs(fraction) * 100
    local rounded = math.floor(percent * 10 + 0.5) / 10
    if rounded == math.floor(rounded) then
        return string.format('%d', rounded)
    end
    return string.format('%.1f', rounded)
end

--- Format a payload value for display.
--- percent/cost: 0.153 -> '+15.3%'; signed: 3 -> '+3'; income: 1.5 -> '+1.5/s'
function RoguiFormatValue(entry, value)
    if entry == nil then return '?' end
    if entry.na then return 'n/a' end
    if value == nil then return '-' end

    local kind = entry.kind
    if kind == 'killline' then
        if type(value) ~= 'table' then return '-' end
        local have = value.have or 0
        local need = value.need or 0
        if need <= 0 then return '-' end
        return string.format('%d/%d', math.floor(have), math.floor(need))
    end

    if type(value) ~= 'number' then
        if type(value) == 'string' then return value end
        return '?'
    end

    if kind == 'percent' or kind == 'cost' then
        if value > -0.0005 and value < 0.0005 then return '-' end
        local sign = '+'
        if value < 0 then sign = '-' end
        -- A cell is 26 units wide, so the value has to be short: '+16%' rather
        -- than '+15.5%'. A decimal is not worth a clipped line.
        return sign .. tostring(math.floor(math.abs(value) * 100 + 0.5)) .. '%'
    end

    if kind == 'signed' then
        if value > -0.0005 and value < 0.0005 then return '-' end
        local sign = '+'
        if value < 0 then sign = '-' end
        local magnitude = math.abs(value)
        local text
        if magnitude == math.floor(magnitude) then
            text = string.format('%d', magnitude)
        else
            text = string.format('%.1f', magnitude)
        end
        return sign .. text
    end

    if kind == 'income' then
        if value <= 0.0005 then return '-' end
        return '+' .. string.format('%.1f', value) .. '/s'
    end

    if kind == 'count' then
        if value <= 0 then return '-' end
        return string.format('%d', math.floor(value))
    end

    return tostring(value)
end

--- Colour tone of a value: 'good', 'bad', 'zero', 'unknown', 'na'.
function RoguiValueTone(entry, value)
    if entry and entry.na then return 'na' end
    if value == nil then return 'unknown' end
    if type(value) == 'table' then
        local have = value.have or 0
        local need = value.need or 0
        if need <= 0 then return 'unknown' end
        if have >= need then return 'good' end
        return 'zero'
    end
    if type(value) ~= 'number' then return 'unknown' end
    local negative = value < -0.0005
    if entry and entry.invert then negative = not negative end
    if value > -0.0005 and value < 0.0005 then return 'zero' end
    if negative then return 'bad' end
    return 'good'
end
