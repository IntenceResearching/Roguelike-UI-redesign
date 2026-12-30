-- =====================================================================
-- Roguelike Mode - offer panel (UI side).
--
-- Shows the cards and sends the pick back to the sim. Driven by
-- Sync.RLX.Offers / Sync.RLX.Picked through UserSync. Observers never see it.
--
-- Clean style: a rounded dark plate, a header with the timer and its bar, and
-- one card per option. Every card is built the same way whatever it holds
-- (stat cards, unit drops, mass, income, veterancy, build power, the face
-- down Wildcard): a rarity pill and a category pill, the name, then one row
-- per line of the card with the label on the left and the number on the
-- right. Hovering a card lights it up; clicking anywhere on it takes it.
-- Shapes and colours come from modules/ui/kit.lua and textures/ui.
--
-- FA Lua constraints respected: no %, no #, no goto, no closure capture of
-- for-loop variables, math.random on the UI (never Random()).
-- =====================================================================

local UIUtil        = import('/lua/ui/uiutil.lua')
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap        = import('/lua/maui/bitmap.lua').Bitmap
local Dragger       = import('/lua/maui/dragger.lua').Dragger

local CONFIG = import('/mods/roguelikemode/data/config.lua').CONFIG
local K      = import('/mods/roguelikemode/modules/ui/kit.lua')
local P      = K.P
local COL    = K.COL

-- Layout constants (logical pixels, scaled through P)
local L = {
    GAP     = 18,     -- between cards
    PAD     = 20,     -- plate edge to cards
    HEAD_H  = 56,     -- header
    BAR_H   = 3,      -- timer bar
    BAR_GAP = 18,     -- timer bar to cards
    BOTTOM  = 22,     -- cards to plate bottom
    ROW_H   = 20,     -- one label / value row
    WRAP_H  = 17,     -- each extra line of a wrapped label
    MIN_H   = 190,    -- shortest a card is ever drawn
}

-- Width of each card by how many there are, so six still fit on screen.
local function CardWidth(n)
    if n <= 3 then return 268 end
    if n == 4 then return 230 end
    if n == 5 then return 200 end
    return 180
end

-- The category pill's icon, by the label the sim sends.
local CAT_ICON = {
    ['Land'] = 'cat_land', ['Air'] = 'cat_air', ['Navy'] = 'cat_navy',
    ['ACU'] = 'cat_acu', ['Structures'] = 'cat_structures',
    ['Economy'] = 'cat_economy', ['Shields & Regen'] = 'cat_shield',
    ['None'] = 'cat_none', ['?'] = 'cat_wild',
}

-- Live state
local S = {
    controls  = {},     -- everything to destroy on close
    seq       = nil,    -- sequence number of the offer on screen
    rev       = 0,      -- bumped by the sim when a Curator rewrites the cards
    token     = 0,      -- generation token for threads
    pickSecs  = 30,
    answered  = nil,    -- seq of the offer we last sent a pick for
    posX      = nil,    -- where the player last dragged the window
    posY      = nil,
    armed     = false,  -- clicks ignored until the guard window has passed
    endsAt    = 0,      -- the SIM's deadline in game seconds, published with the offer
    cdText    = nil,
    barTrack  = nil,
    barFill   = nil,
    banner    = nil,
    bannerTok = 0,
    offer     = nil,    -- the offer on screen, so a change of size or look can rebuild it
    classic   = false,  -- which look is on screen
}

-- Picks the new or the classic look; defined once both exist, further down.
local Show

-- ---------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------

local function Track(c)
    table.insert(S.controls, c)
    return c
end

local function DestroyAll()
    for i = 1, table.getn(S.controls) do
        local c = S.controls[i]
        if c ~= nil and not IsDestroyed(c) then
            pcall(function() c:Destroy() end)
        end
    end
    S.controls = {}
    S.cdText = nil
    S.barTrack = nil
    S.barFill = nil
end

local function RarityInfo(name)
    local r = CONFIG.Rarity[name or 'COMMON']
    if r == nil then r = CONFIG.Rarity.COMMON end
    return r
end

-- shadow: the same drop shadow the classic look puts under its card text,
-- which is a large part of why that text reads as solid white.
local function Text(parent, str, size, font, color, depth, shadow)
    local t = Track(UIUtil.CreateText(parent, str, K.FontSize(size), font, shadow and true or false))
    t:SetColor(color)
    t:DisableHitTest()
    LayoutHelpers.LayoutFor(t):Over(parent, depth)
    return t
end

local function Trim(s)
    local a = string.gsub(s or '', '^%s+', '')
    local b = string.gsub(a, '%s+$', '')
    return b
end

