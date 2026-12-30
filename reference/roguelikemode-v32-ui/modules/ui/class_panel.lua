-- Roguelike Mode - class offer panel (UI side).
--
-- Built to match the card offer panel: the same rounded plate, the same
-- header with a timer and its bar, and the same cards, in the class blue. Each
-- card shows a CLASS pill, the name, the description and the class's numbers
-- as label and value rows. Hovering lights a card up; clicking anywhere on it
-- takes that class.
--
-- Cards are transparent roots with their own HandleEvent, exactly as the card
-- panel does it, and everything drawn on them has hit testing disabled so
-- nothing can eat the click. Shapes and colours come from modules/ui/kit.lua.

local UIUtil        = import('/lua/ui/uiutil.lua')
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap        = import('/lua/maui/bitmap.lua').Bitmap

local CONFIG = import('/mods/roguelikemode/data/config.lua').CONFIG
local K      = import('/mods/roguelikemode/modules/ui/kit.lua')
local P      = K.P
local COL    = K.COL

local L = {
    GAP     = 18,
    PAD     = 20,
    HEAD_H  = 60,
    BAR_H   = 3,
    BAR_GAP = 18,
    BOTTOM  = 22,
    MIN_H   = 220,
}

local function CardWidth(n)
    if n <= 3 then return 301 end
    if n == 4 then return 260 end
    return 230
end

local S = {
    panel    = nil,
    parts    = {},
    offers   = nil,
    answered = false,
    armed    = false,
    token    = 0,
    clock    = nil,
    barTrack = nil,
    barFill  = nil,
    total    = nil,
}

local function Track(c)
    table.insert(S.parts, c)
    return c
end

local function Clear()
    for i = 1, table.getn(S.parts) do
        local c = S.parts[i]
        if c ~= nil and not IsDestroyed(c) then c:Destroy() end
    end
    S.parts = {}
    S.armed = false
    S.token = S.token + 1
    S.clock = nil
    S.barTrack = nil
    S.barFill = nil
    S.total = nil
    if S.panel ~= nil and not IsDestroyed(S.panel) then S.panel:Destroy() end
    S.panel = nil
end

local function Text(parent, str, size, font, color, depth, shadow)
    local t = Track(UIUtil.CreateText(parent, str, K.FontSize(size), font, shadow and true or false))
    t:SetColor(color)
    t:DisableHitTest()
    LayoutHelpers.LayoutFor(t):Over(parent, depth)
    return t
end

local function MyOffer()
    if S.offers == nil then return nil end
    local army = GetFocusArmy()
    if army == nil or army == -1 then return nil end
    return S.offers[army], army
end

local function SendPick(army, index)
    -- Dead time right after the window opens, the same guard the card panel
    -- uses. Without it a click already aimed at the chat box or the map lands
    -- on whichever class appeared under the cursor, and the choice is
    -- permanent for the whole game.
    if not S.armed then return end
    -- Remember that this offer has been answered. The sim needs a few ticks to
    -- process the callback, and the offer is republished every tick until it
    -- does, so without this the panel rebuilds itself from a republish that is
    -- still carrying the open offer and flashes back for a moment.
    if S.answered then return end
    S.answered = true

    SimCallback({ Func = 'RLX_ClassPick', Args = { army = army, choice = index } })
    Clear()
end

-- Name and description, wrapped, and the height they need.
-- Called twice, like the card panel's CardModel: once to measure, then with
-- `shared` holding the tallest name and description, so every class card's
-- description and numbers start at the same height.
local function ClassModel(cls, cardW, shared)
    local contentW = cardW - 36
    local m = {}
    local name = K.Wrap(cls.name or '?', math.max(8, math.floor(contentW / 11.5)))
    if table.getn(name) > 2 then
        local rest = name[2]
        for i = 3, table.getn(name) do rest = rest .. ' ' .. name[i] end
        name = { name[1], rest }
    end
    m.name = name
    m.desc = K.Wrap(cls.desc or '', math.floor(contentW / 6.6))
    m.nameY = 17 + 20 + 12
    m.nameH = table.getn(name) * 26
    m.descH = table.getn(m.desc) * 19
    local nameH, descH = m.nameH, m.descH
    if shared ~= nil then nameH, descH = shared.nameH, shared.descH end
    m.descY = m.nameY + nameH + 8
    local y = m.descY + descH

    -- The class's numbers, one row each, under a divider. Built by the sim
    -- from the class data (ClassFxRows in modules/sim/classes.lua).
    m.rows = {}
    local fx = cls.fx or {}
    if table.getn(fx) > 0 then
        y = y + 14
        m.dividerY = y
        y = y + 1 + 10
        for i = 1, table.getn(fx) do
            local r = fx[i]
            local label, value = r.label or '', r.value or ''
            local avail = contentW - string.len(value) * 7.2 - 14
            local maxChars = math.floor(avail / 6.9)
            if maxChars < 6 then maxChars = 6 end
            local lines = K.Wrap(label, maxChars)
            table.insert(m.rows, { lines = lines, value = value, tone = r.tone, y = y })
            y = y + 20 + (table.getn(lines) - 1) * 17
        end
    end
    m.bottom = y
    return m
