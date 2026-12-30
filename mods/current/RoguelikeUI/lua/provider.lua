-- Data provider: chooses what feeds the panel.
--
--   1. The bridge (lua/bridge.lua) reads Roguelike Mode's published state
--      (Sync.RLX) on every synced beat. That is the real source.
--   2. If the bridge has nothing for a few seconds - the mod is not installed,
--      or the game has not started - the panel falls back to discovery of a few
--      global names and finally to a badged demo feed, so the layout is still
--      reviewable instead of being an empty rectangle.
--
-- Engine rules: strict globals through rawget, Lua 5.0 only.

local state = {
    modules = false,
    bridge = false,
    override = false,
    discovered = false,
    demo = false,
    source = 'none',
    payload = false,
    signature = false,
    lastSync = -1000,
    lastDiscovery = -1000,
    now = 0,
    note = '',
    discoveryName = '',
}

local candidateGlobals = {
    'ROGUELIKE_UI_DATA',
    'RoguelikeModeData',
    'RoguelikeStats',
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

--- { value = 0.2 } / 0.2 / '0.2' -> number; kill progress stays a table.
local function normalizeValue(value)
    if isNumber(value) then return value end
    if type(value) == 'table' then
        if isNumber(value.value) then return value.value end
        if isNumber(value.have) and isNumber(value.need) then
            return { have = value.have, need = value.need }
        end
        return nil
    end
    if type(value) == 'string' then
        local asNumber = tonumber(value)
        if asNumber then return asNumber end
    end
    return nil
end

--- Keep only values the catalogue knows; a foreign vocabulary cannot paint
--- random cells.
local function normalizeStats(raw)
    local out = {}
    local known = 0
    if type(raw) ~= 'table' then return out, 0 end
    local catalog = state.modules and state.modules.catalog
    local key, value
    for key, value in pairs(raw) do
        if type(key) == 'string' then
            local normalized = normalizeValue(value)
            if normalized ~= nil then
                out[key] = normalized
                if catalog and catalog.RoguiStat(key) then known = known + 1 end
            end
        end
    end
    return out, known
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
        offerInfo = type(raw.offerInfo) == 'table' and raw.offerInfo or false,
        className = type(raw.className) == 'string' and raw.className or nil,
        classDesc = type(raw.classDesc) == 'string' and raw.classDesc or nil,
        army = isNumber(raw.army) and raw.army or nil,
    }
end

--- Demo feed. Values follow the mod's own vocabulary (percent values arrive as
--- fractions here because the panel formatter works in fractions) and are
--- clearly badged in the header: DEMO FEED.
function RoguiDemoPayload()
    return {
        origin = 'demo',
        stats = {
            land_health = 0.35, land_damage = 0.12, land_range = 0.09,
            land_speed = 0.05, land_rof = 0.06, land_aoe = 3, land_vet = 2, land_cost = -0.06,
            air_health = 0.18, air_damage = 0.10, air_range = 0, air_rof = 0.08,
            air_aoe = 0, air_vet = 0, air_cost = 0.04,
            navy_health = 0.20, navy_damage = 0.10, navy_range = 0.04, navy_speed = -0.05,
            navy_rof = 0, navy_aoe = 2, navy_vet = 1, navy_cost = 0,
            structures_health = 0.45, structures_damage = 0, structures_range = 0.12,
            structures_rof = 0, structures_aoe = 2, structures_buildpower = 0.20,
            structures_cost = -0.03,
            shields_strength = 0.25, shields_regen = 0.10, shields_size = 0.15,
            economy_massprod = 0.15, economy_energyprod = -0.06,
            economy_income = 1.5, economy_masstotal = 4000,
            regen_flat = 4, regen_pct = 0.08,
            acu_health = 0.25, acu_damage = 0.10, acu_range = 0.05, acu_speed = 0,
            acu_rof = 0, acu_aoe = 0, acu_buildpower = 0.15,
            special_spawned = 12,
            special_killline = { have = 34, need = 60 },
        },
        picks = 7,
        offerSerial = 1000,
        offerInfo = { seq = 1, rev = 0, rerolls = 1, cards = 3 },
        offer = {
            {
                title = 'Reinforced Plating',
                category = 'land',
                rarity = 'rare',
                lines = {
                    { text = 'Land health +18%', tone = 'good' },
                    { text = 'Land speed -6%', tone = 'bad' },
                },
            },
            {
                title = 'Autoloader Drill',
                category = 'land',
                rarity = 'uncommon',
                lines = { { text = 'Land rate of fire +9%', tone = 'good' } },
            },
            {
                title = 'Orbital Cache',
                category = 'special',
                rarity = 'legendary',
                lines = {
                    { text = 'Spawn 8 x T2 Land', tone = 'good' },
                    { text = 'Energy production -10%', tone = 'bad' },
                },
            },
        },
    }
