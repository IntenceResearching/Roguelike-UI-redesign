-- Data provider: the one and only source of the numbers on the sheet.
--
-- There is exactly one path here: the bridge (lua/bridge.lua) reads what
-- Roguelike Mode publishes in Sync.RLX on every synced beat, and the panel
-- draws that. Nothing is invented, nothing is guessed from globals, nothing can
-- be pushed in from the outside - if the mod is not there, the panel is not
-- there either (ui.lua checks that before it builds anything).
--
-- Engine rules: strict globals through rawget, Lua 5.0 only.

local state = {
    modules = false,
    bridge = false,
    source = 'none',
    payload = false,
    signature = false,
    lastSync = -1000,
    now = 0,
    note = '',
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

--- Turn the mod's table into the payload shape the panel draws.
local function adopt(raw)
    if type(raw) ~= 'table' then return false end
    local stats = normalizeStats(raw.stats)
    local offer = normalizeOffer(raw.offer)
    if not offer then offer = normalizeOffer(raw.cards) end
    if countKeys(stats) == 0 and not offer then return false end
    return {
        origin = 'rlx',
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

--- Wired once from the panel's Create.
function RoguiProviderInit(modules)
    state.modules = modules or state.modules
end

function RoguiProviderModules()
    return state.modules
end

function RoguiProviderBridge()
    return bridgeModule()
end

--- Replace the mod's own panel builders with capture-only stubs, in memory.
function RoguiTakeover()
    local bridge = bridgeModule()
    if not bridge or type(bridge.Install) ~= 'function' then return false end
    local catalog = state.modules and state.modules.catalog
    local ok = pcall(bridge.Install, catalog)
    return ok
end

--- Is Roguelike Mode mounted and enabled? Everything the sheet draws comes from
--- it, so this decides whether the sheet exists at all.
function RoguiModPresent()
    local bridge = bridgeModule()
    if not bridge or type(bridge.Presence) ~= 'function' then return false end
    local ok, present = pcall(bridge.Presence)
    if ok then return present == true end
    return false
end

--- Called from the UserSync hook: read the mod's state for this beat.
--- Returns true when the payload changed and the panel should repaint.
function RoguiSync(sync, clock)
    if type(sync) ~= 'table' or type(sync.RLX) ~= 'table' then return false end
    local bridge = bridgeModule()
    if not bridge or type(bridge.Read) ~= 'function' then return false end
    local catalog = state.modules and state.modules.catalog
    local ok, payload, signature = pcall(bridge.Read, sync, catalog)
    if not ok or not payload then return false end
    -- The beat is stamped with the caller's clock: the panel's own timer runs
    -- later in the same frame and would otherwise see a five-second-old beat.
    state.lastSync = clock or state.now
    state.now = state.lastSync
    state.note = 'rlx'
    if signature == state.signature then return false end
    state.signature = signature
    local adopted = adopt(payload)
    if not adopted then return false end
    state.payload = adopted
    state.source = 'rlx'
    return true
end

--- Age the provider clock and drop a payload that stopped arriving: the mod was
--- turned off or the game ended, and stale numbers are worse than none.
function RoguiRefresh(clock)
    clock = clock or state.now
    state.now = clock
    if state.payload and clock - state.lastSync > 5 then
        state.payload = false
        state.source = 'none'
        state.signature = false
        state.note = 'stale'
    end
    return state.payload, state.source
end

--- Current payload (false when there is nothing to draw).
function RoguiPayload()
    return state.payload
end

--- 'rlx' while the mod is publishing, 'none' otherwise. There is no third
--- source: this mod has no data of its own.
function RoguiSource()
    return state.source
end

--- What the bridge says about the link: '' when the bridge module is not
--- loaded, 'no mod (<root>)' / 'waiting (<root>)' / 'linked <root>' otherwise.
function RoguiLinkStatus()
    local bridge = state.modules and state.modules.bridge
    if bridge and type(bridge.Status) == 'function' then
        local ok, text = pcall(bridge.Status)
        if ok and type(text) == 'string' then return text end
    end
    if state.bridge and type(state.bridge.Status) == 'function' then
        local ok, text = pcall(state.bridge.Status)
        if ok and type(text) == 'string' then return text end
    end
    return ''
end

--- Diagnostic line for the log.
function RoguiProviderNote()
    if state.note == '' then return 'no source' end
    return state.note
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
    local bridge = bridgeModule()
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
    if state.payload then state.payload.offer = false end
end

--- Bridge status for the settings menu: 'linked <root>', 'waiting <root>', ...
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