end

local function BuildCard(plate, cls, model, index, army, leftOff, topOff, cardW, cardH)
    local v = K.VARIANT.CLASS

    local root = Track(Bitmap(plate))
    root:SetSolidColor('00000000')
    LayoutHelpers.LayoutFor(root)
        :Left(function() return plate.Left() + P(leftOff) end)
        :Top(function() return plate.Top() + P(topOff) end)
        :Width(function() return P(cardW) end):Height(function() return P(cardH) end)
        :Over(plate, 3)

    local glow = K.Glow(Track, plate, root, v.key, 2)
    local boxN = K.Box(Track, plate, root, { pre = 'card_class_n_', r = 8, bw = 1,
                                             fill = COL.cardFill, line = v.line, bar = v.col }, 4)
    local boxH = K.Box(Track, plate, root, { pre = 'card_class_h_', r = 8, bw = 2,
                                             fill = COL.cardFill, line = v.col, bar = v.col }, 4)
    K.ShowAll(glow, false)
    K.ShowAll(boxH, false)

    local ct = Text(plate, 'CLASS', 10, 'Arial Bold', v.col, 6)
    K.Pill(Track, plate, 5, 'chip_class_', v.chip,
        function() return root.Left() + P(18) end,
        function() return root.Top() + P(17) end,
        function() return ct.Width() end)
    LayoutHelpers.LayoutFor(ct)
        :Left(function() return root.Left() + P(26) end)
        :Top(function() return root.Top() + P(17) + math.floor((P(20) - ct.Height()) * 0.5) end)

    for i = 1, table.getn(model.name) do
        local _y = model.nameY + (i - 1) * 26
        local t = Text(plate, model.name[i], 21, 'Arial Bold', COL.name, 6)
        LayoutHelpers.LayoutFor(t)
            :Left(function() return root.Left() + P(18) end)
            :Top(function() return root.Top() + P(_y) end)
    end

    for i = 1, table.getn(model.desc) do
        local _y = model.descY + (i - 1) * 19
        local t = Text(plate, model.desc[i], 13, 'Arial', COL.plain, 6, true)
        LayoutHelpers.LayoutFor(t)
            :Left(function() return root.Left() + P(18) end)
            :Top(function() return root.Top() + P(_y) end)
    end

    if model.dividerY ~= nil then
        local div = Track(Bitmap(plate))
        div:SetSolidColor(COL.divider)
        div:DisableHitTest()
        LayoutHelpers.LayoutFor(div)
            :Left(function() return root.Left() + P(18) end)
            :Top(function() return root.Top() + P(model.dividerY) end)
            :Width(function() return root.Width() - P(36) end)
            :Height(function() return P(1) end)
            :Over(plate, 5)
    end

    for i = 1, table.getn(model.rows) do
        local r = model.rows[i]
        local _y = r.y
        for j = 1, table.getn(r.lines) do
            local _ly = _y + (j - 1) * 17
            local lt = Text(plate, r.lines[j], 12, 'Arial Bold', COL.plain, 6, true)
            LayoutHelpers.LayoutFor(lt)
                :Left(function() return root.Left() + P(18) end)
                :Top(function() return root.Top() + P(_ly) end)
        end
        local vc = COL.plain
        if r.tone == 'good' then vc = COL.good elseif r.tone == 'bad' then vc = COL.bad end
        local vt = Text(plate, r.value, 12, 'Arial Bold', vc, 6, true)
        LayoutHelpers.LayoutFor(vt)
            :Left(function() return root.Right() - P(18) - vt.Width() end)
            :Top(function() return root.Top() + P(_y) end)
    end

    local hint = Text(plate, 'Click to choose', 11, 'Arial Bold', COL.timer, 6)
    LayoutHelpers.LayoutFor(hint)
        :Left(function() return root.Left() + math.floor((root.Width() - hint.Width()) * 0.5) end)
        :Top(function() return root.Bottom() - P(14) - hint.Height() end)
    hint:Hide()

    local _index = index
    root.HandleEvent = function(ctrl, event)
        if event.Type == 'MouseEnter' then
            K.ShowAll(glow, true) ; K.ShowAll(boxH, true) ; K.ShowAll(boxN, false)
            hint:Show()
        elseif event.Type == 'MouseExit' then
            K.ShowAll(glow, false) ; K.ShowAll(boxH, false) ; K.ShowAll(boxN, true)
            hint:Hide()
        elseif event.Type == 'ButtonPress' and event.Modifiers.Left then
            SendPick(army, _index)
        end
        return true
    end