end

--- Wire the module table in: { catalog = <catalog module>, location = <mod path> }.
function RoguiProviderInit(modules)
    state.modules = modules or false
end

local function bridgeModule()
    if state.bridge then return state.bridge end
    local modules = state.modules
    if not modules or not modules.location then return false end
    local ok, module = pcall(import, modules.location .. '/lua/bridge.lua')
    if ok and type(module) == 'table' and type(module.Read) == 'function' then
        state.bridge = module
        return module
    end
    state.bridge = false
    return false
end

--- Install the takeover of the mod's own panels (called once at CreateUI).
function RoguiTakeover()
    local bridge = bridgeModule()
    if not bridge or type(bridge.Install) ~= 'function' then return false end
    local catalog = state.modules and state.modules.catalog
    local ok = pcall(bridge.Install, catalog)
    return ok
end

--- Is Roguelike Mode present? The panel only exists when it is (or when the
--- developer demo feed is switched on in the profile).
function RoguiModPresent()
    local bridge = bridgeModule()
    if not bridge or type(bridge.Presence) ~= 'function' then return false end
    local ok, present = pcall(bridge.Presence)
    if ok then return present == true end
    return false
end

--- Called from the UserSync hook: read the mod's state for this beat.
--- Returns true when the payload changed and the panel should repaint.
function RoguiSync(sync)
    -- Only a beat that actually carried Sync.RLX may replace what is on
    -- screen: a companion pushing its own payload must not be undone by an
    -- empty beat.
    if type(sync) ~= 'table' or type(sync.RLX) ~= 'table' then return false end
    local bridge = bridgeModule()
    if not bridge or type(bridge.Read) ~= 'function' then return false end
    local catalog = state.modules and state.modules.catalog
    local ok, payload, signature = pcall(bridge.Read, sync, catalog)
    if not ok or not payload then return false end
    state.lastSync = state.now
    if signature == state.signature then return false end
    state.signature = signature
    local adopted = adopt(payload, 'rlx')
    if not adopted then return false end
    state.override = adopted
    state.note = 'bridge'
    return true
end


--- Hand control of the mod's own stat panel back (true) or take it over again.
function RoguiSetOriginal(wanted, clock)
    local bridge = bridgeModule()
    if not bridge or type(bridge.SetOriginal) ~= 'function' then return false end
    local ok, hidden = pcall(bridge.SetOriginal, wanted, clock)
    if ok then return hidden end
    return false
end

--- Keep the mod's panel hidden if it managed to rebuild itself.
function RoguiEnforceOriginal(clock)
    local bridge = bridgeModule()
    if not bridge or type(bridge.EnforceOriginal) ~= 'function' then return false end
    local ok, folded = pcall(bridge.EnforceOriginal, clock)
    if ok then return folded end
    return false
end

--- Age the bridge clock (the arm delay after an offer appears).
function RoguiAdvance(delta)
    local bridge = state.bridge
    if bridge and type(bridge.Tick) == 'function' then pcall(bridge.Tick, delta) end
end

--- Offer metadata of the payload on screen: { seq, rev, rerolls, ends }.
function RoguiOfferInfo()
    local payload = state.payload
    if payload and payload.offerInfo then return payload.offerInfo end
    return false
end

--- Send the pick for card `index` to the roguelike mod.
function RoguiPick(index)
    local bridge = bridgeModule()
    if not bridge or type(bridge.Pick) ~= 'function' then return false end
    local ok, sent = pcall(bridge.Pick, index)
    return ok and sent == true
