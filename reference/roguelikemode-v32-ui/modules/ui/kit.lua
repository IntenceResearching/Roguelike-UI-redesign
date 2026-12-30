-- =====================================================================
-- Roguelike Mode - UI kit for the clean-style offer and class panels.
--
-- Rounded boxes, hover glow and pill chips, built from small textures in
-- /textures/ui plus solid-colour strips. Only the corners, the glow and the
-- pill ends are textures: straight edges and fills are solid bitmaps, so a box
-- can be any size without stretching a rounded corner.
--
-- Every offset inside a layout function goes through P(), because FA scales a
-- plain number given to Width/Height by the UI scale but takes a function's
-- result as raw pixels. Mixing the two puts pieces in the wrong place at any
-- UI scale other than 1.
--
-- Every piece has hit testing disabled. The caller puts one hit-testing
-- control underneath (the card root) and it receives every click and hover.
-- =====================================================================

local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap        = import('/lua/maui/bitmap.lua').Bitmap
local UIUtil        = import('/lua/ui/uiutil.lua')
local Prefs         = import('/lua/user/prefs.lua')

TEX = '/mods/roguelikemode/textures/ui/'

-- Shared colours, so the two panels cannot drift apart.
COL = {
    plateFill  = 'f50f1117',
    plateLine  = 'ff262a36',
    cardFill   = 'ff171a23',
    divider    = 'ff262a36',
    title      = 'fff0f0f4',
    name       = 'fff2f2f6',
    chipText   = 'ffd8dbe3',
    muted      = 'ff9a9eae',
    timer      = 'ffc9ccd6',
    good       = 'ff67dd7a',
    bad        = 'ffef7b7b',
    plain      = 'ffe4e4ec',
    classLine  = 'ff58a6ff',
    track      = 'ff222634',
    chipCat    = 'ff232733',
    reroll     = 'ffffe08a',
    off        = 'ff707070',
    dupText    = 'ff88ccff',
}

-- The texture name and colours of each card look. `col` is the accent, `line`
-- the resting border (the accent at 45 percent over the card), `chip` the
-- rarity pill (the accent at 14 percent). Matches textures/ui exactly; the
-- textures were drawn from these same numbers.
VARIANT = {
    COMMON    = { key = 'common',    col = 'ff9aa0a6', line = 'ff52565e', chip = 'ff292d35' },
    UNCOMMON  = { key = 'uncommon',  col = 'ff44cc55', line = 'ff2b6a3a', chip = 'ff1d332a' },
    RARE      = { key = 'rare',      col = 'ff3399ff', line = 'ff245386', chip = 'ff1b2c42' },
    LEGENDARY = { key = 'legendary', col = 'ffff9a1f', line = 'ff7f5421', chip = 'ff372c22' },
    WILD      = { key = 'wild',      col = 'ff8a8a98', line = 'ff4b4c58', chip = 'ff272a33' },
    CLASS     = { key = 'class',     col = 'ff58a6ff', line = 'ff345986', chip = 'ff202e42' },
}

-- ---------------------------------------------------------------------
-- Size
-- ---------------------------------------------------------------------
--
-- The player's own size for the card and class windows, on top of FA's UI
-- scale. Everything in both windows goes through P() and FontSize(), so this
-- one number makes every box, texture, icon and line of text bigger together.
-- Changed with the - and + in either window's header and kept in the game
-- profile, so it carries over to the next game.
local SCALE_PREF = 'RoguelikePickScale'
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.8, 2.0, 0.1
local userScale = nil

function GetScale()
    if userScale == nil then
        userScale = 1
        pcall(function()
            local v = Prefs.GetFromCurrentProfile(SCALE_PREF)
            if type(v) == 'number' and v >= SCALE_MIN and v <= SCALE_MAX then userScale = v end
        end)
    end
    return userScale
end

