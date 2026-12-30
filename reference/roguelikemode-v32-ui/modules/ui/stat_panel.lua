-- =====================================================================
-- Roguelike Mode - stat panel (UI side).
--
-- Draggable and resizable. Lists EVERY stat the mod is able to touch, not
-- just the ones you have improved, so a row sitting at "-" tells you the
-- stat exists and you have not picked it up yet. Air speed always reads
-- "n/a" because air is deliberately excluded from speed buffs.
--
-- Section headers are clickable to collapse. Clicking the title bar text
-- collapses the whole panel down to its header.
--
-- Fed from Sync.RLX.Stats and Sync.RLX.Tick through UserSync.
--
-- FA Lua constraints respected: no %, no #, no goto, no closure capture of
-- for-loop variables.
-- =====================================================================

local UIUtil        = import('/lua/ui/uiutil.lua')
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap        = import('/lua/maui/bitmap.lua').Bitmap
local Dragger       = import('/lua/maui/dragger.lua').Dragger
local Prefs         = import('/lua/user/prefs.lua')
local K             = import('/mods/roguelikemode/modules/ui/kit.lua')

-- Layout constants (pre-scale pixels)
local L = {
    MIN_W  = 200,
    MIN_H  = 60,
    PAD    = 8,
    HEAD_H = 22,
    CLASS_H = 16,   -- the class strip under the header
    GRIP   = 12,
    FONT_MIN = 8,
    FONT_MAX = 20,
}

local S = {
    panel     = nil,
    head      = nil,
    titleTx   = nil,
    classTx   = nil,
    classOpen = false,
    classRows = {},
    onlyBox   = nil,
    onlyTx    = nil,
    -- Default ON: the full stat list is very long, so only stats you have
    -- actually changed are shown until the player asks for everything.
    onlyMod   = true,
    lastArmy  = nil,
    focusTok  = 0,
    cdTx      = nil,
    grip      = nil,
    rows      = {},
    w         = 252,
    h         = 430,
    font      = 11,      -- adjustable with the - and + in the header
    collapsed = false,
    folded    = {},      -- section key -> true when collapsed
    stats     = nil,
    tick      = nil,
    sig       = nil,
}

-- The focused army's nickname, for the panel title. Observers and any case
-- where the army table cannot be read fall back to the mod name rather than
-- showing an empty bar.
local function PlayerName()
    local name = nil
    pcall(function()
        local army = GetFocusArmy()
        if army == nil or army == -1 then return end
        local t = GetArmiesTable()
        if t == nil or t.armiesTable == nil then return end
        local a = t.armiesTable[army]
        if a ~= nil then name = a.nickname end
    end)
    if name == nil or name == '' then return 'ROGUELIKE' end
    if string.len(name) > 14 then name = string.sub(name, 1, 14) end
    return name
end

-- Which rows each section shows. { label, kind, domain, stat }
-- kind: 'pct'  read stats.pct[domain][stat]
--       'bp'   read stats.bp[stat]
--       'na'   always shows n/a
--       'vet'  read stats.vet[domain]
--       'raw'  read a named scalar
local SECTIONS = {
    { key = 'LAND', title = 'LAND', rows = {
        { 'Health',           'pct', 'LAND', 'HEALTH' },
        { 'Damage',           'pct', 'LAND', 'DAMAGE' },
        { 'Range',            'pct', 'LAND', 'RANGE'  },
        { 'Speed',            'pct', 'LAND', 'SPEED'  },
        { 'Rate of fire',     'pct', 'LAND', 'ROF'    },
        { 'Splash radius',    'aoe', 'LAND', 'AOE'    },
        { 'Spawn veterancy',  'vet', 'LAND', nil       },
        { 'Build cost',       'cost','LAND', nil       },
    } },
    { key = 'AIR', title = 'AIR', rows = {
        { 'Health',           'pct', 'AIR', 'HEALTH' },
        { 'Damage',           'pct', 'AIR', 'DAMAGE' },
        { 'Range',            'pct', 'AIR', 'RANGE'  },
        { 'Speed',            'na',  'AIR', 'SPEED'  },
        { 'Rate of fire',     'pct', 'AIR', 'ROF'    },
        { 'Splash radius',    'aoe', 'AIR', 'AOE'    },
        { 'Spawn veterancy',  'vet', 'AIR', nil       },
        { 'Build cost',       'cost','AIR', nil       },
    } },
    { key = 'NAVY', title = 'NAVY', rows = {
        { 'Health',           'pct', 'NAVY', 'HEALTH' },
        { 'Damage',           'pct', 'NAVY', 'DAMAGE' },
        { 'Range',            'pct', 'NAVY', 'RANGE'  },
        { 'Speed',            'pct', 'NAVY', 'SPEED'  },
        { 'Rate of fire',     'pct', 'NAVY', 'ROF'    },
        { 'Splash radius',    'aoe', 'NAVY', 'AOE'    },
        { 'Spawn veterancy',  'vet', 'NAVY', nil       },
        { 'Build cost',       'cost','NAVY', nil       },
    } },
    { key = 'BASE', title = 'STRUCTURES', rows = {
        { 'Health (all)',       'pct', 'BASE', 'HEALTH' },
        { 'Damage',             'pct', 'BASE', 'DAMAGE' },
        { 'Range',              'pct', 'BASE', 'RANGE'  },
        { 'Rate of fire',       'pct', 'BASE', 'ROF'    },
        { 'Splash radius',      'aoe', 'BASE', 'AOE'    },
        { 'Build power',          'bp',  nil,  'ALL'      },
        { 'Build cost',           'cost','BASE', nil      },
    } },
    -- Shields ignore domains: they sit on 15 structures, 7 land units, the
    -- CZAR, the Continental, the Bulwark and the ACU upgrade, so they get a
    -- section of their own rather than a row inside each domain.
    { key = 'SHIELD', title = 'SHIELDS', rows = {
        { 'Strength',           'pct', 'SHIELD', 'STRENGTH' },
        { 'Regeneration',       'pct', 'SHIELD', 'REGEN'    },
        { 'Radius',             'pct', 'SHIELD', 'SIZE'     },
    } },
    { key = 'ECON', title = 'ECONOMY', rows = {
        { 'Mass production',    'pct', 'MASS',   'PRODUCTION' },
        { 'Energy production',  'pct', 'ENERGY', 'PRODUCTION' },
        { 'Mass income',        'raw', nil,      'income'     },
        { 'Mass granted total', 'raw', nil,      'massTotal'  },
    } },
    { key = 'REGEN', title = 'REGENERATION', rows = {
        { 'Flat',   'aoe', 'HEALTHREGEN', 'FLAT' },
        { 'Bonus',  'pct', 'HEALTHREGEN', 'PCT'  },
    } },
    { key = 'ACU', title = 'ACU', rows = {
        { 'Health',           'pct', 'ACU', 'HEALTH'     },
        { 'Damage',           'pct', 'ACU', 'DAMAGE'     },
        { 'Range',            'pct', 'ACU', 'RANGE'      },
        { 'Speed',            'pct', 'ACU', 'SPEED'      },
        { 'Rate of fire',     'pct', 'ACU', 'ROF'        },
        { 'Splash radius',    'aoe', 'ACU', 'AOE'        },
        { 'Build power',      'pct', 'ACU', 'BUILDPOWER' },
    } },
    -- SPECIAL also carries a DYNAMIC tail: everything a class does that cannot
    -- honestly be written as a percentage on a domain row, because it depends
    -- on what is being shot or on a subset of units. Those rows are appended in
    -- Render from stats.classfx, which the sim builds.
    { key = 'SPECIAL', title = 'SPECIAL', rows = {
        { 'Units spawned',        'raw', nil, 'spawned'   },
        { 'Mass to next pick',    'raw', nil, 'killline'  },
    } },
}

