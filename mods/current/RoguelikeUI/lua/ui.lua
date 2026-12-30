-- Roguelike UI Redesign - the whole visible surface of the mod.
--
-- Shape of the redesign (from the original request):
--   * a horizontal spreadsheet of stat cells instead of a text list;
--   * one icon per stat, the value under the icon, the description on hover;
--   * layout chosen by the player or automatically from the monitor;
--   * hides together with the game UI, hides during a cutscene, and card
--     offers wait until the cutscene is over.
--
-- Engine rules this file is written against (docs/ENGINE-RULES.md in
-- PlatoonSquadGenerator, verified against FAForever/fa):
--   * Lua 5.0 dialect: no '#', no '%', no goto, no string.match, no
--     table.unpack/pack, no select, no math.huge.
--   * UI environment has no sim globals; unknown globals throw, so every
--     optional global is read through rawget.
--   * import() returns the module environment, so every module here exposes
--     plain global functions instead of relying on `return`.
--   * MAUI: hidden parents do not hide separately drawn children, so
--     visibility walks the tree explicitly (TreeVisible).
--   * PostDragger is required for drag events; returning a dragger is not
--     enough.
--   * A closure made inside a `for` body sees the loop's final variables
--     (Lua 5.0 shares them), so loop variables are copied into locals before
--     they are captured.

local S = {
    -- modules
    catalog = false, theme = false, layout = false, prefs = false, provider = false,
    UI = false, Layout = false, Tooltip = false, Dragger = false, Bitmap = false, Group = false,
    -- runtime
    panel = false, cells = {}, rails = {}, cards = {}, cardCells = {},
    config = false, plan = false, payload = false, source = 'none',
    visible = true, gameUIHidden = false, nis = false, collapsed = false,
    tabHidden = false, tab = false,
    hovering = false, lastChange = 0, clock = 0, tick = 0,
    pageCount = 1, page = 0, offerVisible = false, offerPending = false, offerSerial = false,
    depth = 10, language = 'us', ready = false, lastRender = -1, failures = 0,
    settingsOpen = false, destroyed = false,
}

local MAX_CELLS = 64
local MAX_RAILS = 10
local MAX_CARDS = 4

local function LOG(message)
    local logger = rawget(_G, 'LOG')
    if logger then logger('[ROGUI] ' .. message) end
end

local function WARN_ONCE(tag, message)
    if S.warned and S.warned[tag] then return end
    S.warned = S.warned or {}
    S.warned[tag] = true
    local warner = rawget(_G, 'WARN')
    if warner then warner('[ROGUI] ' .. message) end
end

local function sc(value)
    return S.Layout.ScaleNumber(value)
end

local function color(name)
    local colors = S.theme.RoguiColors()
    return colors[name] or 'ffffffff'
end

local function toneColor(tone)
    return color(tone or 'zero')
end

local function M(key)
    return S.theme.RoguiMetrics()[key]
end

local function T(pair)
    return S.catalog.RoguiText(pair, S.language)
end

--- Set visibility on a control and every child. A hidden MAUI Group alone is
--- not a reliable boundary for children that are drawn separately, so this is
--- applied per control instead of hiding just the parent.
local function TreeVisible(root, visible)
    if not root then return end
    local ok = pcall(function()
        root:ApplyFunction(function(control)
            if visible and not control.roguiHidden then
                control:Show()
            else
                control:Hide()
            end
        end)
    end)
    if not ok then
        if visible then root:Show() else root:Hide() end
    end
end

local function MarkHidden(control, hidden)
    if not control then return end
    control.roguiHidden = hidden == true
end

--- Mark a control and every descendant. A card slot or a cell is a small
--- tree (background, accent, icon, text), and MAUI does not cascade a hidden
--- parent onto children that are drawn separately, so hiding just the root
--- would leave the icon of a removed cell on screen.
local function MarkTreeHidden(root, hidden)
    if not root then return end
    root.roguiHidden = hidden == true
    local ok = pcall(function()
        root:ApplyFunction(function(control)
            control.roguiHidden = hidden == true
        end)
    end)
    if not ok then root.roguiHidden = hidden == true end
end

-- ---------------------------------------------------------------- controls

--- Clicks in FAF arrive as 'ButtonPress' - the mod's own panels check exactly
--- that (stat_panel.lua:393 and elsewhere). Waiting for 'ButtonRelease' with
--- Modifiers.Left is why every button in the first in-game builds was dead: by
--- the time the button is released, Left is no longer held.
local function OnLeftPress(event)
    if event.Type ~= 'ButtonPress' then return false end
    local modifiers = event.Modifiers
    if modifiers ~= nil and modifiers.Left ~= true then return false end
    return true
end

local function Text(parent, value, size)
    local control = S.UI.CreateText(parent, value, size or M('valueSize'), S.UI.bodyFont)
    control:DisableHitTest()
    return control
end

local function Icon(parent, texture)
    local bitmap = S.Bitmap(parent)
    bitmap:SetTexture(S.metadata.location .. '/textures/' .. texture .. '.dds')
    bitmap:DisableHitTest()
    return bitmap
end

local function Panel(parent, fillColor)
    local bitmap = S.Bitmap(parent)
    bitmap:SetSolidColor(fillColor)
    return bitmap
end

-- ---------------------------------------------------------------- state

local function Raise()
    if not S.panel then return end
    pcall(function()
        local frame = GetFrame(0)
        local depth = math.min(frame:GetTopmostDepth() + 10, 90)
        if depth ~= S.depth then
            S.depth = depth
            S.panel.Depth:Set(depth)
        end
    end)
end

local function Save()
    if S.prefs.RoguiSave(S.config) then return end
    WARN_ONCE('save', 'preferences were not saved (no profile)')
end

--- Should the panel be on screen right now?
local function EffectiveVisible()
    if S.destroyed then return false end
    if S.nis then return false end
    -- The edge tab is a player switch of its own: it hides the panel without
    -- touching the HUD rules, and the same tab brings it back.
    if S.tabHidden then return false end
    if S.config.hideMode == 'always' then return true end
    if S.gameUIHidden then return false end
    if S.config.hideMode == 'follow_ui' then return true end
    -- idle_fade: keep the map clear until the player needs the numbers.
    if S.config.pinned then return true end
    if S.hovering then return true end
    if S.config.lastInteraction and S.clock - S.config.lastInteraction < 6 then return true end
    if S.lastChange and S.clock - S.lastChange < 6 then return true end
    return false
end

--- Are the things that are not the sheet itself allowed on screen: the edge
--- tab and the card offer? They follow the cutscene and the "hide with the game
--- UI" rule, but not the idle fade and not the tab switch - otherwise hiding the
--- sheet would also hide the way back and the cards the player has to answer.
local function OverlayAllowed()
    if S.destroyed then return false end
    if S.nis then return false end
    if S.config.hideMode == 'always' then return true end
    return not S.gameUIHidden
end

local function ApplyVisibility()
    local visible = EffectiveVisible()
    local tabAllowed = OverlayAllowed()
    if visible == S.visible and tabAllowed == S.tabAllowed and S.applied then return end
    S.visible = visible
    S.tabAllowed = tabAllowed
    S.applied = true
    if not visible and S.Tooltip then S.Tooltip.DestroyMouseoverDisplay() end
    if S.panel then TreeVisible(S.panel, visible) end
    if S.tab then TreeVisible(S.tab, tabAllowed) end
    -- The settings plate follows the sheet: no menu floating over a cutscene.
    if S.settings then TreeVisible(S.settings, tabAllowed and S.settingsOpen == true) end
end

-- ---------------------------------------------------------------- geometry

local function ScreenUnits()
    local frame = GetFrame(0)
    local scale = S.Layout.GetPixelScaleFactor()
    if not scale or scale <= 0 then scale = 1 end
    return frame.Width() / scale, frame.Height() / scale, frame
end