-- Moves the size one step up (dir 1) or down (dir -1). Returns true if it
-- changed, so the caller knows to rebuild.
function StepScale(dir)
    local cur = GetScale()
    -- whole tenths, so repeated steps never drift to 1.2999
    local n = math.floor(cur * 10 + 0.5) + dir
    local v = n / 10
    if v < SCALE_MIN then v = SCALE_MIN end
    if v > SCALE_MAX then v = SCALE_MAX end
    if v == cur then return false end
    userScale = v
    pcall(function()
        Prefs.SetToCurrentProfile(SCALE_PREF, v)
        -- SetToCurrentProfile only changes the table in memory; FA pairs it
        -- with this everywhere it saves a profile value itself.
        SavePreferences()
    end)
    return true
end

-- New or classic look for the card and class windows. A per player choice,
-- set from the stat panel and kept in the game profile like the size.
local LOOK_PREF = 'RoguelikeClassicUI'
local classic = nil

function GetClassic()
    if classic == nil then
        classic = false
        pcall(function()
            classic = (Prefs.GetFromCurrentProfile(LOOK_PREF) == 1)
        end)
    end
    return classic
end

function SetClassic(on)
    classic = on and true or false
    pcall(function()
        Prefs.SetToCurrentProfile(LOOK_PREF, classic and 1 or 0)
        SavePreferences()
    end)
end

-- Logical pixels to screen pixels: FA's UI scale times the player's size.
function P(n) return LayoutHelpers.ScaleNumber(n * GetScale()) end

-- A font size at the player's size. CreateText applies FA's UI scale itself.
function FontSize(n) return math.floor(n * GetScale() + 0.5) end

-- One solid strip. l, t, w, h are functions returning raw pixels.
local function Strip(track, parent, depth, col, l, t, w, h)
    local b = track(Bitmap(parent))
    b:SetSolidColor(col)
    b:DisableHitTest()
    LayoutHelpers.LayoutFor(b):Left(l):Top(t):Width(w):Height(h):Over(parent, depth)
    return b
end

local function Piece(track, parent, depth, file, l, t, w, h)
    local b = track(Bitmap(parent))
    b:SetTexture(TEX .. file .. '.png')
    b:DisableHitTest()
    LayoutHelpers.LayoutFor(b):Left(l):Top(t):Width(w):Height(h):Over(parent, depth)
    return b
end

-- A rounded box covering `root`.
--   spec.pre    texture prefix, e.g. 'card_rare_n_'
--   spec.r      corner radius (logical px)
--   spec.bw     border width
--   spec.fill   fill colour, spec.line border colour
--   spec.bar    optional accent bar across the top, spec.barH tall
-- Returns the list of bitmaps so the caller can show or hide the box whole.
function Box(track, parent, root, spec, depth)
    local r, bw = spec.r or 8, spec.bw or 1
    local barH = 0
    if spec.bar ~= nil then barH = spec.barH or 3 end
    local parts = {}
    local function Add(c) table.insert(parts, c) ; return c end

    local function R() return P(r) end
    Add(Piece(track, parent, depth, spec.pre .. 'tl',
        function() return root.Left() end, function() return root.Top() end, R, R))
    Add(Piece(track, parent, depth, spec.pre .. 'tr',
        function() return root.Right() - P(r) end, function() return root.Top() end, R, R))
    Add(Piece(track, parent, depth, spec.pre .. 'bl',
        function() return root.Left() end, function() return root.Bottom() - P(r) end, R, R))
    Add(Piece(track, parent, depth, spec.pre .. 'br',
        function() return root.Right() - P(r) end, function() return root.Bottom() - P(r) end, R, R))

    local function InnerW() return root.Width() - P(r) * 2 end
    local function InnerH() return root.Height() - P(r) * 2 end
    local function BW() return P(bw) end

    -- border
    Add(Strip(track, parent, depth, spec.line,
        function() return root.Left() + P(r) end, function() return root.Top() end, InnerW, BW))
    Add(Strip(track, parent, depth, spec.line,
        function() return root.Left() + P(r) end, function() return root.Bottom() - P(bw) end, InnerW, BW))
    Add(Strip(track, parent, depth, spec.line,
        function() return root.Left() end, function() return root.Top() + P(r) end, BW, InnerH))
    Add(Strip(track, parent, depth, spec.line,
        function() return root.Right() - P(bw) end, function() return root.Top() + P(r) end, BW, InnerH))

    -- fill: the middle band full width, then the bands between the corners
    Add(Strip(track, parent, depth, spec.fill,
        function() return root.Left() + P(bw) end, function() return root.Top() + P(r) end,
        function() return root.Width() - P(bw) * 2 end, InnerH))
    Add(Strip(track, parent, depth, spec.fill,
        function() return root.Left() + P(r) end, function() return root.Top() + P(bw + barH) end,
        InnerW, function() return P(r) - P(bw + barH) end))
    Add(Strip(track, parent, depth, spec.fill,
        function() return root.Left() + P(r) end, function() return root.Bottom() - P(r) end,
        InnerW, function() return P(r) - P(bw) end))

    if barH > 0 then
        Add(Strip(track, parent, depth, spec.bar,
            function() return root.Left() + P(r) end, function() return root.Top() + P(bw) end,
            -- measured as the gap between two scaled offsets, so at UI scales
            -- like 1.5 the bar meets the fill below it with no seam
            InnerW, function() return P(bw + barH) - P(bw) end))
    end
    return parts