-- Row and section heights follow the font, otherwise bumping the text size
-- just makes the lines overlap. Declared after S so they capture it as an
-- upvalue rather than reaching for a global that strict mode would reject.
local function LineH() return S.font + 4 end
local function SecH()  return S.font + 7 end

-- ---------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------

local function Fmt1(v)
    local whole = math.floor(v)
    local frac = math.floor((v - whole) * 10 + 0.5)
    if frac >= 10 then whole = whole + 1 ; frac = 0 end
    if frac == 0 then return tostring(whole) end
    return tostring(whole) .. '.' .. tostring(frac)
end

local function PctText(v)
    if v == nil or (v > -0.0001 and v < 0.0001) then return '-', 'ff5a5a66' end
    if v < 0 then return '-' .. Fmt1(-v) .. '%', 'ffdd6b6b' end
    return '+' .. Fmt1(v) .. '%', 'ff67dd7a'
end

local function CellFor(row, st)
    local kind = row[2]

    if kind == 'na' then
        return 'n/a', 'ff4a4a55'
    end

    if st == nil then return '-', 'ff5a5a66' end

    -- A class effect the sim published. The text and the colour both come from
    -- the sim, so there is one place that decides what a class shows and the
    -- panel cannot drift away from it.
    if kind == 'fx' then
        local list = st.classfx
        if list == nil then return '-', 'ff5a5a66' end
        local e = list[row[4]]
        if e == nil then return '-', 'ff5a5a66' end
        return e[2], (e[3] or 'ffe4e4ec')
    end

    if kind == 'aoe' then
        local block = st.pct and st.pct[row[3]]
        local v = 0
        -- reads the row's own stat, not a hardcoded AOE, so the same
        -- absolute-value formatting works for flat regeneration too
        if block ~= nil then v = block[row[4]] or 0 end
        if v > -0.0001 and v < 0.0001 then return '-', 'ff5a5a66' end
        if v < 0 then return '-' .. Fmt1(-v), 'ffdd6b6b' end
        return '+' .. Fmt1(v), 'ff67dd7a'
    end

    -- Cost is the one stat where LOWER is better, so sign and colour are both
    -- inverted against every other row: a discount is a green negative, an
    -- increase a red positive. Net of the cost cards and the Large Buffs
    -- Increase Costs option.
    --
    -- The number is computed on the SIM and read straight from the sync. It
    -- used to be recalculated here from a hand written list of stats, which
    -- quietly fell out of step the moment that list changed on the sim side
    -- and made the row appear to work only sometimes.
    if kind == 'cost' then
        local net = st.cost and st.cost[row[3]]
        if net == nil then return '-', 'ff5a5a66' end
        if net > -0.05 and net < 0.05 then return '-', 'ff5a5a66' end
        if net < 0 then return '-' .. Fmt1(-net) .. '%', 'ff67dd7a' end
        return '+' .. Fmt1(net) .. '%', 'ffdd6b6b'
    end

    if kind == 'pct' then
        local block = st.pct and st.pct[row[3]]
        local v = 0
        if block ~= nil then v = block[row[4]] or 0 end
        return PctText(v)
    end

    if kind == 'bp' then
        local v = 0
        if st.bp ~= nil then v = st.bp[row[4]] or 0 end
        return PctText(v)
    end

    if kind == 'vet' then
        local v = 0
        if st.vet ~= nil then v = st.vet[row[3]] or 0 end
        if v <= 0 then return '-', 'ff5a5a66' end
        return '+' .. tostring(v), 'ff67dd7a'
    end

    -- raw scalars
    local f = row[4]
    if f == 'income' then
        local v = st.income or 0
        if v <= 0.0001 then return '-', 'ff5a5a66' end
        return '+' .. Fmt1(v) .. '/s', 'ff67dd7a'
    end
    if f == 'massTotal' then
        local v = st.massTotal or 0
        if v <= 0 then return '-', 'ff5a5a66' end
        return tostring(math.floor(v)), 'ffddcc77'
    end
    if f == 'spawned' then
        local v = st.spawned or 0
        if v <= 0 then return '-', 'ff5a5a66' end
        return tostring(math.floor(v)), 'ffddcc77'
    end
    if f == 'killline' then
        local t = S.tick
        -- 'n/a' rather than 'off': RowChanged treats it as not applicable, so
        -- the row is dropped from the panel entirely instead of taking up a
        -- line to say it is switched off.
        if t == nil or t.killsOn ~= 1 then return 'n/a', 'ff4a4a55' end
        local army = GetFocusArmy()
        local have, need = 0, 0
        if army ~= nil and army ~= -1 then
            if t.killHave ~= nil and t.killHave[army] ~= nil then have = t.killHave[army] end
            if t.killNeed ~= nil and t.killNeed[army] ~= nil then need = t.killNeed[army] end
        end
        if need <= 0 then return '-', 'ff5a5a66' end
        local col = 'ffbbbbcc'
        if have >= need then col = 'ff67dd7a' end
        return tostring(math.floor(have)) .. ' / ' .. tostring(math.floor(need)), col
    end

    return '-', 'ff5a5a66'
end

-- ---------------------------------------------------------------------
-- Rendering
-- ---------------------------------------------------------------------

-- Whether the lobby turned the class system on at all.
--
-- Read once from the scenario options rather than published, because it never
-- changes mid game and the panel is built before the first stats arrive.
local RLX_ClassOptRead = false
local RLX_ClassOpt     = true