local function RebuildPlan()
    local catalog = S.catalog
    local stats = catalog.RoguiStats()
    -- The whole catalogue, always, in catalogue order: the strip is a table of
    -- stats, so its width does not jump around as picks come in. A stat that is
    -- still untouched reads '-'.
    local filtered = {}
    local i
    for i = 1, table.getn(stats) do
        filtered[i] = stats[i]
    end
    S.filtered = filtered

    local widthUnits, heightUnits = ScreenUnits()
    local plan = S.layout.RoguiPlan({
        widthUnits = widthUnits,
        heightUnits = heightUnits,
        preset = S.config.preset,
        dock = S.config.dock,
        gapX = M('gapX'),
        padding = M('padding'),
        headerH = M('headerH'),
        hintH = M('hintH'),
        cellW = M('cellW'),
        cellH = M('cellH'),
        maxWidthUnits = M('ecoWidth'),
        maxRows = M('maxRows'),
        rows = S.config.rows or 2,
        totalCells = table.getn(filtered),
    })
    S.plan = plan
    local signature = plan.preset .. ':' .. plan.columns .. 'x' .. plan.rows
        .. ':' .. plan.pageCount .. ':' .. table.getn(filtered) .. ':' .. tostring(S.config.showZeros)
    if signature ~= S.planSig then
        S.planSig = signature
        LOG('plan preset=' .. plan.preset
            .. ' cols=' .. tostring(plan.columns)
            .. ' rows=' .. tostring(plan.rows)
            .. ' pages=' .. tostring(plan.pageCount)
            .. ' cells=' .. tostring(table.getn(filtered))
            .. ' units=' .. tostring(math.floor(widthUnits)) .. 'x' .. tostring(math.floor(heightUnits))
            .. ' zeros=' .. tostring(S.config.showZeros))
    end
    S.pageCount = plan.pageCount
    if S.page >= S.pageCount then S.page = S.pageCount - 1 end
    if S.page < 0 then S.page = 0 end
    S.config.page = S.page
    S.placed = S.layout.RoguiArrangeCells(plan, filtered)
    return plan
end

local function PanelGeometry()
    local plan = S.plan
    local widthUnits, heightUnits = ScreenUnits()
    local collapsed = S.collapsed
    local width = sc(plan.width)
    local height = sc(plan.height)
    if collapsed then
        height = sc(plan.padding * 2 + plan.headerH)
    end
    local x, y
    -- Attached: the sheet sits in the mod panel's own slot - same corner, same
    -- top edge - and follows it when the mod repositions its panel. This is what
    -- makes it the mod's UI rather than a second window on top of it.
    local rect = S.bridgeRect
    if S.config.attach ~= false and rect then
        local frame = GetFrame(0)
        local left, top, right
        if rect.design then
            -- Pre-scale units: the same numbers the mod feeds AtLeftTopIn.
            left = sc(rect.left)
            top = sc(rect.top)
            right = left + sc(rect.width)
        else
            left = rect.left
            top = rect.top
            right = rect.left + (rect.width or 0)
        end
        local useRight = (left + right) > (frame.Left() + frame.Right())
        if useRight then x = right - width else x = left end
        y = top
    elseif S.config.x and S.config.y then
        x, y = sc(S.config.x), sc(S.config.y)
    else
        local offset = 8
        if plan.dock == 'top' then offset = 30 end
        local ux, uy = S.layout.RoguiDockOrigin(plan.dock, widthUnits, heightUnits,
            plan.width, collapsed and (plan.padding * 2 + plan.headerH) or plan.height, offset)
        x, y = sc(ux), sc(uy)
    end
    -- Never let a saved position strand the panel off screen.
    local frame = GetFrame(0)
    if x < frame.Left() then x = frame.Left() end
    if y < frame.Top() then y = frame.Top() end
    if x + width > frame.Right() then x = frame.Right() - width end
    if y + height > frame.Bottom() then y = frame.Bottom() - height end
    return width, height, x, y
end

-- ---------------------------------------------------------------- cards

local function CardLine(card, index)
    local lines = card.lines
    if type(lines) ~= 'table' then return nil end
    local line = lines[index]
    if type(line) ~= 'table' then return nil end
    return line
end

local function RenderCards(payload, visible)
    local title = S.cardTitle
    if not title then return end
    -- Cards belong to the mod: no repaint, no duplicate window, no suppression.
    if not S.config.ownCards then
        TreeVisible(S.cardWindow, false)
        S.offerVisible = false
        return
    end
    local offer = payload and payload.offer
    if not offer or S.nis or not visible then
        TreeVisible(S.cardWindow, false)
        S.offerVisible = false
        return
    end
    if S.rerollButton then MarkHidden(S.rerollButton, true) end
    local i
    for i = 1, MAX_CARDS do
        local slot = S.cardCells[i]
        local card = offer[i]
        MarkTreeHidden(slot.window, card == nil)
        if card then
            slot.window.roguiHidden = false
            local rarity = card.rarity or 'common'
            slot.edge:SetSolidColor(S.theme.RoguiRarityColor(rarity))
            slot.title:SetText(T(card.title) or '?')
            local category = false
            local categories = S.catalog.RoguiCategories()
            local c
            for c = 1, table.getn(categories) do
                if categories[c].id == card.category then category = categories[c] end
            end
            if category then slot.category:SetText(T(category.name)) end
            slot.category:SetColor(S.theme.RoguiCategoryColor(card.category))
            local line
            for line = 1, M('cardLines') do
                local data = CardLine(card, line)
                local control = slot.lines[line]
                if data then
                    control:SetText(T(data.text))
                    control:SetColor(toneColor(data.tone))
                    MarkHidden(control, false)
                else
                    MarkHidden(control, true)
                end
            end
            slot.rarity:SetText(string.upper(rarity))
            slot.rarity:SetColor(S.theme.RoguiRarityColor(rarity))
            if payload.origin == 'demo' then
                slot.hint:SetText('demo: click to take')
            else
                slot.hint:SetText('')
            end
        end
    end
    if S.rerollButton then
        local info = payload.offerInfo
        local rerolls = info and info.rerolls or 0
        if payload.origin == 'rlx' and rerolls > 0 then
            S.rerollButton:SetText('REROLL ' .. tostring(rerolls))
            MarkHidden(S.rerollButton, false)
        else
            MarkHidden(S.rerollButton, true)
        end
    end
    local count = table.getn(offer)
    if count > MAX_CARDS then count = MAX_CARDS end
    if count < 1 then count = 1 end
    S.Layout.SetWidth(S.cardWindow, sc(16 + count * (M('cardW') + M('cardGap')) - M('cardGap')))
    TreeVisible(S.cardWindow, true)
    S.offerVisible = true
end

local function ShowOffer(payload)
    local offer = payload and payload.offer
    if not offer then
        RenderCards(false, false)
        return
    end
    local serial = payload.offerSerial or 1
    if serial ~= S.offerSerial then
        S.offerSerial = serial
        S.offerPending = true
    end
    if S.nis then
        -- A cutscene is playing: remember the offer, draw nothing.
        S.offerPending = true
        RenderCards(false, false)
        return
    end
    if not OverlayAllowed() then
        RenderCards(payload, false)
        return
    end
    S.offerPending = false
    RenderCards(payload, true)
end

local function PickCard(index)
    local payload = S.payload
    if not payload or not payload.offer then return end
    local card = payload.offer[index]
    if not card then return end
    local cardId = card.id
    if cardId == nil then
        cardId = card.title
        if type(cardId) == 'table' then cardId = cardId.us end
    end
    LOG('card_pick index=' .. tostring(index) .. ' id=' .. tostring(cardId))

    if payload.origin == 'rlx' then
        -- The roguelike mod owns the choice: it is sent through its own SimCallback
        -- (RLX_Pick), and the window is hidden at once because the sim needs a
        -- beat to clear the offer. The answered sequence is remembered so a
        -- heartbeat republish cannot reopen it.
        if not S.provider.RoguiPick(index) then
            WARN_ONCE('pick_rejected', 'pick was not sent (replay, no army, or too early)')
            return
        end
        S.provider.RoguiMarkAnswered(payload.offerSerial)
        payload.offer = false
        S.offerVisible = false
        TreeVisible(S.cardWindow, false)
        S.lastChange = S.clock
        RoguiRender()
        return
    end

    local handler = rawget(_G, 'RoguelikeUI')
    if handler and type(handler.OnPick) == 'function' then
        local ok = pcall(handler.OnPick, card, index)
        if not ok then WARN_ONCE('pick', 'OnPick handler failed') end
        return
    end
    if payload.origin == 'demo' then
        -- Demo feed: apply the first readable effect locally so the click does
        -- something visible instead of nothing.
        if type(card.effects) == 'table' then
            local i
            for i = 1, table.getn(card.effects) do
                local effect = card.effects[i]
                if type(effect) == 'table' and type(effect.stat) == 'string'
                    and type(effect.amount) == 'number' then
                    payload.stats[effect.stat] = effect.amount
                end
            end
        end
        payload.picks = (payload.picks or 0) + 1
        payload.offer = false
        S.offerVisible = false
        TreeVisible(S.cardWindow, false)
        S.lastChange = S.clock
        RoguiRender()
    end