end

-- Defined further down; declared here because Build's size control restarts it.
local ClockThread
-- Picks the new or the classic look; defined once both exist, further down.
local Build

local function BuildClean()
    local off, army = MyOffer()
    if off == nil or off.classes == nil then return end
    local n = table.getn(off.classes)
    if n == 0 then return end

    Clear()
    S.classic = false

    local frame = GetFrame(0)
    local cardW = CardWidth(n)

    local models = {}
    local cardH = L.MIN_H
    local shared = { nameH = 0, descH = 0 }
    for i = 1, n do
        local m = ClassModel(off.classes[i], cardW, nil)
        if m.nameH > shared.nameH then shared.nameH = m.nameH end
        if m.descH > shared.descH then shared.descH = m.descH end
    end
    for i = 1, n do
        models[i] = ClassModel(off.classes[i], cardW, shared)
        local need = models[i].bottom + 36
        if need > cardH then cardH = need end
    end

    local cardsTop = L.HEAD_H + L.BAR_H + L.BAR_GAP
    local w = L.PAD * 2 + n * cardW + (n - 1) * L.GAP
    local h = cardsTop + cardH + L.BOTTOM

    -- Invisible root that holds everything. It must not intercept clicks meant
    -- for the cards sitting on it.
    local plate = Bitmap(frame)
    plate:SetSolidColor('00000000')
    LayoutHelpers.AtCenterIn(plate, frame)
    LayoutHelpers.LayoutFor(plate):Width(function() return P(w) end):Height(function() return P(h) end)
    plate.Depth:Set(function() return frame.Depth() + 300 end)
    plate:DisableHitTest()
    S.panel = plate

    K.Box(Track, plate, plate, { pre = 'plate_', r = 8, bw = 1,
                                 fill = COL.plateFill, line = COL.plateLine }, 1)

    local title = Text(plate, 'Choose your class', 18, 'Arial Bold', COL.title, 2)
    LayoutHelpers.LayoutFor(title)
        :Left(function() return plate.Left() + P(L.PAD) end)
        :Top(function() return plate.Top() + P(12) end)
    -- Window size, - and +, shared with the card window. Rebuilt on the next
    -- frame rather than inside the click.
    K.ScaleControl(Track, plate, 4,
        function() return title.Right() + P(14) end,
        function() return plate.Top() + P(11) end,
        function()
            ForkThread(function()
                if S.panel ~= nil and not IsDestroyed(S.panel) and not S.answered then
                    pcall(Build)
                    local myToken = S.token
                    ForkThread(function() ClockThread(myToken) end)
                    pcall(OnTick)
                end
            end)
        end)

    local sub = Text(plate, 'Permanent. One choice for the whole game.', 12, 'Arial', COL.muted, 2)
    LayoutHelpers.LayoutFor(sub)
        :Left(function() return plate.Left() + P(L.PAD) end)
        :Top(function() return title.Bottom() + P(3) end)

    S.clock = Text(plate, '', 13, 'Arial Bold', COL.timer, 2)
    local clock = S.clock
    LayoutHelpers.LayoutFor(clock)
        :Left(function() return plate.Right() - P(L.PAD) - clock.Width() end)
        :Top(function() return plate.Top() + math.floor((P(L.HEAD_H) - clock.Height()) * 0.5) end)
    K.Icon(Track, plate, 2, 'ico_clock', 14,
        function() return clock.Left() - P(20) end,
        function() return plate.Top() + P(23) end)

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
    fill:SetSolidColor(K.VARIANT.CLASS.col)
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
        BuildCard(plate, off.classes[i], models[i], i, army, leftOff, cardsTop, cardW, cardH)
    end

    -- Arm after a beat. A longer guard than the card panel's, because a class
    -- cannot be undone and there is no next offer to correct it on. See
    -- ClassClickGuardSeconds in data/config.lua.
    S.armed = false
    S.token = S.token + 1
    local myToken = S.token
    ForkThread(function()
        WaitSeconds(CONFIG.ClassClickGuardSeconds or 0.6)
        if S.token == myToken then S.armed = true end
    end)
end

