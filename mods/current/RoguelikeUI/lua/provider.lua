-- Data provider: the one place where the redesign touches somebody else's mod.
--
-- The roguelike mod is a sim mod; its stats and card offers reach the UI
-- through its own private channel. Its source is not public, so this mod does
-- not pretend to know it. Instead it offers three sources, in priority order:
--
--   1. `RoguelikeUI.Push(payload)` - a public entry point. One call from the
--      roguelike mod's UI (or from a small bridge) feeds the whole redesign.
--      Payload shape: docs/INTEGRATION.md.
--   2. Automatic discovery: a few global names and the `Sync` table are
--      checked for something that looks like the payload. Discovery is
--      conservative and never guesses.
--   3. Demo feed: a deterministic, clearly badged sample so the panel is
--      reviewable before the bridge exists.
--
-- Engine rules: strict globals (rawget only), the UI environment has no sim
-- API, Lua 5.0 only (no '#', no '%', no goto, no string.match).

local state = {
    modules = false,
    override = false,
    discovered = false,
    source = 'none',
    payload = false,
    lastDiscovery = -1000,
    note = '',
    discoveryName = '',
}

local candidateGlobals = {
    'ROGUELIKE_UI_DATA',
    'ROGUELIKE_DATA',
    'RoguelikeModeData',
    'ROGUELIKE_STATS',
    'RoguelikeStats',
    'roguelikeStats',
}

local function isNumber(value)
    return type(value) == 'number'
end

local function countKeys(tbl)
    local count = 0
    local key
    for key in pairs(tbl) do count = count + 1 end
    return count
end

--- Reduce { value = 0.2 } / 0.2 / "0.2" to a number, or nil.
local function normalizeNumber(value)
    if isNumber(value) then return value end
    if type(value) == 'table' and isNumber(value.value) then return value.value end
    if type(value) == 'string' then
        local asNumber = tonumber(value)
        if asNumber then return asNumber end
    end
    return nil
end

--- Copy a raw stats table into catalogue keys, counting how many the catalogue
--- recognises. A foreign vocabulary cannot paint random cells.
local function normalizeStats(raw)
    local out = {}
    local known = 0
    if type(raw) ~= 'table' then return out, 0 end
    local catalog = state.modules and state.modules.catalog
    local key, value
    for key, value in pairs(raw) do
        if type(key) == 'string' then
            local number = normalizeNumber(value)
            if number then
                out[key] = number
                if catalog and catalog.RoguiStat(key) then known = known + 1 end
            end
        end
    end
    return out, known
end

--- Does this table plausibly hold a payload?
local function looksLikePayload(candidate)
    if type(candidate) ~= 'table' then return false end
    if type(candidate.stats) ~= 'table' and type(candidate.offer) ~= 'table'
        and type(candidate.cards) ~= 'table' then
        return false
    end
    if type(candidate.stats) == 'table' then
        local stats, known = normalizeStats(candidate.stats)
        if countKeys(stats) > 0 and (known > 0 or countKeys(stats) >= 3) then return true end
    end
    return type(candidate.offer) == 'table' or type(candidate.cards) == 'table'
end

local function normalizeOffer(raw)
    if type(raw) ~= 'table' then return false end
    local list = raw
    if type(raw.cards) == 'table' then list = raw.cards end
    local out = {}
    local i
    for i = 1, table.getn(list) do
        local card = list[i]
        if type(card) == 'table' then
            out[table.getn(out) + 1] = card
        end
    end
    if table.getn(out) == 0 then return false end
    return out
end

--- Turn an external table into the internal payload shape.
local function adopt(raw, origin)
    if type(raw) ~= 'table' then return false end
    local stats = normalizeStats(raw.stats)
    local offer = normalizeOffer(raw.offer)
    if not offer then offer = normalizeOffer(raw.cards) end
    if countKeys(stats) == 0 and not offer then return false end
    return {
        origin = origin,
        stats = stats,
        picks = isNumber(raw.picks) and raw.picks or nil,
        picksTotal = isNumber(raw.picksTotal) and raw.picksTotal or nil,
        offer = offer or false,
        offerSerial = isNumber(raw.offerSerial) and raw.offerSerial or nil,
        title = type(raw.title) == 'string' and raw.title or nil,
        absolute = raw.absolute,
    }
end