end

-- ---------------------------------------------------------------- build

local function BuildCards()
    local frame = GetFrame(0)
    local cardW, cardH, gap = M('cardW'), M('cardH'), M('cardGap')
    local totalW = cardW * MAX_CARDS + gap * (MAX_CARDS - 1)
    local window = S.Group(frame)
    S.Layout.SetDimensions(window, sc(totalW + 16), sc(cardH + 34))
    window.Left:Set(function()
        return math.floor((frame.Left() + frame.Right()) * 0.5 - window.Width() * 0.5)
    end)
    window.Top:Set(function()
        return frame.Bottom() - window.Height() - sc(110)
    end)
    window.Depth:Set(S.depth + 6)
    window:EnableHitTest()
    S.cardWindow = window

    local caption = Text(window, '', M('titleSize'))
    S.Layout.AtLeftTopIn(caption, window, sc(8), sc(6))
    caption:SetColor(color('textDim'))
    S.cardTitle = caption

    TreeVisible(window, false)
    S.cardWindow = window

    local i
    for i = 1, MAX_CARDS do
        local slot = {}
        local card = S.Group(window)
        S.Layout.SetDimensions(card, sc(cardW), sc(cardH))
        S.Layout.AtLeftTopIn(card, window, sc(8 + (i - 1) * (cardW + gap)), sc(26))
        card.Depth:Set(S.depth + 7)
        card:EnableHitTest()
        slot.window = card
        slot.bg = Panel(card, color('card'))
        S.Layout.FillParent(slot.bg, card)
        slot.bg.Depth:Set(S.depth + 7)
        slot.edge = Panel(card, color('cardEdge'))
        S.Layout.SetDimensions(slot.edge, sc(cardW), sc(3))
        S.Layout.AtLeftTopIn(slot.edge, card, 0, 0)
        slot.edge.Depth:Set(S.depth + 8)
        slot.rarity = Text(card, '', M('smallSize'))
        S.Layout.AtRightIn(slot.rarity, card, sc(8))
        S.Layout.AtTopIn(slot.rarity, card, sc(9))
        slot.rarity.Depth:Set(S.depth + 10)
        slot.category = Text(card, '', M('smallSize'))
        S.Layout.AtLeftTopIn(slot.category, card, sc(10), sc(9))
        slot.category.Depth:Set(S.depth + 10)
        slot.title = Text(card, '', M('titleSize'))
        S.Layout.AtLeftTopIn(slot.title, card, sc(10), sc(26))
        S.Layout.SetWidth(slot.title, sc(cardW - 20))
        slot.title:SetNewClipToWidth(true)
        slot.title.Depth:Set(S.depth + 10)
        slot.lines = {}
        local line
        for line = 1, M('cardLines') do
            local control = Text(card, '', M('valueSize'))
            S.Layout.AtLeftTopIn(control, card, sc(10), sc(56 + (line - 1) * 28))
            S.Layout.SetWidth(control, sc(cardW - 20))
            control:SetNewClipToWidth(true)
            control.Depth:Set(S.depth + 10)
            slot.lines[line] = control
        end
        slot.hint = Text(card, '', M('smallSize'))
        S.Layout.AtLeftTopIn(slot.hint, card, sc(10), sc(cardH - 20))
        slot.hint:SetColor(color('textFaint'))
        slot.hint.Depth:Set(S.depth + 10)
        local index = i
        card.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' then
                slot.bg:SetSolidColor(color('cardHover'))
                return true
            elseif event.Type == 'MouseExit' then
                slot.bg:SetSolidColor(color('card'))
                return true
            elseif OnLeftPress(event) then
                PickCard(index)
                return true
            end
            return false
        end
        S.cardCells[i] = slot
    end
    caption:SetText('CARD CHOICE')

    -- Reroll lives on the same row as the caption: only shown when the lobby
    -- allows it and the mod reports rerolls left.
    local reroll = Text(window, '', M('smallSize'))
    S.Layout.AtRightIn(reroll, window, sc(8))
    S.Layout.AtTopIn(reroll, window, sc(8))
    reroll:SetColor(color('accent'))
    reroll:EnableHitTest()
    reroll.Depth:Set(S.depth + 8)
    reroll.HandleEvent = function(self, event)
        if OnLeftPress(event) then
            if S.provider.RoguiReroll() then LOG('reroll sent') end
            return true
        end
        return false
    end
    S.rerollButton = reroll
    MarkHidden(reroll, true)
end

local function BuildCells()
    local i
    for i = 1, MAX_CELLS do
        local cell = {}
        cell.bg = Panel(S.panel, color('cell'))
        cell.bg.Depth:Set(S.depth + 3)
        cell.accent = Panel(cell.bg, color('accent'))
        cell.accent.Depth:Set(S.depth + 4)
        cell.icon = Icon(cell.bg, 'health')
        cell.icon.Depth:Set(S.depth + 5)
        cell.value = Text(cell.bg, '', M('valueSize'))
        cell.value.Depth:Set(S.depth + 6)
        cell.bg:EnableHitTest()
        cell.bg:UseAlphaHitTest(false)
        local entry = false
        cell.index = i
        cell.bg.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' then
                S.hovering = true
                S.config.lastInteraction = S.clock
                cell.bg:SetSolidColor(color('cellHover'))
                if entry then
                    S.Tooltip.CreateMouseoverDisplay(cell.bg, {
                        text = T(entry.name),
                        body = T(entry.desc),
                    }, 0.35, true, 340, true)
                end
                return true
            elseif event.Type == 'MouseExit' then
                S.hovering = false
                cell.bg:SetSolidColor(color('cellNone'))
                S.Tooltip.DestroyMouseoverDisplay()
                return true
            end
            return false
        end
        cell.SetEntry = function(value)
            entry = value
        end
        S.cells[i] = cell
    end
end

local function BuildRails()
    local i
    for i = 1, MAX_RAILS do
        local rail = {}
        rail.bg = Panel(S.panel, color('rail'))
        rail.bg.Depth:Set(S.depth + 2)
        rail.icon = Icon(rail.bg, 'cat_land')
        rail.icon.Depth:Set(S.depth + 3)
        rail.label = Text(rail.bg, '', M('smallSize'))
        rail.label.Depth:Set(S.depth + 4)
        rail.label:SetColor(color('textDim'))
        S.rails[i] = rail
    end
end

local function CycleConfig(key, values)
    local i
    for i = 1, table.getn(values) do
        if values[i] == S.config[key] then
            local nextIndex = i + 1
            if nextIndex > table.getn(values) then nextIndex = 1 end
            S.config[key] = values[nextIndex]
            S.page = 0
            S.config.page = 0
            S.config.x = nil
            S.config.y = nil
            Save()
            S.lastChange = S.clock
            if key == 'originalPanel' then
                -- Hand the mod's own stat panel back, or take it over again.
                S.provider.RoguiSetOriginal(S.config.originalPanel == 'show', S.clock)
            end
            RoguiRender()
            return
        end
    end
    S.config[key] = values[1]
    Save()
    RoguiRender()
end