-- =====================================================================
-- Classic look
-- =====================================================================
--
-- The original class window, kept as it was for players who prefer it.
-- Chosen with the "Classic look" toggle in the stat panel (kit.GetClassic).
-- Only the names changed so it can sit beside the new one.

local LC = {
    CARD_W = 300,
    CARD_H = 260,
    GAP    = 18,
    PAD    = 28,
    HEAD   = 72,
    GLOW   = 5,
}

-- One colour for every class, because a class has no rarity: the glow exists
-- to match the card panel's look, not to grade them against each other.
local ACCENT = 'ff58a6ff'

local Wrap = K.Wrap

local function BuildCardClassic(plate, cls, index, army, leftOff, topOff, cardW)
    cardW = cardW or LC.CARD_W
    local g = LC.GLOW

    -- The glow sits behind the card, same construction as a rarity glow.
    local glow = Track(Bitmap(plate))
    glow:SetSolidColor(ACCENT)
    glow:DisableHitTest()
    glow:SetAlpha(0.75, false)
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
            SendPick(army, _index)
        end
        return true
    end

    local strip = Track(Bitmap(body))
    strip:SetSolidColor(ACCENT)
    strip:DisableHitTest()
    LayoutHelpers.LayoutFor(strip)
        :Left(function() return body.Left() end)
        :Top(function() return body.Top() end)
        :Width(cardW):Height(26)
        :Over(body, 303)

    local st = Track(UIUtil.CreateText(body, 'CLASS', 13, 'Arial Black', true))
    st:SetColor('ff101014')
    st:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(st, body)
    LayoutHelpers.LayoutFor(st):Top(function() return body.Top() + 6 end):Over(body, 304)

    -- Names such as "Archivist: Command" are long, so they wrap rather than
    -- running off the edge of the card.
    local prev = nil
    local nameLines = Wrap(cls.name or '?', 20)
    local maxName = 2
    if table.getn(nameLines) < maxName then maxName = table.getn(nameLines) end
    for i = 1, maxName do
        local t = Track(UIUtil.CreateText(body, nameLines[i], 19, 'Arial Bold', true))
        t:SetColor(ACCENT)
        t:SetDropShadow(true)
        t:DisableHitTest()
        local _p = prev
        LayoutHelpers.AtHorizontalCenterIn(t, body)
        LayoutHelpers.LayoutFor(t)
            :Top(function()
                if _p == nil then return body.Top() + 36 end
                return _p.Bottom() + 2
            end)
            :Over(body, 304)
        prev = t
    end

    local desc = Wrap(cls.desc or '', 30)
    local maxD = 8
    if table.getn(desc) < maxD then maxD = table.getn(desc) end
    for i = 1, maxD do
        local t = Track(UIUtil.CreateText(body, desc[i], 13, 'Arial', true))
        t:SetColor('ffc4c4d0')
        t:DisableHitTest()
        local _p = prev
        LayoutHelpers.AtHorizontalCenterIn(t, body)
        LayoutHelpers.LayoutFor(t)
            :Top(function() return _p.Bottom() + 4 end)
            :Over(body, 304)
        prev = t
    end
end

local function BuildClassic()
    local off, army = MyOffer()
    if off == nil or off.classes == nil then return end
    local n = table.getn(off.classes)
    if n == 0 then return end

    Clear()
    S.classic = true

    local frame = GetFrame(0)

    -- Cards narrow as the count rises so five of them still fit a 1600 wide
    -- screen. At full width five would come to 1628 and run off the edge.
    local cardW = LC.CARD_W
    if n >= 5 then cardW = 250
    elseif n == 4 then cardW = 276 end

    local w = LC.PAD * 2 + n * cardW + (n - 1) * LC.GAP
    local h = LC.HEAD + LC.CARD_H + LC.PAD

    -- Sized with LayoutFor Width/Height rather than SetDimensions, matching the
    -- card panel exactly. That is the pattern already proven to lay out
    -- correctly at every UI scale in this mod.
    local plate = Bitmap(frame)
    plate:SetSolidColor('f00b0b10')
    LayoutHelpers.AtCenterIn(plate, frame)
    LayoutHelpers.LayoutFor(plate):Width(w):Height(h)
    plate.Depth:Set(function() return frame.Depth() + 300 end)
    -- The plate must not intercept clicks meant for the cards sitting on it.
    plate:DisableHitTest()
    S.panel = plate

    local title = Track(UIUtil.CreateText(plate, 'CHOOSE YOUR CLASS', 22, 'Arial Black', true))
    title:SetColor(ACCENT)
    title:SetDropShadow(true)
    title:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(title, plate)
    LayoutHelpers.LayoutFor(title):Top(function() return plate.Top() + 14 end):Over(plate, 303)

    local sub = Track(UIUtil.CreateText(plate,
        'Permanent. One choice for the whole game.', 13, 'Arial', true))
    sub:SetColor('ff8a8a98')
    sub:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(sub, plate)
    LayoutHelpers.LayoutFor(sub):Top(function() return plate.Top() + 36 end):Over(plate, 303)

    for i = 1, n do
        local leftOff = LC.PAD + (i - 1) * (cardW + LC.GAP)
        BuildCardClassic(plate, off.classes[i], i, army, leftOff, LC.HEAD, cardW)
    end

    -- Arm after a beat. A longer guard than the card panel's, because a class
    -- cannot be undone and there is no next offer to correct it on.
    S.armed = false
    S.token = S.token + 1
    local myToken = S.token
    ForkThread(function()
        WaitSeconds(CONFIG.ClassClickGuardSeconds or 0.6)
        if S.token == myToken then S.armed = true end
    end)

    -- Countdown, same wording as the card panel. The offer closes itself after
    -- 30 seconds so it can never still be open when the first cards arrive.
    S.clock = Track(UIUtil.CreateText(plate, '', 14, 'Arial Bold', true))
    S.clock:SetColor('ffbbbbcc')
    S.clock:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(S.clock, plate)
    LayoutHelpers.LayoutFor(S.clock)
        :Top(function() return plate.Bottom() - 18 end)
        :Over(plate, 303)
