-- =====================================================================
-- Roguelike Mode - buy panel (UI side).
--
-- A small draggable panel with the current price and a Buy button. Only
-- appears when the lobby was set to one of the Buy modes. Greys itself out
-- when you cannot afford the price. Buying with an offer open is allowed: the
-- bought offer opens after the current one.
--
-- CreateButtonWithDropshadow has no SetText, so the price sits on an overlay
-- label raised above the button art.
--
-- FA Lua constraints respected: no %, no #, no goto, no closure capture of
-- for-loop variables.
-- =====================================================================

local UIUtil        = import('/lua/ui/uiutil.lua')
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Bitmap        = import('/lua/maui/bitmap.lua').Bitmap
local Dragger       = import('/lua/maui/dragger.lua').Dragger
local Prefs         = import('/lua/user/prefs.lua')

-- Where the player last put this panel, kept between games.
--
-- Position only: the buy panel has a fixed size, so there is nothing else to
-- remember. SetToCurrentProfile alone is not enough, it only writes the
-- in memory table, so SavePreferences flushes it to disk.
local RLX_PREF = 'RoguelikeBuyPanel'

local function SavePlacement(panel)
    pcall(function()
        if panel == nil or IsDestroyed(panel) then return end
        Prefs.SetToCurrentProfile(RLX_PREF, {
            x = math.floor(panel.Left()),
            y = math.floor(panel.Top()),
        })
        SavePreferences()
    end)
end

local function LoadPlacement()
    local p = nil
    pcall(function() p = Prefs.GetFromCurrentProfile(RLX_PREF) end)
    if type(p) ~= 'table' then return nil end
    return p
end

local L = {
    W      = 168,
    H      = 78,
    PAD    = 8,
    HEAD_H = 20,
    BTN_W  = 132,
    BTN_H  = 32,
}

local S = {
    panel    = nil,
    head     = nil,
    btn      = nil,
    btnLabel = nil,
    noteTx   = nil,
    cost     = 0,
    enabled  = false,
    built    = false,
    pending  = false,
}

local function MyMass()
    local econ = nil
    pcall(function() econ = GetEconomyTotals() end)
    if econ == nil or econ.stored == nil then return 0 end
    return econ.stored.MASS or 0
end

local function SendBuy()
    if not S.enabled then return end
    local army = GetFocusArmy()
    if army == nil or army == -1 then return end
    if MyMass() < S.cost then return end
    pcall(function()
        SimCallback({ Func = 'RLX_Buy', Args = { army = army } })
    end)
end

local function Build()
    local root = GetFrame(0)

    S.panel = Bitmap(root)
    S.panel:SetSolidColor('e00a0a0e')
    LayoutHelpers.SetWidth(S.panel, L.W)
    LayoutHelpers.SetHeight(S.panel, L.H)
    LayoutHelpers.AtLeftTopIn(S.panel, root, 18, 580)

    -- Saved position applied with Left:Set and Top:Set, the same raw pixel
    -- calls the dragger uses. AtLeftTopIn would scale the offsets and rebind to
    -- the parent, which does not match what was saved.
    local saved = LoadPlacement()
    if saved ~= nil and type(saved.x) == 'number' and type(saved.y) == 'number' then
        local fw, fh = root.Width(), root.Height()
        local px, py = saved.x, saved.y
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

    local title = UIUtil.CreateText(S.panel, 'BUY AN UPGRADE', 11, 'Arial Bold', true)
    title:SetColor('ffffcc44')
    title:DisableHitTest()
    LayoutHelpers.LayoutFor(title)
        :Left(function() return S.panel.Left() + L.PAD end)
        :Top(function() return S.panel.Top() + 3 end)
        :Over(S.panel, 4)

    S.head.HandleEvent = function(self, event)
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
                SavePlacement(S.panel)
            end
            PostDragger(S.panel:GetRootFrame(), event.KeyCode, drag)
        end
        return true
    end

    -- Width and Height are pinned explicitly. A button whose texture has not
    -- resolved has no dimensions of its own, and a control with no width and
    -- no left edge falls into FA's default circular layout.
    -- Label MUST be empty here. CreateButtonWithDropshadow draws its own text
    -- control for whatever you pass, and the price sits on an overlay label,
    -- so anything non-empty shows through from behind the price.
    S.btn = UIUtil.CreateButtonWithDropshadow(S.panel, '/BUTTON/medium/', '')
    LayoutHelpers.LayoutFor(S.btn)
        :Left(function() return S.panel.Left() + math.floor((L.W - L.BTN_W) * 0.5) end)
        :Top(function() return S.panel.Top() + L.HEAD_H + 2 end)
        :Width(L.BTN_W):Height(L.BTN_H)
        :Over(S.panel, 5)
    S.btn.OnClick = function(self, modifiers) SendBuy() end

    S.btnLabel = UIUtil.CreateText(S.btn, '...', 12, 'Arial Bold', true)
    S.btnLabel:SetColor('ffffffff')
    S.btnLabel:DisableHitTest()
    LayoutHelpers.AtCenterIn(S.btnLabel, S.btn)
    LayoutHelpers.DepthOverParent(S.btnLabel, S.btn, 5)

    S.noteTx = UIUtil.CreateText(S.panel, 'click to roll three cards', 10, 'Arial', true)
    S.noteTx:SetColor('ff888899')
    S.noteTx:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(S.noteTx, S.panel)
    LayoutHelpers.LayoutFor(S.noteTx)
        :Top(function() return S.panel.Top() + L.HEAD_H + L.BTN_H + 6 end)
        :Over(S.panel, 4)

    S.built = true
end

local function Refresh()
    if not S.built then return end
    if S.btnLabel == nil or IsDestroyed(S.btnLabel) then return end

    S.btnLabel:SetText(tostring(S.cost) .. ' mass')

    local mass = MyMass()
    if mass < S.cost then
        S.btnLabel:SetColor('ffcc6666')
        S.noteTx:SetText('not enough mass')
    elseif S.pending then
        S.btnLabel:SetColor('ffffffff')
        S.noteTx:SetText('opens after your current offer')
    else
        S.btnLabel:SetColor('ffffffff')
        S.noteTx:SetText('click to roll three cards')
    end
end

-- ---------------------------------------------------------------------
-- Sync entry points
-- ---------------------------------------------------------------------

function OnTick(tick)
    if type(tick) ~= 'table' then return end

    S.enabled = (tick.canBuy == 1)

    local army = GetFocusArmy()
    if not S.enabled or army == nil or army == -1 then
        if S.built and S.panel ~= nil and not IsDestroyed(S.panel) then S.panel:Hide() end
        return
    end

    if not S.built then Build() end

    if S.panel ~= nil and not IsDestroyed(S.panel) then S.panel:Show() end

    if tick.costs ~= nil and tick.costs[army] ~= nil then
        S.cost = tick.costs[army]
    end
    Refresh()
end

-- Told by the offer panel path that an offer is open, so the note can say
-- the bought offer will open after it.
function SetPending(v)
    S.pending = (v == true)
    Refresh()
end

-- Deliberately does nothing. The panel is built lazily by OnTick, and only
-- once the sim has confirmed buying is switched on. In a Timer only game
-- this panel is never created at all.
function Init()
end