local function BuildHeader()
    local header = S.Group(S.panel)
    header.Depth:Set(S.depth + 5)
    header:EnableHitTest()
    S.header = header

    local title = Text(header, 'ROGUELIKE', M('titleSize'))
    title:SetColor(color('headerText'))
    S.title = title

    local picks = Text(header, '', M('valueSize'))
    picks:SetColor(color('accent'))
    S.picks = picks

    local badge = Text(header, '', M('smallSize'))
    badge:SetColor(color('demoBadge'))
    S.badge = badge

    -- How many stats the chosen row count cannot hold, e.g. '+21'.
    local more = Text(header, '', M('smallSize'))
    more:SetColor(color('textFaint'))
    S.more = more

    local tooltipBody = nil

    local function IconButton(parent, texture, size, tooltip, action)
        local button = S.Bitmap(parent)
        S.Layout.SetDimensions(button, sc(size), sc(size))
        button:EnableHitTest()
        button:UseAlphaHitTest(false)
        local image = Icon(button, texture)
        S.Layout.FillParent(image, button)
        image.Depth:Set(S.depth + 7)
        button.Depth:Set(S.depth + 6)
        button.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' then
                button:SetSolidColor(color('cellHover'))
                S.Tooltip.CreateMouseoverDisplay(button, { text = tooltip, body = tooltipBody }, 0.6, true, 320, true)
                return true
            elseif event.Type == 'MouseExit' then
                button:SetSolidColor('00000000')
                S.Tooltip.DestroyMouseoverDisplay()
                return true
            elseif OnLeftPress(event) then
                action()
                return true
            end
            return false
        end
        return button
    end

    local settings = IconButton(header, 'gear', 18, 'Panel settings', function()
        RoguiToggleSettings()
    end)
    S.settingsButton = settings

    local pin = IconButton(header, 'pin', 18, 'Pin the panel', function()
        S.config.pinned = not S.config.pinned
        Save()
        S.lastChange = S.clock
        RoguiRender()
    end)
    S.pinButton = pin

    local collapse = IconButton(header, 'collapse', 18, 'Collapse to a strip', function()
        S.collapsed = not S.collapsed
        S.config.collapsed = S.collapsed
        Save()
        RoguiRender()
    end)
    S.collapseButton = collapse

    local previous = IconButton(header, 'arrow-left', 18, 'Previous page', function()
        if S.page > 0 then S.page = S.page - 1; S.config.page = S.page; Save(); RoguiRender() end
    end)
    S.pagePrev = previous

    local following = IconButton(header, 'arrow-right', 18, 'Next page', function()
        if S.page < S.pageCount - 1 then S.page = S.page + 1; S.config.page = S.page; Save(); RoguiRender() end
    end)
    S.pageNext = following

    S.pageLabel = Text(header, '', M('smallSize'))
    S.pageLabel:SetColor(color('textFaint'))

    -- Dragging: the header is the handle.
    header.HandleEvent = function(self, event)
        local modifiers = event.Modifiers
        if event.Type == 'ButtonPress' and modifiers and modifiers.Left then
            local mouseX, mouseY = event.MouseX or 0, event.MouseY or 0
            local originX, originY = S.panel.Left(), S.panel.Top()
            local drag = S.Dragger()
            drag.OnMove = function(dragger, x, y)
                local nextX = originX + (x - mouseX)
                local nextY = originY + (y - mouseY)
                -- A drag is the player overriding the slot: stop following.
                if S.config.attach then
                    S.config.attach = false
                    S.bridgeRect = false
                end
                S.config.x = S.Layout.InvScaleNumber(nextX)
                S.config.y = S.Layout.InvScaleNumber(nextY)
                S.panel.Left:Set(nextX)
                S.panel.Top:Set(nextY)
                S.lastChange = S.clock
            end
            drag.OnRelease = function(dragger)
                Save()
                dragger:Destroy()
            end
            drag.OnCancel = function(dragger) dragger:Destroy() end
            PostDragger(self:GetRootFrame(), event.KeyCode, drag)
            return true
        end
        return false
    end
end

local function BuildSettings()
    local rows = {
        { key = 'preset', label = 'Layout', values = S.theme.RoguiEnums().presets },
        { key = 'dock', label = 'Dock', values = S.theme.RoguiEnums().docks },
        { key = 'hideMode', label = 'Hide', values = S.theme.RoguiEnums().hideModes },
        { key = 'rows', label = 'Rows', values = { 1, 2, 3, 4 } },
        { key = 'attach', label = 'Attach to mod panel', values = { true, false } },
        { key = 'ownCards', label = 'Own cards', values = { false, true } },
        { key = 'source', label = 'Data', values = { 'auto', 'bridge', 'demo' } },
        { key = 'originalPanel', label = 'Mod panel', values = S.theme.RoguiEnums().originalPanels },
    }
    -- Its own plate on the root frame, not a list painted on top of the sheet:
    -- as a child of the sheet it inherited a translucent fill and landed on the
    -- header, which is what the screenshot showed.
    local menu = S.Group(GetFrame(0))
    menu.Depth:Set(S.depth + 30)
    menu:EnableHitTest()
    S.settings = menu

    -- Swallow clicks so a menu click never reaches the map or the sheet.
    menu.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' or event.Type == 'ButtonRelease' or event.Type == 'ButtonDClick' then
            return true
        end
        return false
    end

    local shadow = Panel(menu, color('shadow'))
    shadow.Depth:Set(S.depth + 29)
    shadow:DisableHitTest()
    menu.shadow = shadow

    local bg = Panel(menu, color('menuFill'))
    bg.Depth:Set(S.depth + 30)
    bg:EnableHitTest()
    bg:UseAlphaHitTest(false)
    menu.bg = bg

    local edge = Panel(menu, color('menuEdge'))
    edge.Depth:Set(S.depth + 31)
    edge:DisableHitTest()
    menu.edge = edge

    local head = Panel(menu, color('menuHead'))
    head.Depth:Set(S.depth + 31)
    head:DisableHitTest()
    menu.head = head

    local title = Text(menu, 'SETTINGS', M('smallSize'))
    title:SetColor(color('textFaint'))
    title.Depth:Set(S.depth + 33)
    menu.title = title

    local close = Text(menu, 'x', M('titleSize'))
    close:SetColor(color('textDim'))
    close:EnableHitTest()
    close.Depth:Set(S.depth + 33)
    close.HandleEvent = function(self, event)
        if OnLeftPress(event) then
            S.settingsOpen = false
            RoguiRender()
            return true
        end
        return false
    end
    menu.close = close

    local i
    for i = 1, table.getn(rows) do
        local row = rows[i]
        local button = Panel(menu, color('menuRow'))
        button.Depth:Set(S.depth + 32)
        button:EnableHitTest()
        button:UseAlphaHitTest(false)
        button.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' then
                self:SetSolidColor(color('menuRowHover'))
            elseif event.Type == 'MouseExit' then
                self:SetSolidColor(color('menuRow'))
            elseif OnLeftPress(event) then
                CycleConfig(row.key, row.values)
                return true
            end
            return false
        end

        local label = Text(menu, row.label, M('valueSize'))
        label:SetColor(color('textDim'))
        label:SetNewClipToWidth(true)
        label.Depth:Set(S.depth + 33)

        local value = Text(menu, '', M('valueSize'))
        value:SetColor(color('accent'))
        value.Depth:Set(S.depth + 33)

        local line = Panel(menu, color('separator'))
        line.Depth:Set(S.depth + 32)
        line:DisableHitTest()

        row.value = value
        row.button = button
        row.labelText = label
        row.line = line
    end
    S.settingsRows = rows

    local reset = Text(menu, 'Reset position', M('valueSize'))
    reset:SetColor(color('accent'))
    reset:EnableHitTest()
    reset.Depth:Set(S.depth + 33)
    reset.HandleEvent = function(self, event)
        if OnLeftPress(event) then
            S.config.x = nil
            S.config.y = nil
            S.page = 0
            S.config.page = 0
            Save()
            RoguiRender()
            return true
        end
        return false
    end
    S.settingsReset = reset
    TreeVisible(menu, false)
end

-- ---------------------------------------------------------------- edge tab