-- Splits one line of card text into a label and a number.
--
-- The sim sends finished sentences ("Land damage +16%", "Units cost 4% less
-- resources", "8 x Pillar  (T2)"). They follow a handful of fixed shapes,
-- listed by running every card through DetailLines, so they can be taken
-- apart here rather than changing what the sim publishes. Anything that does
-- not match one of the shapes is drawn as a full width line, so a new kind of
-- card can never vanish, it just loses the two column layout.
--
-- flag is the sim's own marker: 1 a downside, 2 a line about the class.
local function ParseLine(text, flag)
    text = text or ''
    if flag == 2 then return { kind = 'note', text = text } end
    local bad = (flag == 1)

    local _, _, who, amt, dir = string.find(text, '^(%a+) cost ([%d%.]+)%% (%a+) resources$')
    if who ~= nil then
        local label = 'Unit cost'
        if who == 'Buildings' then label = 'Building cost' end
        local sign = '-'
        if dir == 'more' then sign = '+' end
        return { kind = 'row', label = label, value = sign .. amt .. '%', good = not bad }
    end

    local _, _, cnt, unit, tier = string.find(text, '^(%d+) x (.-)%s+%(T(%d)%)$')
    if cnt ~= nil then
        return { kind = 'row', label = cnt .. ' x ' .. Trim(unit), value = 'T' .. tier, good = nil }
    end

    -- The same drop when the unit cannot be named: "Spawn 8 x T2 Land".
    local _, _, scnt, stier, sdom = string.find(text, '^Spawn (%d+) x T(%d) (.+)$')
    if scnt ~= nil then
        return { kind = 'row', label = scnt .. ' x ' .. sdom .. ' units', value = 'T' .. stier, good = nil }
    end

    local _, _, vdom, vnum = string.find(text, '^New (%a+) units spawn at ([%+%-]%d+) vet$')
    if vdom ~= nil then
        return { kind = 'row', label = 'New ' .. vdom .. ' units', value = vnum .. ' vet', good = not bad }
    end

    local _, _, mass = string.find(text, '^Instantly gain (%d+) mass$')
    if mass ~= nil then
        return { kind = 'row', label = 'Instant mass', value = '+' .. mass, good = not bad }
    end

    local _, _, label, value, rest = string.find(text, '^(.-)%s([%+%-][%d%.]+%%?)(.*)$')
    if label ~= nil and label ~= '' then
        rest = Trim(rest)
        if rest == '(multiplicative)' then
            label = label .. ' (mult.)'
        elseif rest ~= '' then
            value = value .. ' ' .. rest
        end
        if label == 'Permanent' then label = 'Permanent income' end
        return { kind = 'row', label = label, value = value, good = not bad }
    end

    return { kind = 'full', text = text, good = not bad }
end

-- Rough text widths for Arial at the sizes used, measured from the font, to
-- decide wrapping before anything is drawn. A little generous: a line that
-- wraps one word early looks fine, one that runs into its neighbour does not.
local PX = { label = 6.9, value = 7.2, name = 10.0, line = 6.9, note = 5.5 }

-- Works out everything a card will draw and how tall it is, before any
-- control exists, so every card in the offer can share the tallest height.
--
-- Called twice. The first pass (shared nil) only measures. The second pass
-- gets `shared`, the largest name block and whether any card needed its
-- category pill on a second row, so the name, the divider and the first row
-- of numbers sit at exactly the same height on every card in the offer.
local function CardModel(card, cardW, shared)
    local wild = (card.wild == 1)
    local contentW = cardW - 32
    local m = { wild = wild, items = {} }

    -- Pills. If the rarity and category pills cannot share a row, the category
    -- drops to a second row rather than running over the rarity.
    local rarityLabel = RarityInfo(card.rarity).label or 'COMMON'
    if wild then rarityLabel = 'WILDCARD' end
    local category = card.category or 'None'
    if wild then category = '?' end
    m.rarityLabel, m.category = rarityLabel, category
    local pillsW = (string.len(rarityLabel) * 7.4 + 16) + (string.len(category) * 6.8 + 33) + 8
    local y = 17 + 20
    m.catRow2Need = pillsW > contentW
    m.catRow2 = m.catRow2Need
    if shared ~= nil then m.catRow2 = shared.catRow2 end
    if m.catRow2 then y = y + 6 + 20 end

    -- Name
    local nameText = card.name or ''
    local nameSize, lineH = 18, 22
    if wild then nameText = '?' ; nameSize = 30 ; lineH = 36 end
    local nameLines = K.Wrap(nameText, math.max(8, math.floor(contentW / PX.name)))
    if table.getn(nameLines) > 2 then
        local rest = nameLines[2]
        for i = 3, table.getn(nameLines) do rest = rest .. ' ' .. nameLines[i] end
        nameLines = { nameLines[1], rest }
    end
    m.nameLines, m.nameSize, m.nameLineH = nameLines, nameSize, lineH
    m.nameY = y + 12
    m.nameH = table.getn(nameLines) * lineH
    local nameH = m.nameH
    if shared ~= nil then nameH = shared.nameH end
    y = m.nameY + nameH + 12
    m.dividerY = y
    y = y + 1 + 9

    local function AddText(str, size, font, color, step)
        table.insert(m.items, { kind = 'text', text = str, size = size, font = font, color = color, y = y })
        y = y + step
    end

    -- A card with no lines at all (the face down Wildcard) shows its
    -- description instead, so no card is ever blank.
    local det = card.detail or {}
    local neg = card.detailNeg or {}
    local n = table.getn(det)
    if n > 6 then n = 6 end
    if n == 0 and (card.desc or '') ~= '' then
        local lines = K.Wrap(card.desc, math.floor(contentW / PX.line))
        for i = 1, table.getn(lines) do AddText(lines[i], 12, 'Arial Bold', COL.plain, 17) end
    end

    for i = 1, n do
        local r = ParseLine(det[i], neg[i])
        if r.kind == 'row' then
            -- The number keeps its place on the right; a label too long for
            -- what is left wraps underneath itself instead of running into it.
            local chev = 0
            if r.good ~= nil then chev = 14 end
            local avail = contentW - string.len(r.value) * PX.value - chev - 14
            local maxChars = math.floor(avail / PX.label)
            if maxChars < 6 then maxChars = 6 end
            r.lines = K.Wrap(r.label, maxChars)
            r.y = y
            table.insert(m.items, r)
            y = y + L.ROW_H + (table.getn(r.lines) - 1) * L.WRAP_H
        elseif r.kind == 'note' then
            local lines = K.Wrap(r.text, math.floor(contentW / PX.note))
            for j = 1, table.getn(lines) do AddText(lines[j], 11, 'Arial', COL.classLine, 15) end
        else
            local col = COL.plain
            if r.good == false then col = COL.bad end
            local lines = K.Wrap(r.text, math.floor(contentW / PX.line))
            for j = 1, table.getn(lines) do AddText(lines[j], 12, 'Arial Bold', col, 17) end
        end
    end

    m.bottom = y
    return m
end

-- Autopick: take the best card without ever showing the window.
--
-- The flag is a plain global rather than a published value, because it is a
-- CLIENT preference: it belongs to whoever ticked the box, it never travels to
-- the sim, and other players are unaffected by it.
function RLX_AutoPickOn()
    return rawget(_G, 'RLX_AutoPick') == true
end

-- Highest rarity wins; first of that rarity when several tie, which keeps the
-- choice deterministic instead of rolling for it.
local function BestCardIndex(cards)
    local order = CONFIG.RarityOrder or { 'COMMON', 'UNCOMMON', 'RARE', 'LEGENDARY' }
    local rank = {}
    for i = 1, table.getn(order) do rank[order[i]] = i end

    local best, bestRank = 1, -1
    for i = 1, table.getn(cards) do
        local r = rank[cards[i].rarity or 'COMMON'] or 0
        if r > bestRank then bestRank = r ; best = i end
    end
    return best
end

-- Sends the pick with no window and no click guard.
--
-- SendPick cannot be reused: it refuses unless S.armed, which is the dead
-- period that protects a freshly opened window from a click already in flight.
-- There is no window and no click here, so there is nothing to protect against.
local function AutoPick(offer)
    local seq = offer.seq
    if seq == nil then return false end
    local army = GetFocusArmy()
    if army == nil or army == -1 then return false end
    local replay = false
    pcall(function() replay = SessionIsReplay() end)
    if replay then return false end

    local cards = offer.cards
    if type(cards) ~= 'table' or table.getn(cards) < 1 then return false end

    -- Same bookkeeping SendPick does, so a heartbeat republish arriving before
    -- the sim catches up does not pick a second time.
    S.answered = seq

    pcall(function()
        SimCallback({ Func = 'RLX_Pick', Args = { army = army, seq = seq,
                                                  choice = BestCardIndex(cards),
                                                  twice = 0 } })
    end)
    return true
end

-- Ticking the box with a window already open answers THAT one too, rather
-- than leaving it on screen until the next offer arrives.
function RLX_AutoPickNow()
    if S.seq == nil then return end
    if S.cards == nil then return end
    if AutoPick({ seq = S.seq, cards = S.cards }) then Hide() end
end

local function TellBuyPanel(pending)
    pcall(function()
        import('/mods/roguelikemode/modules/ui/buy_panel.lua').SetPending(pending)
    end)
end

function Hide()
    S.cards = nil
    S.token = S.token + 1     -- supersede every running thread
    S.seq = nil
    S.rev = 0
    S.armed = false
    DestroyAll()
    TellBuyPanel(false)
end

-- ---------------------------------------------------------------------
-- Sending the pick
-- ---------------------------------------------------------------------

local function SendPick(idx, twice)
    local seq = S.seq
    if seq == nil then return end

    -- Dead time right after the window opens. Without it, a click already
    -- aimed at the map or a unit lands on whichever card appeared under the
    -- cursor. See ClickGuardSeconds in data/config.lua.
    if not S.armed then return end
    local army = GetFocusArmy()
    if army == nil or army == -1 then return end
    local replay = false
    pcall(function() replay = SessionIsReplay() end)
    if replay then return end

    -- Remember which offer we have already answered. The sim needs a few
    -- ticks to process this callback, and the heartbeat republish can land
    -- in that window still carrying the open offer. Without this the panel
    -- reappears for a fraction of a second before the sim catches up.
    S.answered = seq

    pcall(function()
        SimCallback({ Func = 'RLX_Pick', Args = { army = army, seq = seq,
                                                  choice = idx,
                                                  twice = twice and 1 or 0 } })
    end)
    Hide()
end

-- ---------------------------------------------------------------------
-- Card building
-- ---------------------------------------------------------------------

local function BuildCard(plate, card, model, index, leftOff, topOff, cardW, cardH)
    local v = K.VARIANT[card.rarity or 'COMMON'] or K.VARIANT.COMMON
    if model.wild then v = K.VARIANT.WILD end

    -- The root receives every hover and click on the card. Everything drawn
    -- on top of it has hit testing off, so nothing can swallow a click.
    local root = Track(Bitmap(plate))
    root:SetSolidColor('00000000')
    LayoutHelpers.LayoutFor(root)
        :Left(function() return plate.Left() + P(leftOff) end)
        :Top(function() return plate.Top() + P(topOff) end)
        :Width(function() return P(cardW) end):Height(function() return P(cardH) end)
        :Over(plate, 3)

    local glow  = K.Glow(Track, plate, root, v.key, 2)
    local boxN  = K.Box(Track, plate, root, { pre = 'card_' .. v.key .. '_n_', r = 8, bw = 1,
                                              fill = COL.cardFill, line = v.line, bar = v.col }, 4)
    local boxH  = K.Box(Track, plate, root, { pre = 'card_' .. v.key .. '_h_', r = 8, bw = 2,
                                              fill = COL.cardFill, line = v.col, bar = v.col }, 4)
    K.ShowAll(glow, false)
    K.ShowAll(boxH, false)

    -- Rarity pill
    local rt = Text(plate, model.rarityLabel, 10, 'Arial Bold', v.col, 6)
    K.Pill(Track, plate, 5, 'chip_' .. v.key .. '_', v.chip,
        function() return root.Left() + P(16) end,
        function() return root.Top() + P(17) end,
        function() return rt.Width() end)
    LayoutHelpers.LayoutFor(rt)
        :Left(function() return root.Left() + P(24) end)
        :Top(function() return root.Top() + P(17) + math.floor((P(20) - rt.Height()) * 0.5) end)

    -- Category pill: right aligned on the same row, or under the rarity pill
    -- when both do not fit.
    local catTop = 17
    if model.catRow2 then catTop = 17 + 20 + 6 end
    local ct = Text(plate, model.category, 11, 'Arial Bold', COL.chipText, 6)
    local function CatInner() return P(12) + P(5) + ct.Width() end
    local function CatLeft()
        if model.catRow2 then return root.Left() + P(16) end
        return root.Right() - P(16) - K.PillWidth(CatInner())
    end
    K.Pill(Track, plate, 5, 'chip_cat_', COL.chipCat, CatLeft,
        function() return root.Top() + P(catTop) end, CatInner)
    local ico = K.Icon(Track, plate, 6, CAT_ICON[model.category] or 'cat_none', 12,
        function() return CatLeft() + P(8) end,
        function() return root.Top() + P(catTop + 4) end)
    LayoutHelpers.LayoutFor(ct)
        :Left(function() return ico.Right() + P(5) end)
        :Top(function() return root.Top() + P(catTop) + math.floor((P(20) - ct.Height()) * 0.5) end)

    -- Name. Legendary names carry the rarity colour, the rest are white.
    local nameCol = COL.name
    if card.rarity == 'LEGENDARY' or model.wild then nameCol = v.col end
    for i = 1, table.getn(model.nameLines) do
        local _y = model.nameY + (i - 1) * model.nameLineH
        local t = Text(plate, model.nameLines[i], model.nameSize, 'Arial Bold', nameCol, 6)
        LayoutHelpers.LayoutFor(t)
            :Left(function() return root.Left() + P(16) end)
            :Top(function() return root.Top() + P(_y) end)
    end

    -- Divider
    local div = Track(Bitmap(plate))
    div:SetSolidColor(COL.divider)
    div:DisableHitTest()
    LayoutHelpers.LayoutFor(div)
        :Left(function() return root.Left() + P(16) end)
        :Top(function() return root.Top() + P(model.dividerY) end)
        :Width(function() return root.Width() - P(32) end)
        :Height(function() return P(1) end)
        :Over(plate, 5)

    -- Rows and lines
    for i = 1, table.getn(model.items) do
        local it = model.items[i]
        local _y = it.y
        if it.kind == 'row' then
            for j = 1, table.getn(it.lines) do
                local _ly = _y + (j - 1) * L.WRAP_H
                -- Exactly the classic look's card text: Arial Bold 12 in its
                -- white (COL.plain), with the drop shadow.
                local lt = Text(plate, it.lines[j], 12, 'Arial Bold', COL.plain, 6, true)
                LayoutHelpers.LayoutFor(lt)
                    :Left(function() return root.Left() + P(16) end)
                    :Top(function() return root.Top() + P(_ly) end)
            end
            local vc = COL.plain
            if it.good == true then vc = COL.good elseif it.good == false then vc = COL.bad end
            local vt = Text(plate, it.value, 12, 'Arial Bold', vc, 6, true)
            LayoutHelpers.LayoutFor(vt)
                :Left(function() return root.Right() - P(16) - vt.Width() end)
                :Top(function() return root.Top() + P(_y) end)
            if it.good ~= nil then
                local file = 'ico_up'
                if it.good == false then file = 'ico_down' end
                K.Icon(Track, plate, 6, file, 11,
                    function() return vt.Left() - P(14) end,
                    function() return root.Top() + P(_y + 3) end)
            end
        else
            local t = Text(plate, it.text, it.size, it.font, it.color, 6, true)
            LayoutHelpers.LayoutFor(t)
                :Left(function() return root.Left() + P(16) end)
                :Top(function() return root.Top() + P(_y) end)
        end
    end

    -- "Click to take", only while hovered.
    local hint = Text(plate, 'Click to take', 11, 'Arial Bold', COL.timer, 6)
    LayoutHelpers.LayoutFor(hint)
        :Left(function() return root.Left() + math.floor((root.Width() - hint.Width()) * 0.5) end)
        :Top(function() return root.Bottom() - P(14) - hint.Height() end)
    hint:Hide()

    local function SetHover(on)
        K.ShowAll(glow, on)
        K.ShowAll(boxH, on)
        K.ShowAll(boxN, not on)
        if hint ~= nil and not IsDestroyed(hint) then
            if on then hint:Show() else hint:Hide() end
        end
    end

    local _index = index
    root.HandleEvent = function(ctrl, event)
        if event.Type == 'MouseEnter' then
            SetHover(true)
        elseif event.Type == 'MouseExit' then
            SetHover(false)
        elseif event.Type == 'ButtonPress' and event.Modifiers.Left then
            SendPick(_index)
        end
        return true
    end

    -- DUPLICATOR: take this card and have it applied twice. Once per game, on
    -- whichever card you choose, so the class is a decision rather than
    -- something that fires silently when a repeat happens to come up. Sits
    -- above the hint and disappears the moment it is spent.
    if S.twice == 1 then
        local db = Track(Bitmap(plate))
        db:SetSolidColor('00000000')
        LayoutHelpers.LayoutFor(db)
            :Left(function() return root.Left() + P(16) end)
            :Top(function() return root.Bottom() - P(64) end)
            :Width(function() return root.Width() - P(32) end)
            :Height(function() return P(26) end)
            :Over(plate, 8)
        local dN = K.Box(Track, plate, db, { pre = 'btn_dup_', r = 6, bw = 1,
                                             fill = 'ff142030', line = 'ff3d6a99' }, 9)
        local dH = K.Box(Track, plate, db, { pre = 'btn_dup_h_', r = 6, bw = 1,
                                             fill = 'ff1a2b40', line = 'ff5b8fc4' }, 9)
        K.ShowAll(dH, false)
        local dt = Text(plate, 'Take twice  (Duplicator)', 11, 'Arial Bold', COL.dupText, 10)
        LayoutHelpers.LayoutFor(dt)
            :Left(function() return db.Left() + math.floor((db.Width() - dt.Width()) * 0.5) end)
            :Top(function() return db.Top() + math.floor((db.Height() - dt.Height()) * 0.5) end)

        local spent = false
        db.HandleEvent = function(ctrl, event)
            if spent then return true end
            if event.Type == 'MouseEnter' then
                SetHover(true)
                K.ShowAll(dH, true) ; K.ShowAll(dN, false)
            elseif event.Type == 'MouseExit' then
                SetHover(false)
                K.ShowAll(dH, false) ; K.ShowAll(dN, true)
            elseif event.Type == 'ButtonPress' and event.Modifiers.Left then
                if not S.armed then return true end
                spent = true
                dt:SetColor(COL.off)
                SendPick(_index, true)
            end
            return true
        end
    end
end

-- ---------------------------------------------------------------------
-- Countdown
-- ---------------------------------------------------------------------

-- The countdown is read from the SIM's deadline, not counted locally.
--
-- It used to start at S.pickSecs and subtract 1 per WaitSeconds(1). UI side
-- WaitSeconds is wall clock, while the sim sets its deadline from
-- GetGameTimeSeconds, which scales with game speed and stalls when the sim
-- stalls. At +speed the sim auto-picked while the panel still showed several
-- seconds left; at -speed or during a stall the panel sat on its last number
-- while the offer was still open. The two clocks were simply different clocks.
--
-- GetGameTimeSeconds is an engine global (engine/Core.lua:213) and is readable
-- from the UI: FA's own notify overlay uses it exactly this way. Comparing it
-- against the deadline the sim published means both sides read the same clock
-- and the number on screen is the real one. The bar under the header shows the
-- same number as a share of the full pick time.
local function CountdownThread(myToken)
    while S.token == myToken do
        if S.cdText == nil or IsDestroyed(S.cdText) then return end
        local left = 0
        pcall(function()
            local now = GetGameTimeSeconds()
            if S.endsAt ~= nil and S.endsAt > 0 then
                left = math.floor(S.endsAt - now + 0.5)
            end
        end)
        if left < 0 then left = 0 end
        local _left = left
        pcall(function()
            if S.classic then
                if _left > 0 then
                    S.cdText:SetText('Choose within ' .. tostring(_left) .. 's, or one is taken for you')
                else
                    S.cdText:SetText('Choosing for you...')
                end
            elseif _left > 0 then
                S.cdText:SetText(tostring(_left) .. 's')
            else
                S.cdText:SetText('Picking...')
            end
        end)
        pcall(function()
            if S.barFill ~= nil and not IsDestroyed(S.barFill) then
                local total = S.pickSecs or 30
                if total < 1 then total = 1 end
                local frac = _left / total
                if frac > 1 then frac = 1 end
                S.barFill.Width:Set(math.floor(S.barTrack.Width() * frac))
            end
        end)
        -- Twice a second, so a speed change is picked up rather than being
        -- averaged out over a whole second of the wrong clock.
        WaitSeconds(0.5)
    end
end

-- =====================================================================
-- Classic look
-- =====================================================================
--
-- The original card window, kept as it was for players who prefer it, with
-- the category line added under the name. Chosen with the "Classic look"
-- toggle in the stat panel (kit.GetClassic). Everything below is the old
-- panel's own code; only the names changed so it can sit beside the new one.

local LC = {
    CARD_W   = 258,
    CARD_H   = 236,
    GAP      = 18,
    PAD      = 20,
    HEAD_H   = 62,
    FOOT_H   = 46,
    BTN_W    = 132,
    BTN_H    = 32,
}

local Wrap = K.Wrap

-- ---------------------------------------------------------------------
-- Animation
-- ---------------------------------------------------------------------
-- The glow behind the card is the ONLY effect. Rarity reads off its
-- thickness and how fast it breathes, both from data/config.lua. There is
-- deliberately nothing that sweeps across the card and nothing that touches
-- the rest of the screen.

local function PulseThread(glow, myToken, period, lo, hi)
    local t = 0
    local half = period * 0.5
    while S.token == myToken do
        WaitSeconds(0.05)
        if S.token ~= myToken then return end
        if glow == nil or IsDestroyed(glow) then return end
        t = t + 0.05
        if t > period then t = t - period end
        -- triangle wave, no % operator needed
        local f = t / half
        if t > half then f = 2 - f end
        local _a = lo + (hi - lo) * f
        pcall(function() glow:SetAlpha(_a, false) end)
    end
end

-- ---------------------------------------------------------------------
-- Card building
-- ---------------------------------------------------------------------

local function BuildCardClassic(plate, card, index, leftOff, topOff, myToken, cardW, wrapAt)
    local info = RarityInfo(card.rarity)

    -- A Wildcard slot is FACE DOWN. Its rarity colour would leak exactly what
    -- the card is worth, which is the whole thing being gambled on, so it is
    -- drawn in neutral grey with a question mark instead of a name.
    local wild = (card.wild == 1)
    if wild then
        info = { color = 'ff6a6a78', glow = 4, label = 'WILDCARD',
                 alphaHi = 0.7, pulse = 0 }
    end
    cardW  = cardW  or LC.CARD_W
    wrapAt = wrapAt or 34

    -- The glow sits behind the card. Its thickness is the rarity tell.
    local g = info.glow or 3
    local glow = Track(Bitmap(plate))
    glow:SetSolidColor(info.color)
    glow:DisableHitTest()
    -- Shown at full strength immediately. There is no reveal stagger: all
    -- three cards and their rarity glows appear at once, instantly, and the
    -- glow thickness and colour are the only rarity tell.
    glow:SetAlpha(info.alphaHi or 0.5, false)
    LayoutHelpers.LayoutFor(glow)
        :Left(function() return plate.Left() + leftOff - g end)
        :Top(function() return plate.Top() + topOff - g end)
        :Width(cardW + g * 2):Height(LC.CARD_H + g * 2)
        :Over(plate, 301)

    local body = Track(Bitmap(plate))
    body:SetSolidColor('ff14141c')
    LayoutHelpers.LayoutFor(body)
        :Left(function() return plate.Left() + leftOff end)
        :Top(function() return plate.Top() + topOff end)
        :Width(cardW):Height(LC.CARD_H)
        :Over(plate, 302)

    local _index = index
    body.HandleEvent = function(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            SendPick(_index)
        end
        return true
    end

    -- rarity strip across the top of the card
    local strip = Track(Bitmap(body))
    strip:SetSolidColor(info.color)
    strip:DisableHitTest()
    LayoutHelpers.LayoutFor(strip)
        :Left(function() return body.Left() end)
        :Top(function() return body.Top() end)
        :Width(cardW):Height(20)
        :Over(body, 303)

    local rt = Track(UIUtil.CreateText(body, info.label, 11, 'Arial Black', true))
    rt:SetColor('ff101014')
    rt:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(rt, body)
    LayoutHelpers.LayoutFor(rt):Top(function() return body.Top() + 4 end):Over(body, 304)

    local titleSize = 15
    local titleText  = card.name or ''
    if wild then titleText = '?' ; titleSize = 46 end
    local title = Track(UIUtil.CreateText(body, titleText, titleSize, 'Arial Bold', true))
    title:SetColor(info.color)
    title:SetDropShadow(true)
    title:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(title, body)
    LayoutHelpers.LayoutFor(title):Top(function() return body.Top() + 28 end):Over(body, 304)

    -- Which affinity this card feeds. Taking it makes cards of the same
    -- category likelier; None never moves anything.
    local prev = title
    if card.category ~= nil then
        local ct = Track(UIUtil.CreateText(body, 'Category: ' .. tostring(card.category),
                                           11, 'Arial', true))
        ct:SetColor('ff8a8a9a')
        ct:DisableHitTest()
        LayoutHelpers.AtHorizontalCenterIn(ct, body)
        LayoutHelpers.LayoutFor(ct):Top(function() return title.Bottom() + 2 end):Over(body, 304)
        prev = ct
    end

    -- flavour text
    local flav = Wrap(card.desc or '', wrapAt)
    local maxFlav = 3
    if table.getn(flav) < maxFlav then maxFlav = table.getn(flav) end
    for i = 1, maxFlav do
        local t = Track(UIUtil.CreateText(body, flav[i], 11, 'Arial', true))
        t:SetColor('ff9a9aa4')
        t:DisableHitTest()
        local _prev = prev
        LayoutHelpers.AtHorizontalCenterIn(t, body)
        LayoutHelpers.LayoutFor(t):Top(function() return _prev.Bottom() + 3 end):Over(body, 304)
        prev = t
    end

    -- the actual numbers
    local detail = card.detail or {}
    local detailNeg = card.detailNeg or {}
    local maxDet = 5
    if table.getn(detail) < maxDet then maxDet = table.getn(detail) end
    for i = 1, maxDet do
        local t = Track(UIUtil.CreateText(body, detail[i], 12, 'Arial Bold', true))
        -- Downsides in red. The sim decides which lines those are, because the
        -- sign alone does not say: a cost line reads as a positive number and
        -- is bad, while "costs less" reads as positive and is good.
        -- 1 is a downside, 2 is a class contribution, anything else normal.
        -- The class lines are blue so they read as coming from the class
        -- rather than from the card itself.
        if detailNeg[i] == 1 then
            t:SetColor('ffdd6b6b')
        elseif detailNeg[i] == 2 then
            t:SetColor('ff58a6ff')
        else
            t:SetColor('ffe4e4ec')
        end
        t:DisableHitTest()
        local _prev = prev
        local _gap = 8
        if i > 1 then _gap = 2 end
        LayoutHelpers.AtHorizontalCenterIn(t, body)
        LayoutHelpers.LayoutFor(t):Top(function() return _prev.Bottom() + _gap end):Over(body, 304)
        prev = t
    end

    -- Size pinned rather than left to the button art, so the control can
    -- never end up without dimensions and fall into FA's circular layout.
    local btn = Track(UIUtil.CreateButtonWithDropshadow(body, '/BUTTON/medium/', 'TAKE'))
    LayoutHelpers.LayoutFor(btn)
        :Left(function() return body.Left() + math.floor((cardW - LC.BTN_W) * 0.5) end)
        :Top(function() return body.Top() + LC.CARD_H - LC.BTN_H - 8 end)
        :Width(LC.BTN_W):Height(LC.BTN_H)
        :Over(body, 305)
    btn.OnClick = function(self, modifiers) SendPick(_index) end

    -- DUPLICATOR: take this card and have it applied twice. Once per game, on
    -- whichever card you choose, so the class is a decision rather than
    -- something that fires silently when a repeat happens to come up.
    -- Sits directly above TAKE and disappears the moment it is spent.
    if S.twice == 1 then
        local db = Track(UIUtil.CreateButtonWithDropshadow(body, '/BUTTON/small/', ''))
        LayoutHelpers.AtHorizontalCenterIn(db, body)
        LayoutHelpers.LayoutFor(db)
            :Top(function() return body.Top() + LC.CARD_H - LC.BTN_H - 30 end)
            :Width(cardW - 40):Height(18)
            :Over(body, 305)

        local dt = Track(UIUtil.CreateText(db, 'TAKE TWICE  (Duplicator)',
                                           10, 'Arial Bold', true))
        dt:SetColor('ff88ccff')
        dt:DisableHitTest()
        LayoutHelpers.AtCenterIn(dt, db)

        db.OnClick = function(self, modifiers)
            if not S.armed then return end
            dt:SetColor('ff707070')
            db.OnClick = function() end
            SendPick(_index, true)
        end
    end

    -- No stagger. The glow is already at full alpha from creation above; if
    -- this rarity breathes, start that pulse immediately rather than after a
    -- delay. Instant, all three at once.
    local _glow, _info = glow, info
    local period = _info.pulse or 0
    if period > 0 then
        local lo = _info.alphaLo or 0.5
        local hi = _info.alphaHi or 0.5
        pcall(function() _glow:SetAlpha(hi, false) end)
        ForkThread(function() PulseThread(_glow, myToken, period, lo, hi) end)
    end
end

-- ---------------------------------------------------------------------
-- Show
-- ---------------------------------------------------------------------

local function ShowClassic(offer)
    Hide()

    local cards = offer.cards
    if type(cards) ~= 'table' then return end
    local n = table.getn(cards)
    if n < 1 then return end
    if n > 6 then n = 6 end        -- sanity bound only; the sim decides how many

    -- Narrow the cards as the count rises so five of them still fit on screen.
    -- 3 cards is 850 wide, 5 cards would be 1400 at the same card width.
    local cardW = LC.CARD_W
    if n == 4 then cardW = 220 elseif n >= 5 then cardW = 195 end
    local wrapAt = math.floor(cardW / 7.6)

    S.seq   = offer.seq
    S.offer = offer          -- kept so a change of look can rebuild this offer
    S.classic = true
    S.cards = cards          -- kept so RLX_AutoPickNow can answer this offer
    S.twice = offer.twice or 0
    -- The sim's own deadline, in game seconds. The countdown reads this rather
    -- than counting wall clock, so the two never drift apart.
    S.endsAt = offer.ends or 0
    S.rerolls    = offer.rerolls or 0
    S.rerollMode = offer.rerollMode or 0
    -- Broker is published per offer; the stat picker only renders for it.
    S.token = S.token + 1
    S.armed = false
    local myToken = S.token

    ForkThread(function()
        WaitSeconds(CONFIG.ClickGuardSeconds or 0.4)
        if S.token == myToken then S.armed = true end
    end)

    local frame  = GetFrame(0)
    local totalW = n * cardW + (n - 1) * LC.GAP
    local plateW = totalW + LC.PAD * 2
    -- The footer grows when rerolls are on so the button sits inside the plate
    -- rather than hanging off the bottom edge.
    local footH = LC.FOOT_H
    if S.rerollMode > 0 then footH = footH + 26 end
    local plateH = LC.HEAD_H + LC.CARD_H + footH

    local plate = Track(Bitmap(frame))
    plate:SetSolidColor('f00b0b10')

    -- Reuse wherever the player last dragged it. Clamped back on screen so a
    -- window shoved off the edge, or a resolution change, cannot lose it.
    if S.posX ~= nil and S.posY ~= nil then
        local maxX = frame.Width() - LayoutHelpers.ScaleNumber(plateW)
        local maxY = frame.Height() - LayoutHelpers.ScaleNumber(plateH)
        local px, py = S.posX, S.posY
        if px < 0 then px = 0 end
        if py < 0 then py = 0 end
        if maxX > 0 and px > maxX then px = maxX end
        if maxY > 0 and py > maxY then py = maxY end
        LayoutHelpers.LayoutFor(plate)
            :Left(function() return frame.Left() + px end)
            :Top(function() return frame.Top() + py end)
            :Width(plateW):Height(plateH)
            :Over(frame, 300)
    else
        LayoutHelpers.AtHorizontalCenterIn(plate, frame)
        LayoutHelpers.LayoutFor(plate)
            :Top(function() return math.floor(frame.Top() + frame.Height() * 0.20) end)
            :Width(plateW):Height(plateH)
            :Over(frame, 300)
    end

    -- The header is the drag handle: at the default 1 minute interval this
    -- appears a lot, so being able to shove it out of the way matters.
    plate.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then
            local drag = Dragger()
            local offX = event.MouseX - self.Left()
            local offY = event.MouseY - self.Top()
            drag.OnMove = function(ds, x, y)
                self.Left:Set(x - offX)
                self.Top:Set(y - offY)
            end
            drag.OnRelease = function(ds)
                -- Remember the spot relative to the frame, so the next offer
                -- opens where this one was left.
                pcall(function()
                    S.posX = self.Left() - frame.Left()
                    S.posY = self.Top() - frame.Top()
                end)
                drag:Destroy()
            end
            PostDragger(self:GetRootFrame(), event.KeyCode, drag)
        end
        return true
    end

    local head = Track(UIUtil.CreateText(plate, 'CHOOSE AN UPGRADE', 21, 'Arial Black', true))
    head:SetColor('ffffcc44')
    head:SetDropShadow(true)
    head:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(head, plate)
    LayoutHelpers.LayoutFor(head):Top(function() return plate.Top() + 12 end):Over(plate, 302)

    local sub = Track(UIUtil.CreateText(plate, 'Drag this window, it stays where you put it', 11, 'Arial', true))
    sub:SetColor('ff777788')
    sub:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(sub, plate)
    LayoutHelpers.LayoutFor(sub):Top(function() return head.Bottom() + 2 end):Over(plate, 302)

    for i = 1, n do
        local leftOff = LC.PAD + (i - 1) * (cardW + LC.GAP)
        BuildCardClassic(plate, cards[i], i, leftOff, LC.HEAD_H, myToken, cardW, wrapAt)
    end

    -- Reroll, centred in the footer under the cards.
    --
    -- Built exactly like the TAKE buttons: '/BUTTON/medium/' with an explicit
    -- Width and Height. The first version used '/BUTTON/small/' and set
    -- neither, which is why it rendered as a bare word in the corner with no
    -- button art and no hit area. A button whose texture path does not resolve
    -- has no dimensions of its own, so the size has to be stated.
    if S.rerollMode > 0 then
        local have = S.rerolls or 0

        local rb = Track(UIUtil.CreateButtonWithDropshadow(plate, '/BUTTON/medium/', ''))
        LayoutHelpers.AtHorizontalCenterIn(rb, plate)
        LayoutHelpers.LayoutFor(rb)
            :Bottom(function() return plate.Bottom() - 8 end)
            :Width(LC.BTN_W + 40):Height(LC.BTN_H)
            :Over(plate, 306)

        local rt = Track(UIUtil.CreateText(rb, 'REROLL  x' .. tostring(have),
                                           13, 'Arial Bold', true))
        rt:SetColor(have > 0 and 'ffffe08a' or 'ff707070')
        LayoutHelpers.AtCenterIn(rt, rb)
        rt:DisableHitTest()

        -- Same 1-based focus army the pick buttons use.
        local _seq, _army = offer.seq, GetFocusArmy()
        if have > 0 then
            rb.OnClick = function(self, modifiers)
                -- Same dead time the TAKE buttons use. Without it a click
                -- already aimed at the map lands on whatever appeared under
                -- the cursor, and here that silently spends a reroll.
                if not S.armed then return end
                -- Grey out immediately. The sim rejects a stale seq anyway,
                -- but this stops a double click spending two rerolls before
                -- the new hand has come back.
                rt:SetColor('ff707070')
                rb.OnClick = function() end
                SimCallback({ Func = 'RLX_Reroll',
                              Args = { army = _army, seq = _seq } })
            end
        else
            rb:Disable()
        end
    end

    S.cdText = Track(UIUtil.CreateText(plate, '', 13, 'Arial Bold', true))
    S.cdText:SetColor('ffbbbbcc')
    S.cdText:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(S.cdText, plate)
    LayoutHelpers.LayoutFor(S.cdText):Bottom(function()
        if S.rerollMode > 0 then return plate.Bottom() - LC.BTN_H - 14 end
        return plate.Bottom() - 14
    end):Over(plate, 302)

    ForkThread(function() CountdownThread(myToken) end)
    TellBuyPanel(true)

end

-- ---------------------------------------------------------------------
-- Show
-- ---------------------------------------------------------------------

-- A small rounded button: transparent root that takes the clicks, a resting
-- and a hover box, an optional icon and a label. Returns root and label.
local function SmallButton(plate, depth, label, textCol, icon, pre, fill, line, preH, fillH, lineH)
    local b = Track(Bitmap(plate))
    b:SetSolidColor('00000000')
    local t = Text(plate, label, 12, 'Arial Bold', textCol, depth + 2)
    local iconW = 0
    if icon ~= nil then iconW = 13 + 6 end
    LayoutHelpers.LayoutFor(b)
        :Width(function() return t.Width() + P(24 + iconW) end)
        :Height(function() return P(30) end)
        :Over(plate, depth)
    local n = K.Box(Track, plate, b, { pre = pre, r = 6, bw = 1, fill = fill, line = line }, depth + 1)
    local h = K.Box(Track, plate, b, { pre = preH, r = 6, bw = 1, fill = fillH, line = lineH }, depth + 1)
    K.ShowAll(h, false)
    if icon ~= nil then
        K.Icon(Track, plate, depth + 2, icon, 13,
            function() return b.Left() + P(12) end,
            function() return b.Top() + P(9) end)
    end
    LayoutHelpers.LayoutFor(t)
        :Left(function() return b.Left() + P(12 + iconW) end)
        :Top(function() return b.Top() + math.floor((b.Height() - t.Height()) * 0.5) end)
    b.SetHover = function(on)
        K.ShowAll(h, on)
        K.ShowAll(n, not on)
    end
    return b, t
end

local function ShowClean(offer)
    Hide()

    local cards = offer.cards
    if type(cards) ~= 'table' then return end
    local n = table.getn(cards)
    if n < 1 then return end
    if n > 6 then n = 6 end        -- sanity bound only; the sim decides how many

    local cardW = CardWidth(n)

    S.seq   = offer.seq
    S.offer = offer          -- kept so a size change can rebuild this same offer
    S.classic = false
    S.cards = cards          -- kept so RLX_AutoPickNow can answer this offer
    S.twice = offer.twice or 0
    -- The sim's own deadline, in game seconds. The countdown reads this rather
    -- than counting wall clock, so the two never drift apart.
    S.endsAt = offer.ends or 0
    S.rerolls    = offer.rerolls or 0
    S.rerollMode = offer.rerollMode or 0
    S.token = S.token + 1
    S.armed = false
    local myToken = S.token

    ForkThread(function()
        WaitSeconds(CONFIG.ClickGuardSeconds or 0.4)
        if S.token == myToken then S.armed = true end
    end)

    -- Every card in the offer is drawn at the height of the tallest, so the
    -- row stays even whatever each one holds.
    local models = {}
    local cardH = L.MIN_H
    local reserve = 36
    if S.twice == 1 then reserve = reserve + 36 end
    local shared = { catRow2 = false, nameH = 0 }
    for i = 1, n do
        local m = CardModel(cards[i], cardW, nil)
        if m.catRow2Need then shared.catRow2 = true end
        if m.nameH > shared.nameH then shared.nameH = m.nameH end
    end
    for i = 1, n do
        models[i] = CardModel(cards[i], cardW, shared)
        local need = models[i].bottom + reserve
        if need > cardH then cardH = need end
    end

    local frame  = GetFrame(0)
    local cardsTop = L.HEAD_H + L.BAR_H + L.BAR_GAP
    local plateW = L.PAD * 2 + n * cardW + (n - 1) * L.GAP
    local plateH = cardsTop + cardH + L.BOTTOM

    -- The plate root is invisible and takes the drags; the rounded plate is
    -- drawn on top of it with hit testing off.
    local plate = Track(Bitmap(frame))
    plate:SetSolidColor('00000000')

    -- Reuse wherever the player last dragged it. Clamped back on screen so a
    -- window shoved off the edge, or a resolution change, cannot lose it.
    if S.posX ~= nil and S.posY ~= nil then
        local maxX = frame.Width() - P(plateW)
        local maxY = frame.Height() - P(plateH)
        local px, py = S.posX, S.posY
        if px < 0 then px = 0 end
        if py < 0 then py = 0 end
        if maxX > 0 and px > maxX then px = maxX end
        if maxY > 0 and py > maxY then py = maxY end
        LayoutHelpers.LayoutFor(plate)
            :Left(function() return frame.Left() + px end)
            :Top(function() return frame.Top() + py end)
            :Width(function() return P(plateW) end):Height(function() return P(plateH) end)
            :Over(frame, 300)
    else
        LayoutHelpers.AtHorizontalCenterIn(plate, frame)
        LayoutHelpers.LayoutFor(plate)
            :Top(function() return math.floor(frame.Top() + frame.Height() * 0.20) end)
            :Width(function() return P(plateW) end):Height(function() return P(plateH) end)
            :Over(frame, 300)
    end

    -- Drag from anywhere on the plate that is not a card or a button: at the
    -- default 1 minute interval this appears a lot, so being able to shove it
    -- out of the way matters.
    plate.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then
            local drag = Dragger()
            local offX = event.MouseX - self.Left()
            local offY = event.MouseY - self.Top()
            drag.OnMove = function(ds, x, y)
                self.Left:Set(x - offX)
                self.Top:Set(y - offY)
            end
            drag.OnRelease = function(ds)
                -- Remember the spot relative to the frame, so the next offer
                -- opens where this one was left.
                pcall(function()
                    S.posX = self.Left() - frame.Left()
                    S.posY = self.Top() - frame.Top()
                end)
                drag:Destroy()
            end
            PostDragger(self:GetRootFrame(), event.KeyCode, drag)
        end
        return true
    end

    K.Box(Track, plate, plate, { pre = 'plate_', r = 8, bw = 1,
                                 fill = COL.plateFill, line = COL.plateLine }, 1)

    -- Header: drag grip, title, timer, reroll.
    K.Icon(Track, plate, 2, 'ico_dots', 14,
        function() return plate.Left() + P(20) end,
        function() return plate.Top() + P(21) end)
    local head = Text(plate, 'Choose an upgrade', 18, 'Arial Bold', COL.title, 2)
    LayoutHelpers.LayoutFor(head)
        :Left(function() return plate.Left() + P(46) end)
        :Top(function() return plate.Top() + math.floor((P(L.HEAD_H) - head.Height()) * 0.5) end)

    -- Window size, - and +. Rebuilt on the next frame rather than inside the
    -- click, so the button is not destroyed while its own handler runs.
    K.ScaleControl(Track, plate, 4,
        function() return head.Right() + P(14) end,
        function() return plate.Top() + P(17) end,
        function()
            ForkThread(function()
                local offer, rev = S.offer, S.rev
                if offer ~= nil and S.seq ~= nil then
                    Show(offer)
                    S.rev = rev
                end
            end)
        end)

    local rb = nil
    if S.rerollMode > 0 then
        local have = S.rerolls or 0
        local label, col, icon = 'Reroll (' .. tostring(have) .. ' left)', COL.reroll, 'ico_reroll'
        if have <= 0 then label, col, icon = 'No rerolls', COL.off, 'ico_reroll_off' end
        local rt
        rb, rt = SmallButton(plate, 4, label, col, icon,
                             'btn_reroll_', 'ff1c1f29', 'ff3a3f4e',
                             'btn_reroll_h_', 'ff262a37', 'ff4d5468')
        LayoutHelpers.LayoutFor(rb)
            :Left(function() return plate.Right() - P(20) - rb.Width() end)
            :Top(function() return plate.Top() + P(13) end)

        -- Same 1-based focus army the pick uses.
        local _seq, _army = offer.seq, GetFocusArmy()
        local used = false
        rb.HandleEvent = function(ctrl, event)
            if have <= 0 or used then return true end
            if event.Type == 'MouseEnter' then rb.SetHover(true)
            elseif event.Type == 'MouseExit' then rb.SetHover(false)
            elseif event.Type == 'ButtonPress' and event.Modifiers.Left then
                -- Same dead time the cards use. Without it a click already
                -- aimed at the map lands on whatever appeared under the
                -- cursor, and here that silently spends a reroll.
                if not S.armed then return true end
                -- Grey out immediately. The sim rejects a stale seq anyway,
                -- but this stops a double click spending two rerolls before
                -- the new hand has come back.
                used = true
                rt:SetColor(COL.off)
                rb.SetHover(false)
                SimCallback({ Func = 'RLX_Reroll', Args = { army = _army, seq = _seq } })
            end
            return true
        end
    end

    S.cdText = Text(plate, '', 13, 'Arial Bold', COL.timer, 2)
    local function TimerRight()
        if rb ~= nil then return rb.Left() - P(14) end
        return plate.Right() - P(20)
    end
    LayoutHelpers.LayoutFor(S.cdText)
        :Left(function() return TimerRight() - S.cdText.Width() end)
        :Top(function() return plate.Top() + math.floor((P(L.HEAD_H) - S.cdText.Height()) * 0.5) end)
    local cdText = S.cdText
    K.Icon(Track, plate, 2, 'ico_clock', 14,
        function() return cdText.Left() - P(20) end,
        function() return plate.Top() + P(21) end)

    -- Timer bar
    local track = Track(Bitmap(plate))
    track:SetSolidColor(COL.track)
    track:DisableHitTest()
    LayoutHelpers.LayoutFor(track)
        :Left(function() return plate.Left() + P(L.PAD) end)
        :Top(function() return plate.Top() + P(L.HEAD_H) end)
        :Width(function() return plate.Width() - P(L.PAD * 2) end)
        :Height(function() return P(L.BAR_H) end)
        :Over(plate, 2)
    local fill = Track(Bitmap(plate))
    fill:SetSolidColor('ffffcc44')
    fill:DisableHitTest()
    LayoutHelpers.LayoutFor(fill)
        :Left(function() return track.Left() end)
        :Top(function() return track.Top() end)
        :Height(function() return track.Height() end)
        :Over(plate, 3)
    fill.Width:Set(track.Width())
    S.barTrack, S.barFill = track, fill

    for i = 1, n do
        local leftOff = L.PAD + (i - 1) * (cardW + L.GAP)
        BuildCard(plate, cards[i], models[i], i, leftOff, cardsTop, cardW, cardH)
    end

    ForkThread(function() CountdownThread(myToken) end)
    TellBuyPanel(true)
end

Show = function(offer)
    if K.GetClassic() then ShowClassic(offer) else ShowClean(offer) end
end

-- The look was switched in the stat panel: redraw the open offer in the
-- other look, same cards and same deadline.
function Restyle()
    if S.seq == nil or S.offer == nil then return end
    local offer, rev = S.offer, S.rev
    Show(offer)
    S.rev = rev
end

-- ---------------------------------------------------------------------
-- Pick confirmation banner
-- ---------------------------------------------------------------------

local function ShowBanner(text, color)
    S.bannerTok = S.bannerTok + 1
    local myTok = S.bannerTok

    if S.banner ~= nil and not IsDestroyed(S.banner) then
        pcall(function() S.banner:Destroy() end)
    end

    local frame = GetFrame(0)
    local t = UIUtil.CreateText(frame, text, K.FontSize(18), 'Arial Black', true)
    t:SetColor(color)
    t:SetDropShadow(true)
    t:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(t, frame)
    LayoutHelpers.LayoutFor(t)
        :Top(function() return math.floor(frame.Top() + frame.Height() * 0.16) end)
        :Over(frame, 320)
    S.banner = t

    ForkThread(function()
        WaitSeconds(3.5)
        if S.bannerTok ~= myTok then return end
        if S.banner ~= nil and not IsDestroyed(S.banner) then
            pcall(function() S.banner:Destroy() end)
        end
        S.banner = nil
    end)
end

-- ---------------------------------------------------------------------
-- Sync entry points
-- ---------------------------------------------------------------------

local function IsSpectating()
    local replay = false
    pcall(function() replay = SessionIsReplay() end)
    if replay then return true end
    local army = GetFocusArmy()
    return army == nil or army == -1
end

function OnOffers(offers)
    if type(offers) ~= 'table' then return end
    if IsSpectating() then
        if S.seq ~= nil then Hide() end
        return
    end
    local army = GetFocusArmy()

    local mine = offers[army]
    if mine == nil then
        if S.seq ~= nil then Hide() end
        return
    end

    -- Already sent a pick for this one, the sim just has not caught up yet.
    if S.answered ~= nil and mine.seq == S.answered then
        if S.seq ~= nil then Hide() end
        return
    end

    -- Curator rewrites the cards of an offer that KEEPS its sequence number,
    -- because the offer itself has not been answered. Comparing seq alone meant
    -- the sim rerolled the cards and the panel never repainted, so the class
    -- looked like it did nothing at all. `rev` moves on every rewrite.
    if S.seq == mine.seq and S.rev == (mine.rev or 0) then return end
    S.rev = mine.rev or 0

    -- Autopick intercepts HERE, the one point every offer source arrives
    -- through: the timer, a mass purchase, a kill threshold and a loot truck
    -- all land in OnOffers. Nothing is built, so no window appears at all.
    if RLX_AutoPickOn() then
        if AutoPick(mine) then
            if S.seq ~= nil then Hide() end
            return
        end
    end

    Show(mine)
end

function OnPicked(picked)
    if type(picked) ~= 'table' then return end
    local army = GetFocusArmy()
    if army == nil or army == -1 then return end

    local mine = picked[army]
    if mine == nil then return end
    if S.lastPicked == mine.seq then return end
    S.lastPicked = mine.seq

    local info = RarityInfo(mine.rarity)
    local prefix = 'Gained: '
    if mine.auto == 1 then prefix = 'Time ran out, you got: ' end
    ShowBanner(prefix .. tostring(mine.name), info.color)
end

function SetPickSeconds(n)
    if type(n) == 'number' and n > 0 then S.pickSecs = n end
end
