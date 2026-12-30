-- The bridge to Roguelike Mode (uid "roguelike-mode-v32", folder
-- /mods/roguelikemode). Written against the mod's own source, not against a
-- guess:
--
--   Sync.RLX.Stats[army]   pct[DOMAIN][STAT], cost[DOMAIN], bp[STAT],
--                          vet[DOMAIN], income, massTotal, spawned, picks,
--                          class, classDesc, classfx
--   Sync.RLX.Tick          nextIn, killHave[army], killNeed[army], killsOn, ...
--   Sync.RLX.Offers[army]  seq, rev, cards, ends, rerolls, rerollMode, twice
--   Sync.RLX.Picked[army]  the card just taken
--
-- where DOMAIN is LAND / AIR / NAVY / BASE / ACU / SHIELD / MASS / ENERGY /
-- HEALTHREGEN / COST and STAT is HEALTH / DAMAGE / RANGE / SPEED / ROF / AOE /
-- STRENGTH / REGEN / SIZE / PRODUCTION / BUILT / etc. Percent values arrive in
-- percent units (35 means +35 percent); this file converts them to fractions so
-- the panel formatter stays dumb.
--
-- The file does three jobs:
--   1. Read(sync, catalog) -> payload, signature   (data, cached between beats)
--   2. Install(catalog)                             (take over the mod's panels)
--   3. Pick(index) / Reroll()                       (send the choice back)
--
-- Everything is read-only towards the mod's files on disk. What it replaces are
-- the module *environments*, in memory only, and only until the player asks for
-- the original panel back.
--
-- Engine rules: strict globals through rawget, no sim API in the UI except
-- SimCallback, Lua 5.0 only (no '#', no '%', no goto, no string.match).

-- Where Roguelike Mode is mounted. The mod's own files import themselves from
-- /mods/roguelikemode/, so that path has to exist - but if the player's folder
-- has another name, FAF still knows the real mount point in __active_mods.
-- Guessing one path is how the first in-game build ended up with no data at all.
local RLX_FALLBACK = '/mods/roguelikemode/'
local RLX_UID_PATTERN = '^roguelike%-mode'
local rlxRoot = false

local state = {
    catalog = false,
    stats = false,       -- last Sync.RLX.Stats, all armies
    tick = false,
    offers = false,
    picked = false,
    current = false,     -- offer info of the payload currently on screen
    offerAt = 0,
    answered = false,    -- seq already answered
    sig = '',
    installed = false,
    wantsOriginal = false,
    originalRoot = false,
    originalHidden = false,
    lastFind = -100,
    failureLogged = false,
    clock = 0,
}

local CARD_CATEGORY = {
    Land = 'land',
    Air = 'air',
    Navy = 'navy',
    ACU = 'acu',
    Structures = 'structures',
    Economy = 'economy',
    ['Shields & Regen'] = 'shields',
}

local HEADER_TEXTS = {
    LAND = true, AIR = true, NAVY = true, STRUCTURES = true,
    SHIELDS = true, ECONOMY = true, REGENERATION = true, ACU = true, SPECIAL = true,
}

local function log(message)
    local logger = rawget(_G, 'LOG')
    if logger then logger('[ROGUI] ' .. message) end
end

local function warn(message)
    local warner = rawget(_G, 'WARN')
    if warner then warner('[ROGUI] ' .. message) end
end

-- Engine globals are looked up inside the pcall body on purpose: under strict
-- globals an unknown name throws on lookup, and only the body is protected.
local function focusArmy()
    local ok, army = pcall(function() return GetFocusArmy() end)
    if ok and type(army) == 'number' and army ~= -1 then return army end
    return false
end

local function isReplay()
    local ok, replay = pcall(function() return SessionIsReplay() end)
    if ok then return replay == true end
    return false
end

--- Mount points to try, best first: the real location from __active_mods, then
--- the path the mod uses for itself.
local function candidateRoots()
    local roots = {}
    if rlxRoot then table.insert(roots, rlxRoot) end
    local mods = rawget(_G, '__active_mods')
    if type(mods) == 'table' then
        local _, mod
        for _, mod in pairs(mods) do
            if type(mod) == 'table' and type(mod.uid) == 'string'
                and (string.find(mod.uid, RLX_UID_PATTERN) or string.find(mod.uid, 'roguelikemode'))
                and type(mod.location) == 'string' and mod.location ~= '' then
                table.insert(roots, mod.location)
            end
        end
    end
    table.insert(roots, RLX_FALLBACK)
    return roots
end

--- Import a module of the original mod, trying every mount point once.
local function hisModule(name)
    local roots = candidateRoots()
    local i
    for i = 1, table.getn(roots) do
        local root = roots[i]
        local ok, module = pcall(import, root .. name)
        if ok and type(module) == 'table' then
            if rlxRoot ~= root then
                rlxRoot = root
                log('roguelike mode is mounted at ' .. root)
            end
            return module
        end
    end
    return false
end

--- Percent value from the mod, converted to the fraction the formatter wants.
local function fraction(value)
    if type(value) ~= 'number' then return nil end
    return value / 100
end

local function readSource(entry, st, tick, army)
    local source = entry.source
    if not source then return nil end
    local kind = source.kind

    if kind == 'pct' or kind == 'aoe' or kind == 'bp' then
        if type(st) ~= 'table' then return nil end
        if kind == 'bp' then
            local block = st.bp
            local value = block and block[source.stat]
            if type(value) ~= 'number' then return 0 end
            return fraction(value)
        end
        local pct = st.pct
        local domainBlock = pct and pct[source.domain]
        local value = domainBlock and domainBlock[source.stat]
        if type(value) ~= 'number' then return 0 end
        if kind == 'aoe' then return value end
        return fraction(value)
    end

    if kind == 'vet' then
        if type(st) ~= 'table' then return nil end
        local value = st.vet and st.vet[source.domain]
        if type(value) ~= 'number' then return 0 end
        return math.floor(value)
    end

    if kind == 'cost' then
        if type(st) ~= 'table' then return nil end
        local value = st.cost and st.cost[source.domain]
        if type(value) ~= 'number' then return 0 end
        return fraction(value)
    end

    if kind == 'raw' then
        if type(st) ~= 'table' then return nil end
        local value = st[source.field]
        if type(value) ~= 'number' then return 0 end
        return value
    end

    if kind == 'tick' then
        if type(tick) ~= 'table' or tick.killsOn ~= 1 or not army then return false end
        local have = tick.killHave and tick.killHave[army]
        local need = tick.killNeed and tick.killNeed[army]
        if type(need) ~= 'number' or need <= 0 then return false end
        return { have = have or 0, need = need }
    end

    return nil
end

local function cardLines(card)
    local out = {}
    local detail = card.detail
    local negative = card.detailNeg
    if type(detail) ~= 'table' then return out end
    local i
    for i = 1, table.getn(detail) do
        local flag = type(negative) == 'table' and negative[i] or nil
        local tone = 'good'
        if flag == 1 then tone = 'bad' elseif flag == 2 then tone = 'note' end
        local text = detail[i]
        if type(text) == 'string' and text ~= '' then
            table.insert(out, { text = text, tone = tone })
        end
    end
    return out
end

local function offerCards(offer)
    local out = {}
    local cards = offer and offer.cards
    if type(cards) ~= 'table' then return false end
    local i
    for i = 1, table.getn(cards) do
        local card = cards[i]
        if type(card) == 'table' then
            local rarity = 'common'
            if type(card.rarity) == 'string' then rarity = string.lower(card.rarity) end
            table.insert(out, {
                id = card.id,
                title = card.name or '?',
                category = CARD_CATEGORY[card.category] or nil,
                categoryLabel = type(card.category) == 'string' and card.category or nil,
                rarity = rarity,
                wild = card.wild == 1 or card.rarity == 'WILD',
                desc = card.desc,
                lines = cardLines(card),
            })
        end
    end
    if table.getn(out) == 0 then return false end
    return out
end

--- Build the panel payload out of the last published state.
local function buildPayload()
    if not state.stats then return false end
    local catalog = state.catalog
    if not catalog then return false end
    local army = focusArmy()
    local st = army and state.stats[army] or false

    local values = {}
    local signature = {}
    local stats = catalog.RoguiStats()
    local i
    for i = 1, table.getn(stats) do
        local entry = stats[i]
        local value = readSource(entry, st, state.tick, army)
        if value ~= false and value ~= nil then
            values[entry.id] = value
            if type(value) == 'table' then
                signature[i] = 'k' .. tostring(value.have) .. '/' .. tostring(value.need)
            else
                signature[i] = 'v' .. tostring(value)
            end
        else
            signature[i] = '-'
        end
    end

    local offer = false
    local offerInfo = false
    local serial = nil
    if army and state.offers then
        local entry = state.offers[army]
        if type(entry) == 'table' and entry.seq ~= nil and entry.seq ~= state.answered then
            local cards = offerCards(entry)
            if cards then
                offer = cards
                serial = entry.seq * 1000 + (entry.rev or 0)
                offerInfo = {
                    seq = entry.seq,
                    rev = entry.rev or 0,
                    rerolls = entry.rerolls or 0,
                    ends = entry.ends,
                    twice = entry.twice or 0,
                    cards = table.getn(cards),
                }
            end
        end
    end

    local picks = st and st.picks or nil
    local payload = {
        origin = 'rlx',
        stats = values,
        picks = type(picks) == 'number' and picks or nil,
        offer = offer,
        offerSerial = serial,
        offerInfo = offerInfo,
        className = st and st.class or nil,
        classDesc = st and st.classDesc or nil,
        army = army or nil,
    }

    table.insert(signature, 'p' .. tostring(picks))
    table.insert(signature, 'o' .. tostring(serial))
    table.insert(signature, 'c' .. tostring(payload.className))
    table.insert(signature, 'a' .. tostring(army))
    return payload, table.concat(signature, '|')
end

-- ------------------------------------------------------------------ public

--- Read the mod's published state. Returns payload, signature; either may be
--- false when the mod is not installed or has published nothing yet.
function Read(sync, catalog)
    if catalog then state.catalog = catalog end
    if type(sync) == 'table' then
        local rlx = sync.RLX
        if type(rlx) == 'table' then
            if type(rlx.Stats) == 'table' then state.stats = rlx.Stats end
            if type(rlx.Tick) == 'table' then state.tick = rlx.Tick end
            if type(rlx.Offers) == 'table' then state.offers = rlx.Offers end
            if type(rlx.Picked) == 'table' then state.picked = rlx.Picked end
        end
    end
    if not state.stats then return false, false end
    local payload, signature = buildPayload()
    if not payload then return false, false end
    if payload.offerInfo and payload.offerInfo.seq ~= state.currentSeq then
        state.currentSeq = payload.offerInfo.seq
        state.current = payload.offerInfo
        state.offerAt = state.clock
    end
    state.sig = signature
    return payload, signature
end

--- Remember that the player answered an offer, so a heartbeat republish that
--- still carries the open offer does not bring the window back.
function MarkAnswered(serial)
    if type(serial) ~= 'number' then return end
    local seq = math.floor(serial / 1000)
    state.answered = seq
    state.currentSeq = nil
    state.current = false
end

--- Send the pick to the sim through the mod's own callback.
function Pick(index)
    local offer = state.current
    local army = focusArmy()
    if not offer or not army then return false end
    if isReplay() then return false end
    -- The mod arms its own window after a short delay so a click aimed at the
    -- map cannot land on a card that just appeared. Same idea here.
    if state.clock - (state.offerAt or 0) < 0.4 then return false end
    local ok = pcall(function()
        SimCallback({ Func = 'RLX_Pick', Args = {
            army = army,
            seq = offer.seq,
            choice = index,
            twice = 0,
        } })
    end)
    if ok then
        state.answered = offer.seq
        state.current = false
        state.currentSeq = nil
        log('pick seq=' .. tostring(offer.seq) .. ' choice=' .. tostring(index))
    else
        warn('pick failed for seq ' .. tostring(offer.seq))
    end
    return ok
end

--- Ask for a reroll of the open offer, if the lobby allows rerolls.
function Reroll()
    local offer = state.current
    local army = focusArmy()
    if not offer or not army then return false end
    if isReplay() then return false end
    if state.clock - (state.offerAt or 0) < 0.4 then return false end
    local ok = pcall(function()
        SimCallback({ Func = 'RLX_Reroll', Args = { army = army, seq = offer.seq } })
    end)
    if not ok then warn('reroll failed for seq ' .. tostring(offer.seq)) end
    return ok
end

--- Offer currently on screen (for the UI: rerolls, deadline).
function CurrentOffer()
    return state.current
end

--- Called by the panel's frame tick, only to age the arm delay.
function Tick(delta)
    state.clock = state.clock + (delta or 0)
end

-- ------------------------------------------------------------- takeover

--- A destroyed MAUI control throws on any method call.
local function isAlive(control)
    if not control then return false end
    local ok = pcall(function() return control.Left() end)
    return ok
end

local function parentOf(control)
    local ok, parent = pcall(function() return control:GetParent() end)
    if ok then return parent end
    return nil
end

local function textOf(control)
    if type(control.GetText) ~= 'function' then return nil end
    local ok, text = pcall(control.GetText, control)
    if ok and type(text) == 'string' then return text end
    return nil
end

--- The mod's own stat panel is a Bitmap on the root frame. It has no exported
--- handle, so it is recognised by its section headers ('- LAND', '+ NAVY', ...)
--- and the search walks up from the header text to the control that hangs off
--- the root frame. Our own panel never draws those strings, so this cannot
--- match itself.
local function findOriginalPanel()
    local ok, frame = pcall(function() return GetFrame(0) end)
    if not ok then return false end
    local found = false
    pcall(function()
        frame:ApplyFunction(function(control)
            if found then return end
            local text = textOf(control)
            if text then
                local label = text
                local first = string.sub(label, 1, 2)
                if first == '- ' or first == '+ ' then
                    label = string.sub(label, 3)
                end
                if HEADER_TEXTS[label] then
                    local node = control
                    local parent = parentOf(node)
                    local depth = 0
                    while parent ~= nil and parent ~= frame and depth < 12 do
                        node = parent
                        parent = parentOf(node)
                        depth = depth + 1
                    end
                    if parent == frame then found = node end
                end
            end
        end)
    end)
    return found
end

local function setTreeHidden(root, hidden)
    if not root then return end
    pcall(function()
        root:ApplyFunction(function(control)
            if hidden then
                control:Hide()
            else
                control:Show()
            end
        end)
    end)
end

local function originalModules()
    return {
        stat = hisModule('modules/ui/stat_panel.lua'),
        offer = hisModule('modules/ui/offer_panel.lua'),
    }
end

local statOriginal = { init = false, onStats = false, onTick = false }
local offerOriginal = { onOffers = false }

--- Hide the mod's own state panel (unless the player asked to keep it) and
--- remember where it sits, so the sheet can take exactly that slot.
local function takeSlot()
    if state.wantsOriginal then
        local root = state.originalRoot
        if root then setTreeHidden(root, false) end
        return
    end
    local root = state.originalRoot
    if not root or not isAlive(root) then
        root = findOriginalPanel()
        if not root then return end
        state.originalRoot = root
        if not state.slotLogged then
            state.slotLogged = true
            log('mod panel found: the sheet will take its place')
        end
    end
    setTreeHidden(root, true)
    local ok, left = pcall(function() return root.Left() end)
    if not ok then return end
    local okT, top = pcall(function() return root.Top() end)
    local okR, right = pcall(function() return root.Right() end)
    local okB, bottom = pcall(function() return root.Bottom() end)
    if okT and okR and okB then
        state.rect = { left = left, top = top, right = right, bottom = bottom }
    end
end

--- The slot of the mod's panel, taken from the mod's own placement record.
---
--- The mod saves {x, y, w, h, f} in the profile under 'RoguelikeStatPanel'
--- (stat_panel.lua: SavePlacement). That is the only way to know where its panel
--- sits without building it: MAUI gives no reliable way to walk the tree, so
--- hiding a panel we built ourselves is a guess - and that guess failing is
--- exactly how the player ended up with two panels on screen.
---
--- Saved values are raw pixels. With no record the mod would use its defaults,
--- which are pre-scale units: AtLeftTopIn(root, 18, 132), 252x430.
local PREF_FIELD = 'RoguelikeStatPanel'
local DEFAULT_SLOT = { x = 18, y = 132, w = 252, h = 430 }

local function defaultSlot()
    return { design = true, left = DEFAULT_SLOT.x, top = DEFAULT_SLOT.y,
        width = DEFAULT_SLOT.w, height = DEFAULT_SLOT.h }
end

local function slotFromPrefs()
    local prefs = rawget(_G, 'Prefs')
    if type(prefs) ~= 'table' or type(prefs.GetFromCurrentProfile) ~= 'function' then
        return defaultSlot()
    end
    local ok, saved = pcall(function() return prefs.GetFromCurrentProfile(PREF_FIELD) end)
    if not ok or type(saved) ~= 'table' then return defaultSlot() end
    local x, y, w, h = saved.x, saved.y, saved.w, saved.h
    if type(x) ~= 'number' or type(y) ~= 'number' then return defaultSlot() end
    if type(w) ~= 'number' or w < 200 then w = DEFAULT_SLOT.w end
    if type(h) ~= 'number' or h < 60 then h = DEFAULT_SLOT.h end
    return { design = false, left = x, top = y, width = w, height = h }
end

--- Where the mod's panel sits: the live rectangle if we ever saw it, otherwise
--- the slot its own placement record describes. `design = true` means the
--- numbers are pre-scale units and the UI has to scale them.
function PanelRect()
    if state.rect then
        return { design = false, left = state.rect.left, top = state.rect.top,
            width = state.rect.right - state.rect.left,
            height = state.rect.bottom - state.rect.top }
    end
    -- Re-read every time: the player can drag the mod's panel, and its record
    -- is a plain table lookup, not a cost.
    local slot = slotFromPrefs()
    if slot and not state.slotLogged then
        state.slotLogged = true
        log('mod panel slot from its placement record: '
            .. tostring(slot.left) .. ',' .. tostring(slot.top)
            .. ' ' .. tostring(slot.width) .. 'x' .. tostring(slot.height)
            .. (slot.design and ' (defaults)' or ' (saved)'))
    end
    return slot
end

--- Is Roguelike Mode actually mounted and enabled?
--- Read from the same discovery path the takeover uses (its modules are only
--- importable when the mod is active), so "present" means "we can really read
--- its state", not "some mod with a similar name is selected".
function Presence()
    local modules = originalModules()
    return type(modules.stat) == 'table'
end

--- Replace the mod's panel builders with capture-only stubs. Nothing is written
--- to disk; these are the module environments FAF already loaded.
function Install(catalog)
    if catalog then state.catalog = catalog end
    if state.installed then state.installCatalog = catalog or state.installCatalog; return true end
    local modules = originalModules()
    if not modules.stat then
        if not state.failureLogged then
            state.failureLogged = true
            local roots = candidateRoots()
            local list = {}
            local i
            for i = 1, table.getn(roots) do list[i] = roots[i] end
            log('roguelikemode not found: the panel stays dormant. Tried: '
                .. table.concat(list, ', '))
        end
        return false
    end

    local stat = modules.stat
    -- The mod keeps building its own panel: that is where the anchor, the size
    -- and the show/hide life of the sheet come from. We wrap its handlers, let
    -- them run, then tuck the panel's tree away and remember its rectangle.
    if type(stat.OnStats) == 'function' then
        statOriginal.onStats = stat.OnStats
        stat.OnStats = function(stats)
            if type(stats) == 'table' then state.stats = stats end
            -- The mod's own panel is only built when the player asked for it.
            -- Otherwise it is never created, so there is nothing to hide - and
            -- nothing that can fail to hide, leaving two panels on screen.
            if state.wantsOriginal and statOriginal.onStats then pcall(statOriginal.onStats, stats) end
        end
    end
    if type(stat.OnTick) == 'function' then
        statOriginal.onTick = stat.OnTick
        stat.OnTick = function(tick)
            if type(tick) == 'table' then
                state.tick = tick
                -- The mod's own card window draws the pick countdown from this
                -- one field, and those cards are still the mod's while
                -- ownCards is off. Without the forward the timer on them freezes,
                -- because the original OnTick only runs when the panel is shown.
                local offer = hisModule('modules/ui/offer_panel.lua')
                if offer and type(offer.SetPickSeconds) == 'function' and tick.pickSecs ~= nil then
                    pcall(offer.SetPickSeconds, tick.pickSecs)
                end
            end
            if state.wantsOriginal and statOriginal.onTick then pcall(statOriginal.onTick, tick) end
        end
    end
    if type(stat.Init) == 'function' then
        statOriginal.init = stat.Init
        stat.Init = function()
            if state.wantsOriginal and statOriginal.init then pcall(statOriginal.init) end
        end
    end

    -- Cards: not wrapped, not read, not touched. Wrapping OnOffers was a way to
    -- show the redesign's own window; the cost was that the mod's offer flow went
    -- through our pcall, and a wrapped handler that quietly failed leaves the
    -- player with no cards at all - which is exactly what happened. The offers
    -- reach us through Sync.RLX anyway (bridge.RoguiSync), so there is nothing to
    -- gain here and a whole feature to lose.

    state.installed = true
    log('bridge installed (the sheet takes the mod panel\'s slot, cards untouched)')
    return true
end

--- Hide or restore the mod's own stat panel. `true` hands control back to the
--- mod: its Init/OnStats run again from that moment.
function SetOriginal(wanted, clock)
    state.wantsOriginal = wanted == true
    state.clock = clock or state.clock
    if state.wantsOriginal then
        if state.originalRoot then
            setTreeHidden(state.originalRoot, false)
        end
        if statOriginal.init then pcall(statOriginal.init) end
        if state.stats and statOriginal.onStats then pcall(statOriginal.onStats, state.stats) end
        if state.tick and statOriginal.onTick then pcall(statOriginal.onTick, state.tick) end
        state.originalHidden = false
        log('original panel restored')
    else
        local root = state.originalRoot or findOriginalPanel()
        state.originalRoot = root
        setTreeHidden(root, true)
        state.originalHidden = root ~= false
        if root then log('original panel hidden') end
    end
    return state.originalHidden
end

--- Called from the panel tick: keeps the original panel hidden if the mod
--- rebuilt it (its OnStats is stubbed, but a late Init can still slip through).
function EnforceOriginal(clock)
    state.clock = clock or state.clock
    if state.wantsOriginal then
        takeSlot()
        return false
    end
    -- Missing rect: look more often, the mod builds its panel on the first
    -- stats beat. With a rect in hand, a cheap re-hide twice a second is enough.
    local interval = 0.5
    if state.rect then interval = 2 end
    if clock - state.lastFind < interval then return false end
    state.lastFind = clock
    local before = state.rect
    takeSlot()
    return state.rect ~= before
end

--- Diagnostic line for the settings menu.
function Status()
    local where = rlxRoot or RLX_FALLBACK
    if not state.installed then return 'no mod (' .. where .. ')' end
    if state.stats then return 'linked ' .. where end
    return 'waiting (' .. where .. ')'
end