--- The little arrow strip on the screen border. Stock FA panels hide behind one
--- of these; ours hides the whole sheet, not just its body, and stays visible
--- while the sheet is hidden so the way back is always there.
local function BuildTab()
    local frame = GetFrame(0)
    local tab = S.Group(frame)
    tab.Depth:Set(S.depth + 2)
    tab:EnableHitTest()
    S.Layout.SetDimensions(tab, sc(M('tabW')), sc(M('tabH')))
    S.tab = tab

    local bg = Panel(tab, color('tabFill'))
    S.Layout.FillParent(bg, tab)
    bg:EnableHitTest()
    bg:UseAlphaHitTest(false)
    bg.Depth:Set(S.depth + 2)
    tab.bg = bg

    -- The stripe points at the screen edge the tab hangs on.
    local edge = Panel(tab, color('accent'))
    edge:DisableHitTest()
    edge.Depth:Set(S.depth + 3)
    tab.edge = edge

    tab.arrow = Icon(tab, 'arrow-up')
    tab.arrow.Depth:Set(S.depth + 4)
    S.Layout.SetDimensions(tab.arrow, sc(M('tabIcon')), sc(M('tabIcon')))

    local function Click()
        RoguiToggleTab()
        return true
    end
    local function Hover(inside)
        if S.tab and S.tab.bg then
            S.tab.bg:SetSolidColor(color(inside and 'tabHover' or 'tabFill'))
        end
        if inside then
            S.hovering = true
            S.config.lastInteraction = S.clock
        else
            S.hovering = false
        end
    end

    local function Handle(self, event)
        local kind = event.Type
        if OnLeftPress(event) then return Click()
        elseif kind == 'MouseEnter' then
            Hover(true)
        elseif kind == 'MouseExit' then
            Hover(false)
        end
        return false
    end
    tab.HandleEvent = Handle
    bg.HandleEvent = Handle

    TreeVisible(tab, false)
end

--- Place the tab on the screen edge of the current dock, and flip its arrow:
--- pointing at the edge while the panel is open ("tuck it away"), pointing back
--- into the screen while it is hidden ("bring it back").
local function LayoutTab(panelX, panelY, panelW, panelH)
    local tab = S.tab
    if not tab then return end
    local frame = GetFrame(0)
    local dock = S.plan and S.plan.dock or 'top'
    local long, short, icon = M('tabW'), M('tabH'), M('tabIcon')
    local hiddenNow = S.tabHidden
    local width, height, x, y, arrow, edgeW, edgeH, edgeX, edgeY

    if dock == 'top' or dock == 'bottom' then
        width, height = sc(long), sc(short)
        x = panelX
        if dock == 'top' then
            y = frame.Top()
            arrow = hiddenNow and 'arrow-down' or 'arrow-up'
            edgeW, edgeH, edgeX, edgeY = width, sc(2), 0, 0
        else
            y = frame.Bottom() - height
            arrow = hiddenNow and 'arrow-up' or 'arrow-down'
            edgeW, edgeH, edgeX, edgeY = width, sc(2), 0, height - sc(2)
        end
    elseif dock == 'left' then
        width, height = sc(short), sc(long)
        y = panelY
        x = frame.Left()
        arrow = hiddenNow and 'arrow-right' or 'arrow-left'
        edgeW, edgeH, edgeX, edgeY = sc(2), height, 0, 0
    else
        width, height = sc(short), sc(long)
        y = panelY
        x = frame.Right() - width
        arrow = hiddenNow and 'arrow-left' or 'arrow-right'
        edgeW, edgeH, edgeX, edgeY = sc(2), height, width - sc(2), 0
    end

    -- Keep the tab on screen even if the panel was dragged somewhere odd.
    if x < frame.Left() then x = frame.Left() end
    if y < frame.Top() then y = frame.Top() end
    if x + width > frame.Right() then x = frame.Right() - width end
    if y + height > frame.Bottom() then y = frame.Bottom() - height end

    S.Layout.SetDimensions(tab, width, height)
    tab.Left:Set(x)
    tab.Top:Set(y)
    tab.bg:SetSolidColor(color('tabFill'))
    S.Layout.SetDimensions(tab.edge, edgeW, edgeH)
    S.Layout.AtLeftTopIn(tab.edge, tab, edgeX, edgeY)
    S.Layout.SetDimensions(tab.arrow, sc(icon), sc(icon))
    S.Layout.AtLeftTopIn(tab.arrow, tab,
        math.floor((width - sc(icon)) / 2), math.floor((height - sc(icon)) / 2))
    if tab.arrowName ~= arrow then
        tab.arrowName = arrow
        tab.arrow:SetTexture(S.metadata.location .. '/textures/' .. arrow .. '.dds')
    end
end

--- Hide or show the panel from the edge tab. Returns the new hidden state.
function RoguiToggleTab()
    S.tabHidden = not S.tabHidden
    S.config.tabHidden = S.tabHidden
    Save()
    S.lastChange = S.clock
    if not S.tabHidden and S.Tooltip then S.Tooltip.DestroyMouseoverDisplay() end
    RoguiRender()
    LOG('tab ' .. (S.tabHidden and 'hidden' or 'shown'))
    return S.tabHidden
end

--- Create the panel. Called once from the gamemain hook.
function Create(metadata)
    if S.panel or S.destroyed then return end
    S.metadata = metadata
    S.dormant = false
    local location = metadata.location

    S.catalog = import(location .. '/lua/catalog.lua')
    S.theme = import(location .. '/lua/theme.lua')
    S.layout = import(location .. '/lua/layout.lua')
    S.prefs = import(location .. '/lua/prefs.lua')
    S.provider = import(location .. '/lua/provider.lua')
    S.provider.RoguiProviderInit({ catalog = S.catalog, location = location })
    -- Take over the roguelike mod's own panels, in memory only: its stat panel
    -- and its offer window are replaced by this one. If the mod is absent this
    -- is a no-op and the provider falls back to the demo feed.
    S.provider.RoguiTakeover()

    -- Is Roguelike Mode here at all? Everything this mod draws is that mod's
    -- data in another shape, so the answer decides whether we build anything.
    S.modPresent = S.provider.RoguiModPresent() == true

    S.UI = import('/lua/ui/uiutil.lua')
    S.Layout = import('/lua/maui/layouthelpers.lua')
    S.Tooltip = import('/lua/ui/game/tooltip.lua')
    S.Dragger = import('/lua/maui/dragger.lua').Dragger
    S.Bitmap = import('/lua/maui/bitmap.lua').Bitmap
    S.Group = import('/lua/maui/group.lua').Group

    S.language = rawget(_G, '__language') or 'us'
    S.config = S.prefs.RoguiLoad()

    -- Without Roguelike Mode there is nothing to draw: no panel, no tab, no work
    -- behind the scenes. The demo feed exists for the test suite and for looking
    -- at the layout in a sandbox, and it is off in a player profile.
    if not S.modPresent and S.config.demo ~= true then
        S.dormant = true
        LOG('Roguelike Mode (roguelike-mode-v32) is not enabled: staying dormant -'
            .. ' no panel, no tab, no stats. Enable the two mods together.')
        return
    end
    S.collapsed = S.config.collapsed == true
    S.page = S.config.page or 0

    local frame = GetFrame(0)
    local depth = math.min(frame:GetTopmostDepth() + 10, 90)
    S.depth = depth

    local panel = S.Group(frame)
    panel.Depth:Set(depth)
    panel:EnableHitTest()
    S.panel = panel

    local shadow = Panel(panel, color('shadow'))
    shadow.Depth:Set(depth + 1)
    S.shadow = shadow
    local bg = Panel(panel, color('panel'))
    bg.Depth:Set(depth + 2)
    S.bg = bg
    local edge = Panel(panel, color('panelEdge'))
    edge.Depth:Set(depth + 2)
    S.edge = edge
    local bar = Panel(panel, color('header'))
    bar.Depth:Set(depth + 3)
    S.bar = bar
    local stripe = Panel(panel, color('accent'))
    stripe.Depth:Set(depth + 4)
    S.stripe = stripe

    BuildHeader()
    BuildRails()
    BuildCells()
    BuildSettings()

    local empty = Text(panel, '', M('valueSize'))
    empty:SetColor(color('textDim'))
    empty:SetNewClipToWidth(true)
    empty.Depth:Set(depth + 5)
    S.empty = empty
    MarkTreeHidden(empty, true)

    -- Swallow clicks so the map does not receive them.
    local function Swallow(self, event)
        local kind = event.Type
        if kind == 'ButtonPress' or kind == 'ButtonRelease' or kind == 'ButtonDClick'
            or kind == 'WheelRotation' or kind == 'MouseMotion' then
            return true
        end
        return false
    end
    panel.HandleEvent = function(self, event)
        if event.Type == 'MouseEnter' then
            S.hovering = true
            S.config.lastInteraction = S.clock
        elseif event.Type == 'MouseExit' then
            S.hovering = false
        end
        return false
    end
    bg.HandleEvent = Swallow
    bar.HandleEvent = bar.HandleEvent or Swallow

    BuildCards()
    BuildTab()
    S.tabHidden = S.config.tabHidden == true

    -- Per-frame tick: source refresh, idle fade, visibility.
    panel:SetNeedsFrameUpdate(true)
    panel.OnFrame = function(self, delta)
        if S.destroyed then return end
        S.clock = S.clock + (delta or 0)
        S.tick = S.tick + (delta or 0)
        S.provider.RoguiAdvance(delta or 0)
        if S.tick < 0.25 then return end
        S.tick = 0
        RoguiTick()
    end

    S.ready = true
    S.lastChange = S.clock
    -- The player may have asked for the mod's own panel back.
    S.provider.RoguiSetOriginal(S.config.originalPanel == 'show', S.clock)
    -- Resolve the data source before the first paint: otherwise the panel
    -- spends one frame empty while the timer waits for its first tick.
    RoguiTick()
    RoguiRender()
    LOG('ready version=' .. tostring(metadata.version) .. ' language=' .. tostring(S.language))