end

Build = function()
    if K.GetClassic() then BuildClassic() else BuildClean() end
end

-- The clock reads the SIM's own deadline against the SIM's own clock.
--
-- GetGameTimeSeconds is an engine global (engine/Core.lua:213) and is readable
-- from the UI, which is how FA's own notify overlay does it. Reading it here
-- means the number is right between publishes, and it stalls when the sim
-- stalls, which is what it should do: the deadline is in game seconds and does
-- not advance while the sim is paused. The bar shows the time left as a share
-- of what was left when the window opened.
function OnTick()
    if S.clock == nil or IsDestroyed(S.clock) then return end
    local off = MyOffer()
    if off == nil or off.ends == nil then return end
    local left = 0
    pcall(function()
        left = math.floor((off.ends or 0) - GetGameTimeSeconds() + 0.5)
    end)
    if left < 0 then left = 0 end
    if S.total == nil or left > S.total then S.total = left end
    if S.classic then
        S.clock:SetText('Choose within ' .. tostring(left)
                        .. 's, or the first is taken for you')
    elseif left > 0 then
        S.clock:SetText(tostring(left) .. 's')
    else
        S.clock:SetText('Picking...')
    end
    if S.barFill ~= nil and not IsDestroyed(S.barFill) and S.total ~= nil and S.total > 0 then
        local frac = left / S.total
        S.barFill.Width:Set(math.floor(S.barTrack.Width() * frac))
    end
end

-- Token guarded, so a rebuilt panel can never leave an older thread writing
-- into a control that has been destroyed and replaced.
ClockThread = function(myToken)
    while S.token == myToken do
        if S.clock == nil or IsDestroyed(S.clock) then return end
        pcall(OnTick)
        WaitSeconds(0.5)
    end
end

-- Called from hook/lua/UserSync.lua, every tick while an offer is pending.
function StoreOffers(data)
    S.offers = data
    local off = MyOffer()

    if off == nil then
        -- The offer is gone, so the sim has caught up. Safe to accept a new one
        -- again, though in practice there is only ever one class offer a game.
        S.answered = false
        if S.panel ~= nil then Clear() end
        return
    end

    -- Already answered, the sim just has not cleared it yet.
    if S.answered then
        if S.panel ~= nil then Clear() end
        return
    end

    if S.panel == nil or IsDestroyed(S.panel) then
        pcall(Build)
        -- One thread per built panel, superseded by the token bump in Clear.
        local myToken = S.token
        ForkThread(function() ClockThread(myToken) end)
    end
    pcall(OnTick)
end

function Reset()
    Clear()
    S.offers = nil
    S.answered = false
end

-- The look was switched in the stat panel: redraw an open class offer in the
-- other look.
function Restyle()
    if S.panel == nil or IsDestroyed(S.panel) or S.answered then return end
    pcall(Build)
    local myToken = S.token
    ForkThread(function() ClockThread(myToken) end)
    pcall(OnTick)
end

rawset(_G, 'RLX_ClassPanel', {
    StoreOffers = StoreOffers,
    OnTick      = OnTick,
    Reset       = Reset,
    Restyle     = Restyle,
})