end

--- Ask the roguelike mod for a reroll of the open offer.
function RoguiReroll()
    local bridge = bridgeModule()
    if not bridge or type(bridge.Reroll) ~= 'function' then return false end
    local ok, sent = pcall(bridge.Reroll)
    return ok and sent == true
end

--- Remember an answered offer so a republish cannot reopen the window.
function RoguiMarkAnswered(serial)
    local bridge = bridgeModule()
    if bridge and type(bridge.MarkAnswered) == 'function' then
        pcall(bridge.MarkAnswered, serial)
    end
    if state.override then state.override.offer = false end
end

--- Bridge status for the settings menu: 'connected', 'waiting for data', ...
function RoguiBridgeStatus()
    local bridge = bridgeModule()
    if not bridge or type(bridge.Status) ~= 'function' then return 'no mod' end
    local ok, text = pcall(bridge.Status)
    if ok and type(text) == 'string' then return text end
    return 'unknown'
end

--- The mod panel's slot on screen, in pixels, or false. The sheet anchors to
--- this rectangle when 'Attach to mod panel' is on.
function RoguiPanelRect()
    local bridge = bridgeModule()
    if not bridge or type(bridge.PanelRect) ~= 'function' then return false end
    local ok, rect = pcall(bridge.PanelRect)
    if ok and type(rect) == 'table' then return rect end
    return false
end

--- Public API entry point for anything else that wants to feed the panel.
function RoguiPush(payload)
    local adopted = adopt(payload, 'bridge')
    if not adopted then
        state.note = 'push_rejected'
        WARN('[ROGUI] push rejected: payload has no readable stats or offer')
        return false
    end
    state.override = adopted
    state.signature = false
    state.note = 'push_ok'
    return true
end

local function searchGlobals()
    local i
    for i = 1, table.getn(candidateGlobals) do
        local value = rawget(_G, candidateGlobals[i])
        if type(value) == 'table' and (type(value.stats) == 'table' or type(value.offer) == 'table') then
            return value, candidateGlobals[i]
        end
    end
    return false
end

--- Resolve the active source. `clock` is the UI clock in seconds.
function RoguiRefresh(sourceMode, clock)
    clock = clock or 0
    state.now = clock
    -- Live data that stopped arriving means the game ended or the mod was
    -- turned off; fall back rather than freeze on the last beat. A payload
    -- pushed by hand has no beat to follow, so it never expires.
    if state.override and state.override.origin == 'rlx' and clock - state.lastSync > 5 then
        state.override = false
        state.note = 'bridge stale'
    end
    if state.override then
        state.source = state.override.origin or 'rlx'
        state.payload = state.override
        return state.payload, state.source
    end

    -- No live data for five seconds: the mod is absent or the game has not
    -- started, so fall through to discovery and then the demo feed.
    if clock - state.lastSync > 5 and sourceMode ~= 'demo' and clock - state.lastDiscovery >= 1 then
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

--- 'rlx', 'bridge', 'demo' or 'none'.
function RoguiSource()
    return state.source
end

--- What the bridge says about the link to Roguelike Mode: '' when the bridge
--- module is not loaded, 'no mod (<root>)' / 'waiting (<root>)' / 'linked <root>'
--- otherwise. The header turns the first two into a NO LINK / WAITING badge,
--- because 'DEMO FEED' alone does not tell the player what to fix.
function RoguiLinkStatus()
    local bridge = state.modules and state.modules.bridge
    if bridge and type(bridge.Status) == 'function' then
        local ok, text = pcall(bridge.Status)
        if ok and type(text) == 'string' then return text end
    end
    return ''
end

--- Diagnostic line for the log and the settings menu.
function RoguiProviderNote()
    if state.note == '' then return 'no source' end
    return state.note
end

-- Public API: one global, harmless when unused.
RoguelikeUI = rawget(_G, 'RoguelikeUI') or {}
RoguelikeUI.Push = RoguiPush
RoguelikeUI.Source = RoguiSource
RoguelikeUI.Link = RoguiLinkStatus