end

--- Periodic work: refresh the feed, then redraw only when something changed.
function RoguiTick()
    if not S.ready or S.destroyed then return end
    local ok, err = pcall(function()
        local payload, source = S.provider.RoguiRefresh(S.config.source, S.clock)
        if source ~= S.source then
            LOG('source ' .. tostring(S.source) .. ' -> ' .. tostring(source))
        end
        S.source = source
        if payload then
            local serial = payload.offerSerial
            local fresh = serial ~= nil and serial ~= S.offerSerial
            -- Repaint throttled: kill progress and income change every beat,
            -- and a relayout of every cell on each of them is wasted work.
            local due = S.clock - (S.lastPaint or -1) >= 0.2
            if (payload ~= S.payload or fresh) and (fresh or due) then
                S.payload = payload
                S.lastPaint = S.clock
                S.lastChange = S.clock
                RoguiRender()
            end
        end
        ApplyVisibility()
        S.provider.RoguiEnforceOriginal(S.clock)
        local rect = false
        if S.provider.RoguiPanelRect then
            local rok, value = pcall(S.provider.RoguiPanelRect)
            if rok and type(value) == 'table' then rect = value end
        end
        if rect ~= S.bridgeRect then
            S.bridgeRect = rect
            if rect and not S.slotLogged then
                S.slotLogged = true
                LOG('slot ' .. tostring(math.floor(rect.left)) .. ','
                    .. tostring(math.floor(rect.top)) .. ' '
                    .. tostring(math.floor(rect.width or 0)) .. 'x'
                    .. tostring(math.floor(rect.height or 0))
                    .. (rect.design and ' (design units)' or ''))
            end
            RoguiRender()
        end
        ShowOffer(S.payload)
    end)
    if not ok then
        S.failures = S.failures + 1
        if S.failures <= 3 then
            WARN_ONCE('tick', 'tick failed: ' .. tostring(err))
        end
    end
end

--- Called from UserSync so a bridge payload is picked up without waiting for
--- the timer.
function RoguiUpdate(payload)
    if not S.ready or S.destroyed then return end
    -- Real source first: the roguelike mod publishes Sync.RLX on every beat and
    -- the engine clears Sync after the frame, so it has to be read here.
    local changed = false
    local ok, adopted = pcall(S.provider.RoguiSync, rawget(_G, 'Sync'))
    if ok then changed = adopted == true end
    if payload then
        -- A companion that writes Sync.RoguelikeUI or calls Push directly. The
        -- sim sends a fresh table every beat; adopt it at most twice a second
        -- so the panel is not relaid out on every sync.
        if S.clock - (S.lastPush or -10) >= 0.5 then
            S.lastPush = S.clock
            S.provider.RoguiPush(payload)
            changed = true
        end
    end
    -- A new offer must be on screen immediately; anything else can wait for the
    -- panel's own timer.
    if changed then S.lastSyncRender = S.clock end
    RoguiTick()
end

--- Cutscene state, from the NISMode hook.
function RoguiSetNIS(state)
    local active = state == 'on' or state == true
    if active == S.nis then return end
    S.nis = active
    if S.panel then
        if active then
            if S.Tooltip then S.Tooltip.DestroyMouseoverDisplay() end
            -- An offer that is on screen when the cutscene starts is put back
            -- in the queue instead of being lost with the window.
            if S.payload and S.payload.offer then S.offerPending = true end
            RenderCards(false, false)
        end
        ApplyVisibility()
        if not active then
            S.lastChange = S.clock
            ShowOffer(S.payload)
        end
    end
end

--- Game UI visibility, from the HideGameUI hook.
function RoguiSetGameUIHidden(hidden)
    local value = hidden == true
    if value == S.gameUIHidden then return end
    S.gameUIHidden = value
    if value and S.Tooltip then S.Tooltip.DestroyMouseoverDisplay() end
    if S.panel then
        ApplyVisibility()
        if value then RenderCards(false, false) else ShowOffer(S.payload) end
    end
end

-- ---------------------------------------------------------------- render

local SETTINGS_W = 250
local SETTINGS_ROW = 24

--- Place the settings plate: beside the sheet when there is room, otherwise on
--- the free side of it, always fully on screen and never on top of the header.
local function LayoutSettings(sheetX, sheetY, sheetW, sheetH)
    local menu = S.settings
    if not menu then return end
    local rows = S.settingsRows or {}
    local count = table.getn(rows)
    local width = sc(SETTINGS_W)
    local height = sc(24 + count * SETTINGS_ROW + 28)
    local frame = GetFrame(0)
    local x = sheetX + sheetW + sc(6)
    if x + width > frame.Right() then x = sheetX - width - sc(6) end
    if x < frame.Left() then x = frame.Right() - width end
    if x < frame.Left() then x = frame.Left() end
    local y = sheetY
    if y + height > frame.Bottom() then y = frame.Bottom() - height end
    if y < frame.Top() then y = frame.Top() end

    menu.Left:Set(x)
    menu.Top:Set(y)
    S.Layout.SetDimensions(menu, width, height)
    S.Layout.SetDimensions(menu.shadow, width + sc(4), height + sc(5))
    S.Layout.AtLeftTopIn(menu.shadow, menu, sc(2), sc(3))
    S.Layout.FillParent(menu.bg, menu)
    S.Layout.SetDimensions(menu.edge, width, sc(1))
    S.Layout.AtLeftTopIn(menu.edge, menu, 0, 0)
    S.Layout.SetDimensions(menu.head, width, sc(22))
    S.Layout.AtLeftTopIn(menu.head, menu, 0, 0)
    S.Layout.AtLeftTopIn(menu.title, menu, sc(10), sc(6))
    S.Layout.AtRightIn(menu.close, menu, sc(10))
    S.Layout.AtTopIn(menu.close, menu, sc(4))

    local i
    for i = 1, count do
        local row = rows[i]
        local top = 24 + (i - 1) * SETTINGS_ROW
        S.Layout.SetDimensions(row.button, width - sc(12), sc(SETTINGS_ROW - 1))
        S.Layout.AtLeftTopIn(row.button, menu, sc(6), sc(top))
        S.Layout.SetDimensions(row.labelText, width - sc(150), sc(M('valueSize') + 4))
        S.Layout.AtLeftTopIn(row.labelText, menu, sc(12), sc(top + 6))
        S.Layout.AtRightIn(row.value, menu, sc(12))
        S.Layout.AtTopIn(row.value, menu, sc(top + 6))
        S.Layout.SetDimensions(row.line, width - sc(12), sc(1))
        S.Layout.AtLeftTopIn(row.line, menu, sc(6), sc(top + SETTINGS_ROW - 1))
    end
    if S.settingsReset then
        S.Layout.AtLeftTopIn(S.settingsReset, menu, sc(12), sc(24 + count * SETTINGS_ROW + 8))
    end