end

-- The soft glow around a hovered card. G deep, matching the textures.
function Glow(track, parent, root, key, depth)
    local G, r = 24, 8
    local pre = 'glow_' .. key .. '_'
    local parts = {}
    local function Add(c) table.insert(parts, c) ; return c end
    local function C() return P(G + r) end
    local function GG() return P(G) end
    Add(Piece(track, parent, depth, pre .. 'tl',
        function() return root.Left() - P(G) end, function() return root.Top() - P(G) end, C, C))
    Add(Piece(track, parent, depth, pre .. 'tr',
        function() return root.Right() - P(r) end, function() return root.Top() - P(G) end, C, C))
    Add(Piece(track, parent, depth, pre .. 'bl',
        function() return root.Left() - P(G) end, function() return root.Bottom() - P(r) end, C, C))
    Add(Piece(track, parent, depth, pre .. 'br',
        function() return root.Right() - P(r) end, function() return root.Bottom() - P(r) end, C, C))
    Add(Piece(track, parent, depth, pre .. 't',
        function() return root.Left() + P(r) end, function() return root.Top() - P(G) end,
        function() return root.Width() - P(r) * 2 end, GG))
    Add(Piece(track, parent, depth, pre .. 'b',
        function() return root.Left() + P(r) end, function() return root.Bottom() end,
        function() return root.Width() - P(r) * 2 end, GG))
    Add(Piece(track, parent, depth, pre .. 'l',
        function() return root.Left() - P(G) end, function() return root.Top() + P(r) end,
        GG, function() return root.Height() - P(r) * 2 end))
    Add(Piece(track, parent, depth, pre .. 'r',
        function() return root.Right() end, function() return root.Top() + P(r) end,
        GG, function() return root.Height() - P(r) * 2 end))
    return parts
end

-- A 20 tall pill. `left` and `top` are functions giving its top left corner in
-- raw pixels, `inner` a function giving the raw width of what sits inside it.
-- The content goes 8 logical pixels in from the left end.
function Pill(track, parent, depth, capPre, fill, left, top, inner)
    local parts = {}
    local function H() return P(20) end
    local function Cap() return P(10) end
    local l = Piece(track, parent, depth, capPre .. 'l', left, top, Cap, H)
    table.insert(parts, l)
    table.insert(parts, Strip(track, parent, depth, fill,
        function() return l.Right() end, top,
        function() return inner() + P(16) - P(20) end, H))
    table.insert(parts, Piece(track, parent, depth, capPre .. 'r',
        function() return l.Right() + inner() + P(16) - P(20) end, top, Cap, H))
    return parts