--- Demo feed. Values follow the published v19 semantics: a card's buff always
--- beats its nerf, and rate of fire / range are the expensive stats, so they
--- carry the smaller percentages.
function RoguiDemoPayload()
    return {
        origin = 'demo',
        stats = {
            land_health = 0.35,
            land_damage = 0.12,
            land_rof = 0.06,
            land_range = 0.09,
            land_projspeed = 0.15,
            land_splash = 0.0,
            land_speed = 0.05,
            navy_health = 0.20,
            navy_damage = 0.10,
            navy_rof = 0.0,
            navy_range = 0.04,
            navy_projspeed = 0.0,
            navy_splash = 0.07,
            navy_speed = -0.05,
            air_health = 0.18,
            air_damage = 0.0,
            air_rof = 0.08,
            air_range = 0.0,
            air_projspeed = 0.22,
            air_splash = 0.0,
            air_speed = -0.04,
            structures_health = 0.45,
            structures_damage = 0.0,
            structures_rof = 0.0,
            structures_range = 0.12,
            structures_splash = 0.0,
            structures_buildpower = 0.20,
            drops_dropsize = 3,
            drops_dropinterval = 45,
            economy_mass = 0.15,
            economy_energy = -0.06,
            economy_buildpower = 0.20,
            special_regen = 0.08,
            special_shield = 0.10,
            acu_health = 0.25,
            acu_damage = 0.10,
            acu_rof = 0.0,
            acu_range = 0.05,
            acu_regen = 0.0,
            acu_buildpower = 0.15,
        },
        picks = 7,
        offerSerial = 1,
        offer = {
            {
                title = { us = 'Reinforced Plating', ru = 'Усиленные плиты' },
                category = 'land',
                rarity = 'rare',
                lines = {
                    { text = { us = '+18% land health', ru = '+18% прочности земли' }, tone = 'good' },
                    { text = { us = '-6% land speed', ru = '-6% скорости земли' }, tone = 'bad' },
                },
            },
            {
                title = { us = 'Autoloader Drill', ru = 'Учения заряжающих' },
                category = 'land',
                rarity = 'uncommon',
                lines = {
                    { text = { us = '+9% land rate of fire', ru = '+9% скорострельности земли' }, tone = 'good' },
                },
            },
            {
                title = { us = 'Orbital Cache', ru = 'Орбитальный склад' },
                category = 'drops',
                rarity = 'legendary',
                lines = {
                    { text = { us = '+2 units per drop', ru = '+2 юнита за дроп' }, tone = 'good' },
                    { text = { us = '-10% energy income', ru = '-10% прихода энергии' }, tone = 'bad' },
                },
            },
        },
    }
end

--- Wire the module table in: { catalog = <catalog module> }. Called by ui.lua
--- before the first refresh; nothing here touches the catalogue before that.
function RoguiProviderInit(modules)
    state.modules = modules or false
end

--- Public API entry point for a bridge or for the roguelike mod itself.
function RoguiPush(payload)
    local adopted = adopt(payload, 'bridge')
    if not adopted then
        state.note = 'push_rejected'
        WARN('[ROGUI] push rejected: payload has no readable stats or offer')
        return false
    end
    state.override = adopted
    state.note = 'push_ok'
    return true
end

--- Optional hand-written bridge (lua/bridge.lua). It is loaded lazily, once,
--- and a missing or broken bridge simply means "no data from there".
local function bridgeRead()
    local modules = state.modules
    if not modules or not modules.location then return false end
    if state.bridge == nil then
        local ok, module = pcall(import, modules.location .. '/lua/bridge.lua')
        if ok and type(module) == 'table' and type(module.Read) == 'function' then
            state.bridge = module
        else
            state.bridge = false
        end
    end
    if not state.bridge then return false end
    local ok, result = pcall(state.bridge.Read, rawget(_G, 'Sync'))
    if not ok then
        state.note = 'bridge_read_failed'
        return false
    end
    return result
end

local function searchGlobals()
    local bridged = bridgeRead()
    if bridged and type(bridged) == 'table' then
        return bridged, 'bridge.lua'
    end
    local i
    for i = 1, table.getn(candidateGlobals) do
        local value = rawget(_G, candidateGlobals[i])
        local ok, plausible = pcall(looksLikePayload, value)
        if ok and plausible then
            return value, candidateGlobals[i]
        end
    end
    local sync = rawget(_G, 'Sync')
    if type(sync) == 'table' then
        local key, value
        for key, value in pairs(sync) do
            if type(key) == 'string' and type(value) == 'table' then
                local ok, plausible = pcall(looksLikePayload, value)
                if ok and plausible then
                    return value, 'Sync.' .. key
                end
            end
        end
    end
    return false
end

--- Resolve the active source. `sourceMode` is 'auto' | 'bridge' | 'demo';
--- discovery walks tables, so it runs at most once per second (`clock` is the
--- UI clock in seconds).
function RoguiRefresh(sourceMode, clock)
    clock = clock or 0
    if state.override then
        state.source = 'bridge'
        state.payload = state.override
        return state.payload, 'bridge'
    end
    if sourceMode ~= 'demo' and clock - state.lastDiscovery >= 1 then
        state.lastDiscovery = clock
        local found, name = searchGlobals()
        if found then
            local adopted = adopt(found, name)
            if adopted then
                state.discovered = adopted
                state.discoveryName = name
                state.note = 'found ' .. tostring(name)
            end
        end
    end
    if state.discovered and sourceMode ~= 'demo' then
        state.source = 'bridge'
        state.payload = state.discovered
        return state.payload, 'bridge'
    end
    if sourceMode == 'auto' or sourceMode == 'demo' then
        -- One cached table: a fresh demo table every tick would make the panel
        -- redraw four times a second for no reason.
        if not state.demo then state.demo = RoguiDemoPayload() end
        state.source = 'demo'
        state.payload = state.demo
        return state.payload, 'demo'
    end
    state.source = 'none'
    state.payload = false
    return false, 'none'
end

--- Current payload (false when there is nothing to draw).
function RoguiPayload()
    return state.payload
end

--- 'bridge', 'demo' or 'none'.
function RoguiSource()
    return state.source
end

--- Diagnostic line for the log and for the settings menu.
function RoguiProviderNote()
    if state.note == '' then return 'no source' end
    return state.note
end

-- Public API: one global, harmless when unused.
RoguelikeUI = rawget(_G, 'RoguelikeUI') or {}
RoguelikeUI.Push = RoguiPush
RoguelikeUI.Source = RoguiSource