end

local function LayoutPanel()
    local plan = S.plan
    local width, height, x, y = PanelGeometry()
    local panel = S.panel
    panel.Left:Set(x)
    panel.Top:Set(y)
    S.Layout.SetDimensions(panel, width, height)

    S.Layout.SetDimensions(S.shadow, width + sc(4), height + sc(4))
    S.Layout.AtLeftTopIn(S.shadow, panel, sc(2), sc(3))
    S.Layout.FillParent(S.bg, panel)
    S.Layout.SetDimensions(S.edge, width, sc(1))
    S.Layout.AtLeftTopIn(S.edge, panel, 0, 0)
    S.Layout.SetDimensions(S.bar, width, sc(plan.headerH))
    S.Layout.AtLeftTopIn(S.bar, panel, 0, 0)
    S.Layout.SetDimensions(S.stripe, sc(44), sc(2))
    S.Layout.AtLeftTopIn(S.stripe, panel, sc(plan.padding), sc(plan.headerH - 2))

    local header = S.header
    S.Layout.SetDimensions(header, width, sc(plan.headerH))
    S.Layout.AtLeftTopIn(header, panel, 0, 0)
    -- The right cluster (gear, collapse, pin, pager) owns the last 130 units.
    -- Title, picks and badge only get what is left, and anything that does not
    -- fit is dropped instead of being painted over the buttons.
    local rightCluster = sc(132)
    local leftRoom = width - rightCluster
    S.Layout.SetDimensions(S.title, math.max(sc(40), leftRoom - sc(plan.padding)), sc(plan.headerH))
    S.Layout.AtLeftTopIn(S.title, header, sc(plan.padding), sc(5))
    S.Layout.AtLeftTopIn(S.more, header, sc(plan.padding + 60), sc(7))
    local showPicks = leftRoom >= sc(plan.padding + 82 + 56)
    MarkHidden(S.picks, not showPicks)
    S.Layout.AtLeftTopIn(S.picks, header, sc(plan.padding + 84), sc(6))
    local showBadge = leftRoom >= sc(plan.padding + 150 + 96)
    MarkHidden(S.badge, not showBadge)
    S.Layout.AtLeftTopIn(S.badge, header, sc(plan.padding + 152), sc(7))
    S.Layout.AtRightIn(S.settingsButton, header, sc(plan.padding + 4))
    S.Layout.AtTopIn(S.settingsButton, header, sc(3))
    S.Layout.AtRightIn(S.collapseButton, header, sc(plan.padding + 26))
    S.Layout.AtTopIn(S.collapseButton, header, sc(3))
    S.Layout.AtRightIn(S.pinButton, header, sc(plan.padding + 48))
    S.Layout.AtTopIn(S.pinButton, header, sc(3))
    local pagesVisible = S.pageCount > 1
    MarkTreeHidden(S.pagePrev, not pagesVisible)
    MarkTreeHidden(S.pageNext, not pagesVisible)
    MarkHidden(S.pageLabel, not pagesVisible)
    S.Layout.AtRightIn(S.pageNext, header, sc(plan.padding + 68))
    S.Layout.AtTopIn(S.pageNext, header, sc(3))
    S.Layout.AtRightIn(S.pageLabel, header, sc(plan.padding + 90))
    S.Layout.AtTopIn(S.pageLabel, header, sc(7))
    S.Layout.AtRightIn(S.pagePrev, header, sc(plan.padding + 122))
    S.Layout.AtTopIn(S.pagePrev, header, sc(3))
    S.pageLabel:SetText(tostring(S.page + 1) .. '/' .. tostring(S.pageCount))

    if S.settings then LayoutSettings(x, y, width, height) end

    if S.tab then LayoutTab(x, y, width, height) end
end

local function RenderCells()
    local plan = S.plan
    if S.empty then
        local nothing = table.getn(S.filtered or {}) == 0
        MarkTreeHidden(S.empty, not nothing or S.collapsed)
        if nothing and not S.collapsed then
            S.empty:SetText(T({
                us = 'No stats yet - take a card',
                ru = 'Статов пока нет — возьмите карту',
            }))
            S.Layout.SetDimensions(S.empty, sc(plan.width - plan.padding * 2), sc(M('valueSize') + 4))
            S.Layout.AtLeftTopIn(S.empty, S.panel, sc(plan.padding), sc(plan.headerH + 6))
            S.empty.Depth:Set(S.depth + 5)
        end
    end
    local placed = S.placed or {}
    local payload = S.payload
    local collapsed = S.collapsed
    local i
    local categories = S.catalog.RoguiCategories()
    local categoryById = {}
    local c
    for c = 1, table.getn(categories) do categoryById[categories[c].id] = categories[c] end

    -- rails first: one chip per category on the current page
    local railIndex = 0
    for i = 1, MAX_CELLS do
        local cell = S.cells[i]
        local slot = placed[i]
        -- No pages any more, so the saved page index cannot hide anything: a
        -- stale `page = 1` from the multi-page builds used to leave the body
        -- empty while the header still drew.
        local show = slot ~= nil and not collapsed
        MarkTreeHidden(cell.bg, not show)
        if not show then cell.bg:DisableHitTest() end
        if show then
            local entry = S.filtered[slot.index]
            cell.SetEntry(entry)
            local value = payload and payload.stats and payload.stats[entry.id] or nil
            local tone = S.catalog.RoguiValueTone(entry, value)
            S.Layout.SetDimensions(cell.bg, sc(plan.cellW), sc(plan.cellH))
            S.Layout.AtLeftTopIn(cell.bg, S.panel, sc(slot.x), sc(slot.y))
            cell.bg:UseAlphaHitTest(false)
            cell.bg.Depth:Set(S.depth + 3)
            cell.bg:SetSolidColor(color('cell'))
            cell.bg:UseAlphaHitTest(false)
            cell.bg:EnableHitTest()
            S.Layout.SetDimensions(cell.accent, sc(plan.cellW), sc(2))
            S.Layout.AtLeftTopIn(cell.accent, cell.bg, 0, 0)
            cell.accent:SetSolidColor(S.theme.RoguiCategoryColor(entry.category))
            cell.accent.Depth:Set(S.depth + 4)
            local iconSize = plan.iconSize or M('iconSize')
            S.Layout.SetDimensions(cell.icon, sc(iconSize), sc(iconSize))
            S.Layout.AtLeftTopIn(cell.icon, cell.bg,
                sc(math.floor((plan.cellW - iconSize) / 2)), sc(M('iconTop')))
            cell.icon:SetTexture(S.metadata.location .. '/textures/' .. entry.icon .. '.dds')
            cell.icon.Depth:Set(S.depth + 5)
            -- Text.Width follows the string advance, so centring works without
            -- measuring anything ourselves (maui/text.lua:52).
            S.Layout.AtHorizontalCenterIn(cell.value, cell.bg, 0)
            S.Layout.AtTopIn(cell.value, cell.bg, sc(plan.cellH - M('valueSize') - 3))
            -- Too narrow for a number: the icon alone still tells you the stat.
            MarkHidden(cell.value, plan.iconOnly == true)
            cell.value:SetText(S.catalog.RoguiFormatValue(entry, value))
            cell.value:SetColor(toneColor(tone))
            cell.value.Depth:Set(S.depth + 6)

            if slot.groupStart and plan.showRail then
                railIndex = railIndex + 1
                local rail = S.rails[railIndex]
                if rail then
                    local category = categoryById[slot.category]
                    MarkTreeHidden(rail.bg, false)
                    S.Layout.SetDimensions(rail.bg, sc(plan.cellW), sc(M('railH')))
                    S.Layout.AtLeftTopIn(rail.bg, S.panel, sc(slot.x), sc(slot.y - M('railH') - 2))
                    rail.bg:SetSolidColor(color('rail'))
                    rail.bg.Depth:Set(S.depth + 2)
                    -- A label that cannot fit is worse than no label: it gets
                    -- clipped to 'Shiel' / 'Econo'. Measure crudely (FA gives no
                    -- text advance here) and fall back to the icon alone.
                    local labelText = T(category.name)
                    local maxChars = math.floor((plan.cellW - 15) / (M('smallSize') * 0.52))
                    local showLabel = plan.showHeader and string.len(labelText) <= maxChars
                    MarkHidden(rail.label, not showLabel)
                    S.Layout.SetDimensions(rail.icon, sc(11), sc(11))
                    S.Layout.AtLeftTopIn(rail.icon, rail.bg, sc(2), sc(2))
                    rail.icon:SetTexture(S.metadata.location .. '/textures/' .. category.icon .. '.dds')
                    rail.icon:SetSolidColor('66ffffff')
                    if showLabel then
                        S.Layout.AtLeftTopIn(rail.label, rail.bg, sc(15), sc(0))
                        S.Layout.SetWidth(rail.label, sc(plan.cellW - 16))
                        rail.label:SetNewClipToWidth(true)
                        rail.label:SetText(labelText)
                    end
                end
            end
        end
    end
    -- clear unused rails/cells
    for i = railIndex + 1, MAX_RAILS do
        if S.rails[i] then MarkTreeHidden(S.rails[i].bg, true) end
    end
    for i = table.getn(placed) + 1, MAX_CELLS do
        if S.cells[i] then MarkTreeHidden(S.cells[i].bg, true) end
    end
    S.railCount = railIndex