-- Where the player last put this panel, kept between games.
--
-- FA's profile store is the same one the game's own options use, so it
-- survives a restart rather than just the session. Everything is wrapped:
-- a profile that has never seen these keys simply returns nil and the
-- built in defaults stand.
local RLX_PREF = 'RoguelikeStatPanel'

local function SavePlacement()
    pcall(function()
        if S.panel == nil or IsDestroyed(S.panel) then return end
        Prefs.SetToCurrentProfile(RLX_PREF, {
            x = math.floor(S.panel.Left()),
            y = math.floor(S.panel.Top()),
            w = math.floor(S.w),
            h = math.floor(S.h),
            f = S.font,
        })
        -- SetToCurrentProfile only updates the preference table in MEMORY.
        -- Without this flush the value is gone the moment the game closes,
        -- which is why the panel kept reverting between sessions. FA pairs
        -- these two everywhere it saves a profile value itself.
        SavePreferences()
    end)
end

local function LoadPlacement()
    local p = nil
    pcall(function() p = Prefs.GetFromCurrentProfile(RLX_PREF) end)
    if type(p) ~= 'table' then return nil end
    return p
end

local function ClassesEnabled()
    if not RLX_ClassOptRead then
        RLX_ClassOptRead = true
        pcall(function()
            local si = SessionGetScenarioInfo()
            local o = si and si.Options and si.Options.Roguelike_ClassMode
            RLX_ClassOpt = (tonumber(o) or 0) ~= 0
        end)
    end
    return RLX_ClassOpt
end

local function ClearRows()
    -- Never leave a confirmation floating over a panel that has gone.
    if S.confirm ~= nil and IsDestroyed(S.panel) then
        if not IsDestroyed(S.confirm) then S.confirm:Destroy() end
        S.confirm = nil
    end
    for i = 1, table.getn(S.rows) do
        local c = S.rows[i]
        if c ~= nil and not IsDestroyed(c) then
            pcall(function() c:Destroy() end)
        end
    end
    S.rows = {}
end

local Render   -- forward declaration