end

-- Total raw width of a pill around content `inner` wide.
function PillWidth(inner) return inner + P(16) end

-- A small icon from textures/ui.
function Icon(track, parent, depth, file, size, left, top)
    return Piece(track, parent, depth, file, left, top,
        function() return P(size) end, function() return P(size) end)
end

function ShowAll(list, on)
    for i = 1, table.getn(list or {}) do
        local c = list[i]
        if c ~= nil and not IsDestroyed(c) then
            if on then c:Show() else c:Hide() end
        end
    end
end

-- Manual word wrap. No gfind, no % patterns.
function Wrap(text, maxChars)
    local lines, cur, word = {}, '', ''
    local function FlushWord()
        if word == '' then return end
        if cur == '' then
            cur = word
        elseif string.len(cur) + 1 + string.len(word) <= maxChars then
            cur = cur .. ' ' .. word
        else
            table.insert(lines, cur)
            cur = word
        end
        word = ''
    end
    for i = 1, string.len(text or '') do
        local ch = string.sub(text, i, i)
        if ch == ' ' then FlushWord() else word = word .. ch end
    end
    FlushWord()
    if cur ~= '' then table.insert(lines, cur) end
    return lines
end

-- The - 100% + control in a window header. `left` and `top` are functions in
-- raw pixels; `onChange` runs after the size has moved, and should rebuild the
-- window. Returns the + button, so the caller can place things after it.
function ScaleControl(track, parent, depth, left, top, onChange)
    local function Button(glyph, x, dir)
        local b = track(Bitmap(parent))
        b:SetSolidColor('00000000')
        LayoutHelpers.LayoutFor(b):Left(x):Top(top)
            :Width(function() return P(22) end):Height(function() return P(22) end)
            :Over(parent, depth)
        local n = Box(track, parent, b, { pre = 'btn_reroll_', r = 6, bw = 1,
                                          fill = 'ff1c1f29', line = 'ff3a3f4e' }, depth + 1)
        local h = Box(track, parent, b, { pre = 'btn_reroll_h_', r = 6, bw = 1,
                                          fill = 'ff262a37', line = 'ff4d5468' }, depth + 1)
        ShowAll(h, false)
        local t = track(UIUtil.CreateText(parent, glyph, FontSize(14), 'Arial Bold', false))
        t:SetColor(COL.timer)
        t:DisableHitTest()
        LayoutHelpers.LayoutFor(t)
            :Left(function() return b.Left() + math.floor((b.Width() - t.Width()) * 0.5) end)
            :Top(function() return b.Top() + math.floor((b.Height() - t.Height()) * 0.5) end)
            :Over(parent, depth + 2)
        local _dir = dir
        b.HandleEvent = function(ctrl, event)
            if event.Type == 'MouseEnter' then
                ShowAll(h, true) ; ShowAll(n, false)
            elseif event.Type == 'MouseExit' then
                ShowAll(h, false) ; ShowAll(n, true)
            elseif event.Type == 'ButtonPress' and event.Modifiers.Left then
                if StepScale(_dir) and onChange ~= nil then onChange() end
            end
            return true
        end
        return b
    end

    local minus = Button('-', left, -1)
    local label = track(UIUtil.CreateText(parent, tostring(math.floor(GetScale() * 100 + 0.5)) .. '%',
                                          FontSize(11), 'Arial Bold', false))
    label:SetColor(COL.muted)
    label:DisableHitTest()
    LayoutHelpers.LayoutFor(label)
        :Left(function() return minus.Right() + P(6) end)
        :Top(function() return minus.Top() + math.floor((minus.Height() - label.Height()) * 0.5) end)
        :Over(parent, depth)
    local plus = Button('+', function() return label.Right() + P(6) end, 1)
    return plus
end