end

local function RenderHeader()
    local payload = S.payload
    local picks = payload and payload.picks
    if type(picks) == 'number' then
        S.picks:SetText('PICKS ' .. tostring(picks))
    else
        S.picks:SetText('')
    end
    -- `plan` here used to be an undeclared global. FAF is built with
    -- strict globals, so that one line raised "access to nonexistent global
    -- variable plan" and killed the whole render: header on screen, body empty
    -- (game_238023_28346884.log:2499). Read it from the state instead.
    local plan = S.plan
    local hidden = (plan and plan.hidden) or 0
    if hidden > 0 and S.more then
        S.more:SetText('+' .. tostring(hidden))
    elseif S.more then
        S.more:SetText('')
    end
    if S.source == 'demo' then
        -- 'DEMO FEED' on its own does not say why there is no data. Ask the
        -- bridge: no mod -> the sim mod is not in this lobby; waiting -> it is,
        -- but the game has not published a beat yet.
        local link = ''
        if S.provider.RoguiLinkStatus then
            local ok, text = pcall(S.provider.RoguiLinkStatus)
            if ok and type(text) == 'string' then link = text end
        end
        if string.find(link, 'no mod') then
            S.badge:SetText('NO LINK')
            S.badge:SetColor(color('bad'))
        elseif string.find(link, 'waiting') then
            S.badge:SetText('WAITING')
            S.badge:SetColor(color('demoBadge'))
        else
            S.badge:SetText('DEMO FEED')
            S.badge:SetColor(color('demoBadge'))
        end
    elseif payload and type(payload.className) == 'string' and payload.className ~= '' then
        -- The mod's class system: which class this army picked, if any.
        S.badge:SetText('CLASS ' .. string.upper(payload.className))
        S.badge:SetColor(color('accent'))
    else
        S.badge:SetText('')
    end
    S.pinButton:SetSolidColor(S.config.pinned and '33ffffff' or '00000000')
    local rows = S.settingsRows or {}
    local i
    for i = 1, table.getn(rows) do
        local row = rows[i]
        local value = S.config[row.key]
        local text = tostring(value)
        if row.key == 'hideMode' then
            if value == 'follow_ui' then text = 'with the game UI'
            elseif value == 'idle_fade' then text = 'on idle'
            elseif value == 'always' then text = 'always on' end
        elseif row.key == 'showZeros' then
            text = value and 'yes' or 'no'
        elseif row.key == 'rails' then
            text = value and 'on' or 'off'
        elseif row.key == 'source' then
            text = tostring(value) .. ' (' .. tostring(S.source) .. ')'
        elseif row.key == 'originalPanel' then
            if value == 'show' then text = 'shown' else text = 'hidden' end
        end
        row.value:SetText(text)
    end
end

--- Redraw everything from the current payload and configuration.
function RoguiRender()
    if not S.panel or S.destroyed then return end
    -- Each step is guarded on its own and named in the log: a render that dies
    -- half way leaves a header and an empty body on screen, and without the step
    -- name that is indistinguishable from "no data".
    local function Step(name, fn)
        local ok, err = pcall(fn)
        if not ok then
            S.failures = S.failures + 1
            WARN_ONCE('render_' .. name, 'render step ' .. name .. ' failed: ' .. tostring(err))
        end
        return ok
    end
    Step('plan', RebuildPlan)
    Step('layout', LayoutPanel)
    Step('header', RenderHeader)
    Step('cells', RenderCells)
    Step('menu', function()
        if S.settings then TreeVisible(S.settings, S.settingsOpen and true or false) end
    end)
    S.applied = false
    Step('visible', ApplyVisibility)
    Step('cards', function()
        if OverlayAllowed() then ShowOffer(S.payload) else RenderCards(false, false) end
    end)
    local drawn = S.plan
    if drawn and S.sig ~= S.planSig then
        S.sig = S.planSig
        LOG('drawn cells=' .. tostring(table.getn(S.placed or {}))
            .. ' of ' .. tostring(table.getn(S.filtered or {}))
            .. ' cols=' .. tostring(drawn.columns)
            .. ' rows=' .. tostring(drawn.rows)
            .. ' page=' .. tostring(S.page) .. '/' .. tostring(drawn.pageCount)
            .. ' hidden=' .. tostring(drawn.hidden) .. ' failures=' .. tostring(S.failures))
    end
end

--- Tear down (called from the gamemain destroy hook).
function RoguiDestroy()
    S.destroyed = true
    if S.Tooltip then S.Tooltip.DestroyMouseoverDisplay() end
    if S.cardWindow then pcall(function() S.cardWindow:Destroy() end) end
    if S.panel then pcall(function() S.panel:Destroy() end) end
    S.panel = false
    S.cardWindow = false
    S.ready = false
end

--- The live configuration table (same object the settings menu edits). Exposed
--- so a test, or a companion mod, can flip a switch without a click.
function RoguiSettings()
    return S.config
end

--- Open or close the settings plate. One entry point for the gear button, the
--- close cross and the tests.
function RoguiToggleSettings(open)
    if open == true then
        S.settingsOpen = true
    elseif open == false then
        S.settingsOpen = false
    else
        S.settingsOpen = not S.settingsOpen
    end
    S.lastChange = S.clock
    RoguiRender()
    return S.settingsOpen
end

--- Small read-only snapshot of the panel state. Used by the smoke tests and
--- handy in the log when a player reports "the panel is empty".
function RoguiState()
    return {
        ready = S.ready,
        visible = S.visible,
        nis = S.nis,
        gameUIHidden = S.gameUIHidden,
        collapsed = S.collapsed,
        tabHidden = S.tabHidden,
        tabAllowed = S.tabAllowed,
        tabArrow = S.tab and S.tab.arrowName or nil,
        page = S.page,
        pageCount = S.pageCount,
        cells = table.getn(S.filtered or {}),
        placed = table.getn(S.placed or {}),
        source = S.source,
        offerVisible = S.offerVisible,
        offerPending = S.offerPending,
        settingsOpen = S.settingsOpen,
        settingsRows = table.getn(S.settingsRows or {}),
        settingsParent = S.settings and S.settings.parent or nil,
        settingsVisible = S.settings and S.settings.isHidden ~= true or nil,
        payloadPicks = S.payload and S.payload.picks or nil,
        className = S.payload and S.payload.className or nil,
        offerSerial = S.payload and S.payload.offerSerial or nil,
        rerolls = S.payload and S.payload.offerInfo and S.payload.offerInfo.rerolls or nil,
        bridge = S.provider and S.provider.RoguiBridgeStatus() or nil,
        failures = S.failures,
        dormant = S.dormant == true,
        modPresent = S.modPresent == true,
    }
end