local function MakeSectionHeader(y, sec)
    local bar = Bitmap(S.panel)
    bar:SetSolidColor('ff20202a')
    LayoutHelpers.LayoutFor(bar)
        :Left(function() return S.panel.Left() + 1 end)
        :Top(function() return S.panel.Top() + y end)
        :Width(function() return S.panel.Width() - 2 end)
        :Height(SecH() - 2)
        :Over(S.panel, 2)
    table.insert(S.rows, bar)

    local mark = '-'
    if S.folded[sec.key] then mark = '+' end

    local t = UIUtil.CreateText(S.panel, mark .. ' ' .. sec.title, S.font, 'Arial Black', true)
    t:SetColor('ffffcc44')
    t:DisableHitTest()
    LayoutHelpers.LayoutFor(t)
        :Left(function() return S.panel.Left() + L.PAD end)
        :Top(function() return S.panel.Top() + y + 2 end)
        :Over(S.panel, 3)
    table.insert(S.rows, t)

    local _key = sec.key
    bar.HandleEvent = function(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            if S.folded[_key] then S.folded[_key] = nil else S.folded[_key] = true end
            S.sig = nil
            Render()
        end
        return true
    end
end

-- A row counts as changed when CellFor gives it a real value. Every unchanged
-- case in CellFor returns a bare dash, and 'n/a' marks a row that does not
-- apply at all, so both are filtered out together rather than duplicating the
-- rules here and letting the two drift apart.
local function RowChanged(row, st)
    local text = CellFor(row, st)
    return text ~= '-' and text ~= 'n/a'
end

local function MakeRow(y, row, st)
    local label = UIUtil.CreateText(S.panel, row[1], S.font, 'Arial', true)
    label:SetColor('ff9a9aa8')
    label:DisableHitTest()
    LayoutHelpers.LayoutFor(label)
        :Left(function() return S.panel.Left() + L.PAD + 4 end)
        :Top(function() return S.panel.Top() + y end)
        :Over(S.panel, 3)
    table.insert(S.rows, label)

    local text, color = CellFor(row, st)
    local val = UIUtil.CreateText(S.panel, text, S.font, 'Arial Bold', true)
    val:SetColor(color)
    val:DisableHitTest()
    LayoutHelpers.LayoutFor(val)
        :Right(function() return S.panel.Right() - L.PAD end)
        :Top(function() return S.panel.Top() + y end)
        :Over(S.panel, 3)
    table.insert(S.rows, val)
end

-- Reset Picks.
--
-- Red, and behind a confirmation, because it throws away everything you hold
-- and cannot be undone. Repeatable: each use costs one pick in the first 15
-- minutes and a fifth of your picks after that, so it needs no hard limit. The
-- refund is worked out on the sim and read from the sync.
--
-- Chained off the last row rather than pinned to a fixed offset: button art
-- scales with the user's UI resolution, and a fixed position leaves it hanging
-- outside the frame at another setting.
local function CloseConfirm()
    if S.confirm ~= nil and not IsDestroyed(S.confirm) then S.confirm:Destroy() end
    S.confirm = nil
end

local function ShowConfirm(spent, refund)
    CloseConfirm()

    local win = Bitmap(GetFrame(0))
    win:SetSolidColor('ff14141c')
    LayoutHelpers.AtCenterIn(win, GetFrame(0))
    LayoutHelpers.LayoutFor(win):Width(340):Height(180):Over(GetFrame(0), 60)
    S.confirm = win

    local edge = Bitmap(win)
    edge:SetSolidColor('ffdd6b6b')
    edge:DisableHitTest()
    LayoutHelpers.LayoutFor(edge)
        :Left(function() return win.Left() end)
        :Right(function() return win.Right() end)
        :Top(function() return win.Top() end)
        :Height(2):Over(win, 1)

    local title = UIUtil.CreateText(win, 'Reset ALL your picks?', 14, 'Arial Bold', true)
    title:SetColor('ffdd6b6b')
    title:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(title, win)
    LayoutHelpers.LayoutFor(title):Top(function() return win.Top() + 14 end):Over(win, 3)

    local body = {
        'Every stat you have gained will be removed.',
        'You have picked ' .. tostring(spent) .. ' cards and will get',
        tostring(refund) .. ' new picks, one after another.',
        'Your class is kept. You may do this again later.',
    }
    local prev = title
    for i = 1, table.getn(body) do
        local t = UIUtil.CreateText(win, body[i], 11, 'Arial', true)
        t:SetColor('ffbbbbcc')
        t:DisableHitTest()
        local anchorC = prev
        LayoutHelpers.AtHorizontalCenterIn(t, win)
        LayoutHelpers.LayoutFor(t)
            :Top(function() return anchorC.Bottom() + 6 end):Over(win, 3)
        prev = t
    end

    local last = prev
    local yes = UIUtil.CreateButtonWithDropshadow(win, '/BUTTON/medium/', '')
    LayoutHelpers.LayoutFor(yes)
        :Left(function() return win.Left() + 30 end)
        :Top(function() return last.Bottom() + 12 end)
        :Over(win, 4)
    local yesT = UIUtil.CreateText(yes, 'Yes, reset', 12, 'Arial Bold', true)
    yesT:SetColor('ffdd6b6b')
    yesT:DisableHitTest()
    LayoutHelpers.AtCenterIn(yesT, yes)
    LayoutHelpers.DepthOverParent(yesT, yes, 5)
    yes.OnClick = function()
        local army = GetFocusArmy()
        if army ~= nil and army >= 1 then
            SimCallback({ Func = 'RLX_ResetPicks', Args = { army = army } })
        end
        CloseConfirm()
    end

    local no = UIUtil.CreateButtonWithDropshadow(win, '/BUTTON/medium/', '')
    LayoutHelpers.LayoutFor(no)
        :Right(function() return win.Right() - 30 end)
        :Top(function() return last.Bottom() + 12 end)
        :Over(win, 4)
    local noT = UIUtil.CreateText(no, 'Cancel', 12, 'Arial Bold', true)
    noT:SetColor('ffbbbbcc')
    noT:DisableHitTest()
    LayoutHelpers.AtCenterIn(noT, no)
    LayoutHelpers.DepthOverParent(noT, no, 5)
    no.OnClick = function() CloseConfirm() end

    -- Fit the frame to the buttons rather than trusting the fixed height above.
    LayoutHelpers.LayoutFor(win):Bottom(function() return yes.Bottom() + 14 end)
end

-- Autopick toggle. Sits above Reset picks, bottom left.
--
-- The state is a plain global read by the offer panel. It is a client
-- preference and never reaches the sim, so ticking it changes nothing for
-- anyone else in the game.
--
-- Session only, deliberately: it starts unchecked every game, so nobody can
-- lose a game's worth of cards to a box they ticked last week and forgot.
function BuildAutoPick(clippedNow, resetShown)
    local on = rawget(_G, 'RLX_AutoPick') == true
    -- Above Reset picks when that is there, otherwise the bottom row itself.
    local base = clippedNow and 20 or 6
    local lift = resetShown and (base + 18) or base

    local box = Bitmap(S.panel)
    box:SetSolidColor(on and 'ff67dd7a' or 'ff2a2a36')
    LayoutHelpers.SetWidth(box, 10)
    LayoutHelpers.SetHeight(box, 10)
    LayoutHelpers.LayoutFor(box)
        :Left(function() return S.panel.Left() + L.PAD end)
        :Bottom(function() return S.panel.Bottom() - lift end)
        :Over(S.panel, 6)
    table.insert(S.rows, box)

    local t = UIUtil.CreateText(S.panel, 'Autopick', 11, 'Arial', true)
    t:SetColor(on and 'ff67dd7a' or 'ff8a8a9a')
    LayoutHelpers.LayoutFor(t)
        :Left(function() return box.Right() + 6 end)
        :Bottom(function() return S.panel.Bottom() - lift + 2 end)
        :Over(S.panel, 6)
    table.insert(S.rows, t)

    local tip = nil
    local function Toggle()
        local now = rawget(_G, 'RLX_AutoPick') ~= true
        rawset(_G, 'RLX_AutoPick', now)
        -- Turning it ON answers any window already open, so the player is not
        -- left staring at the very popup they just asked not to see.
        if now then
            pcall(function()
                local op = import('/mods/roguelikemode/modules/ui/offer_panel.lua')
                if op ~= nil and op.RLX_AutoPickNow ~= nil then op.RLX_AutoPickNow() end
            end)
        end
        S.sig = nil
        Render()
    end

    local function Hover(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            Toggle()
            return true
        end
        if event.Type == 'MouseEnter' then
            if tip == nil then
                -- Two lines. One would run off a 252 wide panel, and the
                -- panel is resizable down to 200.
                tip = {}
                local msg = { 'Automatically picks the highest',
                              'rarity option. You will not see',
                              'the pick window.' }
                for li = 1, table.getn(msg) do
                    local _li = li
                    local ln = UIUtil.CreateText(S.panel, msg[_li], 10, 'Arial', true)
                    ln:SetColor('ffbbbbcc')
                    ln:DisableHitTest()
                    LayoutHelpers.LayoutFor(ln)
                        :Left(function() return S.panel.Left() + L.PAD end)
                        :Bottom(function() return box.Top() - 2 - (3 - _li) * 12 end)
                        :Over(S.panel, 8)
                    table.insert(S.rows, ln)
                    table.insert(tip, ln)
                end
            end
        end
        if event.Type == 'MouseExit' then
            if tip ~= nil then
                for li = 1, table.getn(tip) do
                    if not IsDestroyed(tip[li]) then tip[li]:Destroy() end
                end
            end
            tip = nil
        end
        return false
    end

    box.HandleEvent = Hover
    t.HandleEvent   = Hover
    return t
end

-- Classic look toggle, on the Autopick row to its right. Switches the card and
-- class windows between the new look and the original one, and redraws a
-- window that is already open. Kept in the game profile, so it carries over to
-- the next game (kit.GetClassic / SetClassic).
function BuildLookToggle(after, clippedNow, resetShown)
    if after == nil then return end
    local on = K.GetClassic()
    local base = clippedNow and 20 or 6
    local lift = resetShown and (base + 18) or base

    local box = Bitmap(S.panel)
    box:SetSolidColor(on and 'ff58a6ff' or 'ff2a2a36')
    LayoutHelpers.SetWidth(box, 10)
    LayoutHelpers.SetHeight(box, 10)
    LayoutHelpers.LayoutFor(box)
        :Left(function() return after.Right() + 14 end)
        :Bottom(function() return S.panel.Bottom() - lift end)
        :Over(S.panel, 6)
    table.insert(S.rows, box)

    local t = UIUtil.CreateText(S.panel, 'Classic look', 11, 'Arial', true)
    t:SetColor(on and 'ff58a6ff' or 'ff8a8a9a')
    LayoutHelpers.LayoutFor(t)
        :Left(function() return box.Right() + 6 end)
        :Bottom(function() return S.panel.Bottom() - lift + 2 end)
        :Over(S.panel, 6)
    table.insert(S.rows, t)

    local function Click(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            K.SetClassic(not K.GetClassic())
            S.sig = nil
            Render()
            -- Redrawn on the next frame, not inside this click.
            ForkThread(function()
                pcall(function()
                    import('/mods/roguelikemode/modules/ui/offer_panel.lua').Restyle()
                end)
                pcall(function()
                    local cp = rawget(_G, 'RLX_ClassPanel')
                    if cp ~= nil and cp.Restyle ~= nil then cp.Restyle() end
                end)
            end)
            return true
        end
        return false
    end
    box.HandleEvent = Click
    t.HandleEvent   = Click
end

-- Returns true when it actually drew, so BuildAutoPick knows whether to sit
-- above it or take the bottom row itself.
function BuildResetButton(st, clippedNow)
    if st == nil then return false end
    if (st.picks or 0) <= 0 then return false end

    local spent  = st.picks or 0
    local refund = st.refund or 0
    -- Nothing to refund means nothing to offer, so the control is not shown
    -- at all.
    if refund < 1 then return false end

    local running = (st.resetting or 0) == 1

    local label, col = 'Reset picks', 'ffdd6b6b'
    if running then
        label = 'Repicking (' .. tostring(st.owed or 0) .. ' left)'
        col   = 'ffbbbbcc'
    end

    -- Plain text at the bottom left, styled like the class line rather than a
    -- control. Button art is large, scales with UI resolution and made the
    -- panel look like it ended in a dialog.
    --
    -- Sits ABOVE the "drag the corner" hint. Both were pinned to the panel
    -- bottom, so when the list was clipped the two drew on top of each other.
    local lift = 6
    if clippedNow then lift = 20 end
    local _lift = lift
    local t = UIUtil.CreateText(S.panel, label, 11, 'Arial Bold', true)
    t:SetColor(col)
    LayoutHelpers.LayoutFor(t)
        :Left(function() return S.panel.Left() + L.PAD end)
        :Bottom(function() return S.panel.Bottom() - _lift end)
        :Over(S.panel, 6)
    table.insert(S.rows, t)

    if running then
        t:DisableHitTest()
        return true
    end

    t.HandleEvent = function(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            ShowConfirm(spent, refund)
            return true
        end
        -- Underline on hover, so it reads as something you can click.
        if event.Type == 'MouseEnter' then ctrl:SetColor('ffff9999') end
        if event.Type == 'MouseExit'  then ctrl:SetColor(col) end
        return false
    end
    return true
end

Render = function()
    if S.panel == nil or IsDestroyed(S.panel) then return end
    ClearRows()

    if S.collapsed then
        LayoutHelpers.SetHeight(S.panel, L.HEAD_H)
        if S.grip ~= nil and not IsDestroyed(S.grip) then S.grip:Hide() end
        return
    end

    if S.grip ~= nil and not IsDestroyed(S.grip) then S.grip:Show() end

    local st = nil
    local army = GetFocusArmy()
    if S.stats ~= nil and army ~= nil and army ~= -1 then st = S.stats[army] end

    if S.titleTx ~= nil and not IsDestroyed(S.titleTx) then
        S.titleTx:SetText(PlayerName())
    end

    if S.classTx ~= nil and not IsDestroyed(S.classTx) then
        local cls = nil
        local a = GetFocusArmy()
        if S.stats ~= nil and a ~= nil and a ~= -1 and S.stats[a] ~= nil then
            cls = S.stats[a].class
        end
        if not ClassesEnabled() then
            S.classTx:SetText('')
            S.classTx:DisableHitTest()
        elseif cls == nil or cls == '' then
            S.classTx:SetText('No class')
            S.classTx:SetColor('ff66667a')
        else
            S.classTx:SetText(cls .. '  [?]')
            S.classTx:SetColor('ff88ccff')
        end
    end

    -- Class description, shown under the strip when the name is clicked. Wrapped
    -- by hand because the panel has no wrapping text control.
    for i = 1, table.getn(S.classRows or {}) do
        local c = S.classRows[i]
        if c ~= nil and not IsDestroyed(c) then c:Destroy() end
    end
    S.classRows = {}

    local descY = 0
    if S.classOpen then
        local desc = nil
        local a2 = GetFocusArmy()
        if S.stats ~= nil and a2 ~= nil and a2 ~= -1 and S.stats[a2] ~= nil then
            desc = S.stats[a2].classDesc
        end
        if desc ~= nil and desc ~= '' then
            local words, cur, lines = {}, '', {}
            for w in string.gfind(desc, '%S+') do table.insert(words, w) end
            for i = 1, table.getn(words) do
                local nextCur = cur
                if cur == '' then nextCur = words[i] else nextCur = cur .. ' ' .. words[i] end
                if string.len(nextCur) > 38 then
                    table.insert(lines, cur)
                    cur = words[i]
                else
                    cur = nextCur
                end
            end
            if cur ~= '' then table.insert(lines, cur) end

            for i = 1, table.getn(lines) do
                local t = UIUtil.CreateText(S.panel, lines[i], 10, 'Arial', true)
                t:SetColor('ff8899aa')
                t:DisableHitTest()
                local _y = L.HEAD_H + L.CLASS_H + 2 + (i - 1) * 12
                LayoutHelpers.LayoutFor(t)
                    :Left(function() return S.panel.Left() + L.PAD + 4 end)
                    :Top(function() return S.panel.Top() + _y end)
                    :Over(S.panel, 4)
                table.insert(S.classRows, t)
            end
            descY = table.getn(lines) * 12 + 4
        end
    end

    local y = L.HEAD_H + L.CLASS_H + 4 + descY

    -- Room kept free at the bottom for Autopick, Reset picks and the "drag the
    -- corner" hint, so the last rows never draw underneath them. Same
    -- condition BuildResetButton uses to decide whether it appears.
    local resetWill = st ~= nil and (st.picks or 0) > 0
                      and (st.refund or 0) >= 1
    local footRoom = 6 + 14 + 14
    if resetWill then footRoom = footRoom + 18 end
    local limit = S.h - footRoom
    local clipped = false

    for si = 1, table.getn(SECTIONS) do
        local sec = SECTIONS[si]

        -- SPECIAL grows by whatever class effects the sim published. Built
        -- here rather than baked into SECTIONS because the list depends on the
        -- class, and there is no class until one is taken part way through
        -- the game.
        local rows = sec.rows
        if sec.key == 'SPECIAL' and st ~= nil and st.classfx ~= nil then
            rows = {}
            for ri = 1, table.getn(sec.rows) do
                table.insert(rows, sec.rows[ri])
            end
            for fi = 1, table.getn(st.classfx) do
                table.insert(rows, { st.classfx[fi][1], 'fx', nil, fi })
            end
        end

        -- The rows this section would actually draw. A row that does not
        -- APPLY is never drawn, filter or no filter: the kill counter in a
        -- game with kills switched off is not a stat sitting at zero, it does
        -- not exist. With "changed only" on, an unchanged row is not drawn
        -- either.
        local visible = {}
        for ri = 1, table.getn(rows) do
            local row = rows[ri]
            local show = (CellFor(row, st) ~= 'n/a')
            if show and S.onlyMod and not RowChanged(row, st) then show = false end
            if show then table.insert(visible, row) end
        end

        -- With "changed only" on, a section with nothing in it is left out
        -- entirely, header included. Ten empty headers were most of what made
        -- the panel look long and empty at the start of a game.
        if S.onlyMod and table.getn(visible) == 0 then
            -- skipped
        elseif y + SecH() > limit then
            clipped = true
        else
            MakeSectionHeader(y, sec)
            y = y + SecH()

            if not S.folded[sec.key] then
                for vi = 1, table.getn(visible) do
                    if y + LineH() > limit then
                        clipped = true
                    else
                        MakeRow(y, visible[vi], st)
                        y = y + LineH()
                    end
                end
            end
            y = y + 3
        end
    end

    if clipped then
        local t = UIUtil.CreateText(S.panel, '... drag the corner for more', 10, 'Arial', true)
        t:SetColor('ff666677')
        t:DisableHitTest()
        LayoutHelpers.LayoutFor(t)
            :Left(function() return S.panel.Left() + L.PAD end)
            :Top(function() return S.panel.Top() + S.panel.Height() - 14 end)
            :Over(S.panel, 3)
        table.insert(S.rows, t)
    end

    local resetShown = BuildResetButton(st, clipped)
    local apText = BuildAutoPick(clipped, resetShown)
    BuildLookToggle(apText, clipped, resetShown)

    -- Fit the panel to what it shows. The saved or dragged height is the
    -- MAXIMUM, not a fixed size: with "changed only" on, a fixed 430 tall
    -- panel held a handful of rows and a lot of empty space.
    local foot = (clipped and 20 or 6) + 14
    if resetShown then foot = foot + 18 end
    local want = y + foot
    if clipped or want > S.h then want = S.h end
    if want < L.MIN_H then want = L.MIN_H end
    LayoutHelpers.SetHeight(S.panel, want)
end

-- ---------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------

local function Build()
    local root = GetFrame(0)

    S.rows = {}
    S.sig  = nil

    -- Restored before the panel is laid out, so it appears where it was left
    -- rather than jumping after the first frame.
    local saved = LoadPlacement()
    if saved ~= nil then
        if type(saved.w) == 'number' and saved.w >= L.MIN_W then S.w = saved.w end
        if type(saved.h) == 'number' and saved.h >= L.MIN_H then S.h = saved.h end
        if type(saved.f) == 'number' and saved.f >= L.FONT_MIN and saved.f <= L.FONT_MAX then
            S.font = saved.f
        end
    end

    S.panel = Bitmap(root)
    S.panel:SetSolidColor('e00a0a0e')
    LayoutHelpers.SetWidth(S.panel, S.w)
    LayoutHelpers.SetHeight(S.panel, S.h)

    -- Default placement first, so the panel is always laid out even with no
    -- saved value.
    LayoutHelpers.AtLeftTopIn(S.panel, root, 18, 132)

    -- Then, if there is one, override with the saved position using Left:Set
    -- and Top:Set, which is exactly what the dragger uses.
    --
    -- NOT AtLeftTopIn. That scales its offsets by the UI pixel scale and binds
    -- the panel to its parent, while the dragger writes raw pixels. Feeding a
    -- dragged position back through it put the panel somewhere else entirely at
    -- any UI scale other than 1.
    if saved ~= nil and type(saved.x) == 'number' and type(saved.y) == 'number' then
        local fw, fh = root.Width(), root.Height()
        local px, py = saved.x, saved.y
        -- Clamped back on screen: a position saved at one resolution can
        -- otherwise restore off the edge at another with no way to drag it back.
        if px > fw - 60 then px = fw - 60 end
        if py > fh - 40 then py = fh - 40 end
        if px < 0 then px = 0 end
        if py < 0 then py = 0 end
        S.panel.Left:Set(px)
        S.panel.Top:Set(py)
    end
    LayoutHelpers.DepthOverParent(S.panel, root, 100)

    S.head = Bitmap(S.panel)
    S.head:SetSolidColor('ff1c1c26')
    LayoutHelpers.LayoutFor(S.head)
        :Left(function() return S.panel.Left() end)
        :Top(function() return S.panel.Top() end)
        :Width(function() return S.panel.Width() end)
        :Height(L.HEAD_H)
        :Over(S.panel, 1)

    -- The title is the player's own name rather than the mod's. Truncated so a
    -- long nickname cannot run into the countdown on the right.
    S.titleTx = UIUtil.CreateText(S.panel, PlayerName(), 12, 'Arial Bold', true)
    S.titleTx:SetColor('ffffcc44')
    S.titleTx:DisableHitTest()
    LayoutHelpers.LayoutFor(S.titleTx)
        :Left(function() return S.panel.Left() + L.PAD end)
        :Top(function() return S.panel.Top() + 4 end)
        :Over(S.panel, 4)

    -- Text size controls. A resizable panel that cannot change its text size
    -- is only half adjustable, so these sit next to the title.
    local function SizeButton(glyph, delta, slot)
        local b = Bitmap(S.panel)
        b:SetSolidColor('ff2a2a36')
        LayoutHelpers.LayoutFor(b)
            :Left(function()
                local base = S.panel.Left() + L.PAD + 66
                if S.titleTx ~= nil and not IsDestroyed(S.titleTx) then
                    base = S.titleTx.Right() + 8
                end
                return base + slot * 17
            end)
            :Top(function() return S.panel.Top() + 4 end)
            :Width(14):Height(14)
            :Over(S.panel, 4)

        local t = UIUtil.CreateText(b, glyph, 11, 'Arial Bold', false)
        t:SetColor('ffccccdd')
        t:DisableHitTest()
        LayoutHelpers.AtCenterIn(t, b)
        LayoutHelpers.DepthOverParent(t, b, 2)

        local _d = delta
        b.HandleEvent = function(ctrl, event)
            if event.Type == 'ButtonPress' and event.Modifiers.Left then
                local n = S.font + _d
                if n < L.FONT_MIN then n = L.FONT_MIN end
                if n > L.FONT_MAX then n = L.FONT_MAX end
                if n ~= S.font then
                    S.font = n
                    S.sig = nil
                    Render()
                    SavePlacement()
                end
            end
            return true
        end
        return b
    end

    SizeButton('-', -1, 0)
    SizeButton('+',  1, 1)

    S.cdTx = UIUtil.CreateText(S.panel, '--', 11, 'Arial', true)
    S.cdTx:SetColor('ffbbbbcc')
    S.cdTx:DisableHitTest()
    LayoutHelpers.LayoutFor(S.cdTx)
        :Right(function() return S.panel.Right() - L.PAD end)
        :Top(function() return S.panel.Top() + 5 end)
        :Over(S.panel, 4)

    -- Class strip, directly under the header. Reads as unassigned until a class
    -- is taken, so the space is accounted for in the layout. Hidden entirely
    -- when the lobby has classes switched off, since there is then nothing to
    -- be unassigned from.
    S.classTx = UIUtil.CreateText(S.panel, 'No class', 11, 'Arial Bold', true)
    S.classTx:SetColor('ff88ccff')
    -- Clickable: a class name alone does not say what the class does, and
    -- there is nowhere else to look once the offer window has closed.
    S.classTx.HandleEvent = function(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            S.classOpen = not S.classOpen
            S.sig = nil
            Render()
        end
        return true
    end
    LayoutHelpers.LayoutFor(S.classTx)
        :Left(function() return S.panel.Left() + L.PAD end)
        :Top(function() return S.panel.Top() + L.HEAD_H + 2 end)
        :Over(S.panel, 4)

    -- Checkbox: show only stats that have been modified, or every stat.
    -- A bordered box with an X when ticked, rather than a filled square. The
    -- solid colour read as a status light rather than a control.
    S.onlyBox = Bitmap(S.panel)
    S.onlyBox:SetSolidColor('ff5a5a66')          -- border
    LayoutHelpers.LayoutFor(S.onlyBox)
        :Right(function() return S.panel.Right() - L.PAD - 74 end)
        :Top(function() return S.panel.Top() + L.HEAD_H + 2 end)
        :Width(12):Height(12)
        :Over(S.panel, 4)

    S.onlyFill = Bitmap(S.onlyBox)
    S.onlyFill:SetSolidColor('ff14141c')          -- interior
    S.onlyFill:DisableHitTest()
    LayoutHelpers.LayoutFor(S.onlyFill)
        :Left(function() return S.onlyBox.Left() + 1 end)
        :Top(function() return S.onlyBox.Top() + 1 end)
        :Right(function() return S.onlyBox.Right() - 1 end)
        :Bottom(function() return S.onlyBox.Bottom() - 1 end)
        :Over(S.onlyBox, 1)

    S.onlyMark = UIUtil.CreateText(S.onlyBox, 'x', 11, 'Arial Bold', false)
    S.onlyMark:SetColor('ffcccccc')
    S.onlyMark:DisableHitTest()
    LayoutHelpers.AtCenterIn(S.onlyMark, S.onlyBox)
    LayoutHelpers.DepthOverParent(S.onlyMark, S.onlyBox, 3)
    if not S.onlyMod then S.onlyMark:SetText('') end

    S.onlyTx = UIUtil.CreateText(S.panel, 'changed only', 10, 'Arial', true)
    S.onlyTx:SetColor('ff9999aa')
    S.onlyTx:DisableHitTest()
    LayoutHelpers.LayoutFor(S.onlyTx)
        :Right(function() return S.panel.Right() - L.PAD end)
        :Top(function() return S.panel.Top() + L.HEAD_H + 3 end)
        :Over(S.panel, 4)

    S.onlyBox.HandleEvent = function(ctrl, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Left then
            S.onlyMod = not S.onlyMod
            if S.onlyMark ~= nil and not IsDestroyed(S.onlyMark) then
                S.onlyMark:SetText(S.onlyMod and 'x' or '')
            end
            S.sig = nil
            Render()
        end
        return true
    end

    -- Header drags the panel. Right click on it folds the panel away.
    S.head.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' and event.Modifiers.Right then
            S.collapsed = not S.collapsed
            if not S.collapsed then LayoutHelpers.SetHeight(S.panel, S.h) end
            S.sig = nil
            Render()
            return true
        end
        if event.Type == 'ButtonPress' then
            local drag = Dragger()
            local offX = event.MouseX - S.panel.Left()
            local offY = event.MouseY - S.panel.Top()
            drag.OnMove = function(ds, x, y)
                S.panel.Left:Set(x - offX)
                S.panel.Top:Set(y - offY)
            end
            drag.OnRelease = function(ds)
                drag:Destroy()
                SavePlacement()
            end
            PostDragger(S.panel:GetRootFrame(), event.KeyCode, drag)
        end
        return true
    end

    -- Resize grip, bottom right.
    S.grip = Bitmap(S.panel)
    S.grip:SetSolidColor('ff3a3a48')
    LayoutHelpers.LayoutFor(S.grip)
        :Left(function() return S.panel.Left() + S.panel.Width() - L.GRIP - 2 end)
        :Top(function() return S.panel.Top() + S.panel.Height() - L.GRIP - 2 end)
        :Width(L.GRIP):Height(L.GRIP)
        :Over(S.panel, 6)

    S.grip.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then
            local drag = Dragger()
            drag.OnMove = function(ds, x, y)
                local w = math.floor(x - S.panel.Left() + 6)
                local h = math.floor(y - S.panel.Top() + 6)
                if w < L.MIN_W then w = L.MIN_W end
                if h < L.MIN_H then h = L.MIN_H end
                S.w, S.h = w, h
                LayoutHelpers.SetWidth(S.panel, w)
                LayoutHelpers.SetHeight(S.panel, h)
            end
            drag.OnRelease = function(ds)
                drag:Destroy()
                S.sig = nil
                Render()
                SavePlacement()
            end
            PostDragger(S.panel:GetRootFrame(), event.KeyCode, drag)
        end
        return true
    end

    Render()
end

-- ---------------------------------------------------------------------
-- Sync entry points
-- ---------------------------------------------------------------------

local function Signature(st)
    if st == nil then return 'nil' end
    local parts = {}
    local doms = { 'LAND', 'AIR', 'NAVY', 'BASE', 'ACU' }
    local stats = { 'HEALTH', 'DAMAGE', 'SPEED', 'RANGE', 'ROF', 'BUILDPOWER' }
    for i = 1, table.getn(doms) do
        local block = st.pct and st.pct[doms[i]]
        for j = 1, table.getn(stats) do
            local v = 0
            if block ~= nil then v = block[stats[j]] or 0 end
            table.insert(parts, tostring(v))
        end
    end
    table.insert(parts, tostring((st.bp and st.bp.ALL) or 0))
    table.insert(parts, tostring((st.vet and st.vet.LAND) or 0))
    table.insert(parts, tostring((st.vet and st.vet.AIR) or 0))
    table.insert(parts, tostring((st.vet and st.vet.NAVY) or 0))
    table.insert(parts, tostring(st.income or 0))
    table.insert(parts, tostring(st.massTotal or 0))
    table.insert(parts, tostring(st.spawned or 0))
    -- The class belongs in the signature. Without it, taking one changed
    -- nothing the panel was watching, so the strip kept reading "No class"
    -- until some other stat moved and forced a redraw.
    table.insert(parts, tostring(st.class or ''))
    -- Reset Picks changes the button's label and whether it can be clicked, and
    -- nothing else on the panel need move at that moment.
    table.insert(parts, tostring(st.picks or 0))
    table.insert(parts, tostring(st.resetting or 0))
    table.insert(parts, tostring(st.owed or 0))
    -- Same reasoning for the class effect rows. Escalation Protocol's count
    -- moves when the commander installs an enhancement and nothing else on the
    -- panel changes at that moment, so without this the row would go stale.
    if st.classfx ~= nil then
        for i = 1, table.getn(st.classfx) do
            table.insert(parts, tostring(st.classfx[i][2]))
        end
    end
    return table.concat(parts, ',')
end

-- Repaints the moment the focused army changes.
--
-- Every army's stats are ALREADY in S.stats, because the sim publishes all of
-- them together. The panel simply had no idea the focus had moved: OnStats and
-- OnTick are both driven by the sim, so switching to another player's view in
-- a replay left the previous player's numbers on screen until the sim next
-- happened to push an update, which could be many seconds.
--
-- Polling GetFocusArmy is cheap, and this only redraws when the value actually
-- changes, so an idle replay costs nothing.
local function FocusThread(myToken)
    -- The poll only needs to be quick where the focused army can actually
    -- change: a replay, or once you are observing after being knocked out. In
    -- a normal live game your own army is the only view you ever have, so it
    -- idles at one second instead. Both are trivial, but there is no reason to
    -- spin ten times a second for something that cannot happen.
    local fast = false
    pcall(function() fast = SessionIsReplay() end)

    while S.focusTok == myToken do
        local gap = 1.0
        if fast or GetFocusArmy() == -1 then gap = 0.1 end
        WaitSeconds(gap)
        if S.focusTok ~= myToken then return end
        if S.panel ~= nil and not IsDestroyed(S.panel) then
            local a = GetFocusArmy()
            -- Becoming an observer mid game switches to the fast poll too.
            if a == -1 then fast = true end
            if a ~= S.lastArmy then
                S.lastArmy = a
                -- Force the redraw: the signature is per army, so the cached
                -- one belongs to whoever was being watched before.
                S.sig = nil
                pcall(Render)
            end
        end
    end
end

function StartFocusWatch()
    S.focusTok = (S.focusTok or 0) + 1
    local myToken = S.focusTok
    ForkThread(function() FocusThread(myToken) end)
end

-- The splash bonus the focused army holds in one domain, as a raw radius.
--
-- Exposed because the ground-fire cursor decal needs it and this module is
-- already the one place the published stats live UI side. A second copy of the
-- sync would be a second thing to keep in step.
function AoeBonusFor(dom)
    if S.stats == nil or dom == nil then return 0 end
    local army = GetFocusArmy()
    if army == nil or army == -1 then return 0 end
    local st = S.stats[army]
    if st == nil or type(st.pct) ~= 'table' then return 0 end
    local blk = st.pct[dom]
    if type(blk) ~= 'table' then return 0 end
    local v = blk.AOE
    if type(v) ~= 'number' then return 0 end
    -- Returned RAW, negatives included. The caller clamps the finished radius,
    -- not the bonus, because that is what the sim does: apply.lua caps the
    -- effective radius at zero rather than refusing a negative total. Clamping
    -- here instead would draw the unbuffed circle while the weapon actually
    -- splashed less, which is the wrong error to make.
    return v
end

function OnStats(stats)
    if type(stats) ~= 'table' then return end
    S.stats = stats
    if S.panel == nil or IsDestroyed(S.panel) then Build() end

    -- Started here rather than in Build, because Build is declared earlier in
    -- the file and a local used before its declaration is a crash in FA.
    if S.focusTok == 0 then StartFocusWatch() end

    local army = GetFocusArmy()
    local st = nil
    if army ~= nil and army ~= -1 then st = stats[army] end

    local sig = Signature(st)
    if sig ~= S.sig then
        S.sig = sig
        Render()
    end
end

function OnTick(tick)
    if type(tick) ~= 'table' then return end
    if S.panel == nil or IsDestroyed(S.panel) then Build() end

    -- The kill progress row reads this, so a change has to repaint.
    local army = GetFocusArmy()
    local oldHave, oldNeed = -1, -1
    if S.tick ~= nil and army ~= nil and army ~= -1 then
        if S.tick.killHave ~= nil then oldHave = S.tick.killHave[army] or -1 end
        if S.tick.killNeed ~= nil then oldNeed = S.tick.killNeed[army] or -1 end
    end
    S.tick = tick
    if tick.killsOn == 1 and army ~= nil and army ~= -1 then
        local nh, nn = -1, -1
        if tick.killHave ~= nil then nh = tick.killHave[army] or -1 end
        if tick.killNeed ~= nil then nn = tick.killNeed[army] or -1 end
        if nh ~= oldHave or nn ~= oldNeed then Render() end
    end

    pcall(function()
        import('/mods/roguelikemode/modules/ui/offer_panel.lua').SetPickSeconds(tick.pickSecs)
    end)

    if S.cdTx == nil or IsDestroyed(S.cdTx) then return end

    if tick.timerOn ~= 1 then
        if tick.lootOnly == 1 then
            S.cdTx:SetText('trucks only')
        elseif tick.killsOn == 1 then
            S.cdTx:SetText('mass killed')
        else
            S.cdTx:SetText('buy only')
        end
        return
    end

    local sec = tick.nextIn or -1
    if sec < 0 then
        S.cdTx:SetText('--')
        return
    end
    local m = math.floor(sec / 60)
    local s = sec - m * 60
    local ss = tostring(s)
    if s < 10 then ss = '0' .. ss end
    S.cdTx:SetText('next ' .. tostring(m) .. ':' .. ss)
end

function Init()
    if S.panel == nil or IsDestroyed(S.panel) then Build() end
end
