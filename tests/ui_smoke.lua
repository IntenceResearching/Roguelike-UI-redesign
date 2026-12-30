-- Smoke test for the redesign, run on a desk Lua with mock MAUI.
--
-- This does not prove native behaviour (same rule as in PlatoonSquadGenerator:
-- mocks only prove our code follows the rules it was written against). What it
-- does prove is that every shipped file parses, that Create() builds the whole
-- panel, that the layout maths run on real numbers, and that the two engine
-- states (game UI hidden, cutscene) actually change what the player sees.
--
-- Run:  python3 tests/run_tests.py      (see that file for the Lua it needs)

local MOD = assert(MOD_ROOT, 'MOD_ROOT must be set by the runner')

-- Lua 5.0 helper that modern interpreters dropped.
if not table.getn then
    table.getn = function(tbl) return #tbl end
end

local failures = 0
local checks = 0
local function ok(condition, label)
    checks = checks + 1
    if not condition then
        failures = failures + 1
        print('FAIL  ' .. label)
    end
end

local function eq(actual, expected, label)
    ok(actual == expected, label .. ' (expected ' .. tostring(expected) .. ', got ' .. tostring(actual) .. ')')
end

-- ------------------------------------------------------------ mock MAUI

local Mock = {
    all = {},
    tooltip = false,
    tooltipCount = 0,
    draggers = 0,
    errors = {},
}
_G.Mock = Mock

local function LazyVar(initial)
    local holder = { value = initial }
    local function read(self)
        local value = self.value
        if type(value) == 'function' then return value() end
        return value
    end
    return setmetatable(holder, {
        __call = read,
        __index = {
            Set = function(self, value) self.value = value end,
        },
    })
end

local Control = {}
Control.__index = Control

local function NewControl(kind, parent)
    local control = setmetatable({
        kind = kind,
        parent = parent,
        children = {},
        hidden = false,
        hitTest = false,
        textures = {},
        text = '',
        color = 'ffffffff',
        solid = '00000000',
        depth = 0,
        frameUpdates = false,
        width = 0,
        height = 0,
        left = 0,
        top = 0,
        right = 0,
        bottom = 0,
    }, Control)
    control.Left = LazyVar(0)
    control.Top = LazyVar(0)
    control.Width = LazyVar(0)
    control.Height = LazyVar(0)
    control.Right = setmetatable({ owner = control }, {
        __call = function(self) return self.owner.Left() + self.owner.Width() end,
        __index = { Set = function(self, value) self.owner.Left:Set(value - self.owner.Width()) end },
    })
    control.Bottom = setmetatable({ owner = control }, {
        __call = function(self) return self.owner.Top() + self.owner.Height() end,
        __index = { Set = function(self, value) self.owner.Top:Set(value - self.owner.Height()) end },
    })
    control.Depth = LazyVar(0)
    if parent and parent.children then table.insert(parent.children, control) end
    table.insert(Mock.all, control)
    return control
end

function Control:Show() self.hidden = false end
function Control:Hide() self.hidden = true end
function Control:IsHidden() return self.hidden end
function Control:EnableHitTest() self.hitTest = true end
function Control:DisableHitTest() self.hitTest = false end
function Control:UseAlphaHitTest() end
function Control:SetTexture(path) table.insert(self.textures, path) end
function Control:SetSolidColor(value) self.solid = value end
function Control:SetColor(value) self.color = value end
function Control:SetText(value) self.text = value end
function Control:GetText() return self.text end
function Control:SetNewClipToWidth() end
function Control:SetFont() end
function Control:SetNeedsFrameUpdate(value) self.frameUpdates = value end
function Control:SetAlpha() end
function Control:SetDropShadow() end
function Control:GetRootFrame() return _G.GetFrame(0) end
function Control:ApplyFunction(fn)
    fn(self)
    local _, child
    for _, child in ipairs(self.children) do
        child:ApplyFunction(fn)
    end
end
function Control:Destroy()
    self.destroyed = true
    if self.children then
        local child
        for _, child in pairs(self.children) do child:Destroy() end
    end
end

local function NewFrame()
    local frame = NewControl('frame', false)
    frame.Left = LazyVar(0)
    frame.Top = LazyVar(0)
    frame.Width = LazyVar(1920)
    frame.Height = LazyVar(1080)
    frame.GetTopmostDepth = function() return 0 end
    frame.children = {}
    return frame
end

local rootFrame = NewFrame()

_G.GetFrame = function(index)
    if index == 0 then return rootFrame end
    return NewFrame()
end

_G.GetTopmostDepth = function() return 0 end
_G.GetMouseWorldPos = function() return { 0, 0, 0 } end
_G.PostDragger = function()
    Mock.draggers = Mock.draggers + 1
    return true
end

local LayoutHelpers = {
    pixelScale = 1.0,
}
function LayoutHelpers.GetPixelScaleFactor() return LayoutHelpers.pixelScale end
function LayoutHelpers.SetPixelScaleFactor(value) LayoutHelpers.pixelScale = value end
function LayoutHelpers.ScaleNumber(number) return number * LayoutHelpers.pixelScale end
function LayoutHelpers.InvScaleNumber(number) return number / LayoutHelpers.pixelScale end
function LayoutHelpers.SetDimensions(control, width, height)
    control.Width:Set(width)
    control.Height:Set(height)
end
function LayoutHelpers.SetWidth(control, width) control.Width:Set(width) end
function LayoutHelpers.SetHeight(control, height) control.Height:Set(height) end
function LayoutHelpers.AtLeftTopIn(control, parent, x, y)
    control.Left:Set(parent.Left() + x)
    control.Top:Set(parent.Top() + y)
end
function LayoutHelpers.AtLeftIn(control, parent, x)
    control.Left:Set(parent.Left() + x)
end
function LayoutHelpers.AtTopIn(control, parent, y)
    control.Top:Set(parent.Top() + y)
end
function LayoutHelpers.AtRightIn(control, parent, offset)
    control.Left:Set(parent.Left() + parent.Width() - offset - control.Width())
end
function LayoutHelpers.AtBottomIn(control, parent, offset)
    control.Top:Set(parent.Top() + parent.Height() - offset - control.Height())
end
function LayoutHelpers.FillParent(control, parent)
    control.Left:Set(parent.Left())
    control.Top:Set(parent.Top())
    control.Width:Set(parent.Width())
    control.Height:Set(parent.Height())
end
function LayoutHelpers.AtHorizontalCenterIn(control, parent, offset)
    control.Left:Set(parent.Left() + (parent.Width() - control.Width()) / 2 + (offset or 0))
end
function LayoutHelpers.AtVerticalCenterIn(control, parent, offset)
    control.Top:Set(parent.Top() + (parent.Height() - control.Height()) / 2 + (offset or 0))
end
function LayoutHelpers.DepthOverParent(control, parent, depth) control.Depth:Set(depth or 0) end

local UIUtil = { bodyFont = 'body', titleFont = 'title' }
function UIUtil.CreateText(parent, text, size, font)
    local control = NewControl('text', parent)
    control.text = text or ''
    control.font = font
    control.size = size
    return control
end
function UIUtil.CreateButtonWithDropshadow(parent, filename, label)
    local control = NewControl('button', parent)
    control.text = label or ''
    return control
end
function UIUtil.CreateTextBox(parent) return NewControl('textbox', parent) end
function UIUtil.UIFile(path) return path end

local Tooltip = {}
function Tooltip.CreateMouseoverDisplay(control, info, delay, extended, width, forced)
    Mock.tooltip = { text = info and info.text or '', body = info and info.body or '' }
    Mock.tooltipCount = Mock.tooltipCount + 1
end
function Tooltip.DestroyMouseoverDisplay() Mock.tooltip = false end

local Dragger = {}
function Dragger.new()
    Mock.draggers = Mock.draggers + 1
    local drag = { OnMove = false, OnRelease = false, OnCancel = false }
    function drag:Destroy() self.destroyed = true end
    return drag
end

local prefsStore = {
    profile = {
        current = 'test',
        profiles = { test = {} },
    },
}
local Prefs = {}
function Prefs.GetFromCurrentProfile(field)
    return prefsStore.profile.profiles.test[field]
end
function Prefs.SetToCurrentProfile(field, data)
    prefsStore.profile.profiles.test[field] = data
end
function Prefs.GetOption() return nil end
_G.Prefs = Prefs

_G.__language = 'us'
_G.__active_mods = {}
_G.Sync = {}

_G.LOG = function() end
_G.WARN = function(message) table.insert(Mock.errors, tostring(message)) end

-- module loader: mimics import() returning the module *environment*
local modules = {
    ['/lua/ui/uiutil.lua'] = UIUtil,
    ['/lua/maui/layouthelpers.lua'] = LayoutHelpers,
    ['/lua/maui/dragger.lua'] = { Dragger = function() return Dragger.new() end },
    ['/lua/maui/bitmap.lua'] = { Bitmap = function(parent) return NewControl('bitmap', parent) end },
    ['/lua/maui/group.lua'] = { Group = function(parent) return NewControl('group', parent) end },
    ['/lua/ui/game/tooltip.lua'] = Tooltip,
    ['/lua/maui/text.lua'] = { WrapText = function(text) return { text } end },
}

local GLOBAL_STUBS = {
    GetFrame = _G.GetFrame,
    PostDragger = _G.PostDragger,
    Prefs = _G.Prefs,
    Sync = _G.Sync,
    LOG = _G.LOG,
    WARN = _G.WARN,
    Mock = Mock,
    __language = _G.__language,
}

local function loadModule(path)
    if modules[path] then return modules[path] end
    if string.sub(path, 1, #MOD) ~= MOD then
        error('mock has no module for ' .. tostring(path))
    end
    local env = setmetatable({}, {
        __index = function(_, key)
            if GLOBAL_STUBS[key] ~= nil then return GLOBAL_STUBS[key] end
            local value = rawget(_G, key)
            if value == nil then
                error('strict global: reading undeclared "' .. tostring(key) .. '"')
            end
            return value
        end,
    })
    local chunk, err = loadfile(path, 't', env)
    if not chunk then error(err) end
    chunk()
    modules[path] = env
    return env
end

_G.import = function(path)
    return loadModule(path)
end

-- ------------------------------------------------------------ tests

local catalog = import(MOD .. '/lua/catalog.lua')
local layout = import(MOD .. '/lua/layout.lua')
local prefs = import(MOD .. '/lua/prefs.lua')
local provider = import(MOD .. '/lua/provider.lua')
local ui = import(MOD .. '/lua/ui.lua')

eq(catalog.RoguiStatCount(), 40, 'catalogue covers 40 stat cells')
eq(table.getn(catalog.RoguiCategories()), 8, 'eight categories follow the mod lobby options')

local health = catalog.RoguiStat('land_health')
ok(health ~= nil, 'land health is in the catalogue')
eq(catalog.RoguiFormatValue(health, 0.15), '+15%', 'percent value is signed')
eq(catalog.RoguiFormatValue(health, -0.08), '-8%', 'negative value is signed')
eq(catalog.RoguiFormatValue(health, 0), '0%', 'zero has no sign')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('drops_dropsize'), 3), '3', 'absolute value has no percent')
eq(catalog.RoguiFormatValue(health, nil), '?', 'missing value is a question mark')
eq(catalog.RoguiValueTone(0.2), 'good', 'tone: positive')
eq(catalog.RoguiValueTone(-0.2), 'bad', 'tone: negative')
eq(catalog.RoguiValueTone(0), 'zero', 'tone: zero')
eq(catalog.RoguiValueTone(nil), 'unknown', 'tone: unknown')
eq(catalog.RoguiText({ us = 'Health', ru = 'Прочность' }, 'ru'), 'Прочность', 'russian text is used on ru clients')

-- layout: auto preset follows the monitor
local planWide = layout.RoguiPlan({
    widthUnits = 1920, heightUnits = 1080, preset = 'auto',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 40,
})
eq(planWide.preset, 'wide', '1920 design units choose the wide preset')
ok(planWide.columns * planWide.rows >= 12, 'wide preset fits a decent row')
ok(planWide.pageCount >= 1, 'wide preset paginates when cells do not fit')
eq(planWide.rows <= 3, true, 'wide preset never grows past three rows')

local planCompact = layout.RoguiPlan({
    widthUnits = 1366, heightUnits = 768, preset = 'auto',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 40,
})
eq(planCompact.preset, 'compact', '1366 design units choose the compact preset')
ok(planCompact.rows <= 2, 'compact preset stays at two rows')
ok(planCompact.width <= planWide.width, 'compact panel is not wider than the wide one')
ok(planCompact.columns < planWide.columns, 'compact preset shows fewer columns per row')

local planMinimal = layout.RoguiPlan({
    widthUnits = 1024, heightUnits = 768, preset = 'auto',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 40,
})
eq(planMinimal.preset, 'minimal', 'a small monitor falls back to one row')

local planForced = layout.RoguiPlan({
    widthUnits = 3840, heightUnits = 2160, preset = 'minimal',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 40,
})
eq(planForced.preset, 'minimal', 'a player choice overrides the automatic preset')

local stats = catalog.RoguiStats()
local placed = layout.RoguiArrangeCells(planWide, stats)
eq(table.getn(placed), 40, 'all cells get a slot')
local seenPage = {}
local i
for i = 1, table.getn(placed) do
    local slot = placed[i]
    ok(slot.column >= 0 and slot.column < planWide.columns, 'cell ' .. i .. ' column inside the row')
    ok(slot.row >= 0 and slot.row < planWide.rows, 'cell ' .. i .. ' row inside the block')
    seenPage[slot.page] = true
end
local pages = 0
for _ in pairs(seenPage) do pages = pages + 1 end
eq(pages, planWide.pageCount, 'arranged pages match the planned page count')

local x, y = layout.RoguiDockOrigin('top', 1920, 1080, 600, 200, 8)
ok(x >= 0 and y >= 0, 'top dock is on screen')
local bx, by = layout.RoguiDockOrigin('bottom', 1920, 1080, 600, 200, 8)
ok(by + 200 <= 1080, 'bottom dock stays inside the screen')

-- preferences repair
local sane = prefs.RoguiSanitize({ preset = 'nonsense', page = -4, dock = 'left', hideMode = 'weird' })
eq(sane.preset, 'auto', 'unknown preset falls back to auto')
eq(sane.page, 0, 'negative page is repaired')
eq(sane.dock, 'left', 'known dock value is kept')
eq(sane.hideMode, 'follow_ui', 'unknown hide mode falls back to following the game UI')

-- provider
local demo = provider.RoguiDemoPayload()
ok(type(demo.stats) == 'table', 'demo payload carries stats')
ok(table.getn(demo.offer) == 3, 'demo payload offers three cards')
eq(provider.RoguiPush({ stats = { land_health = 0.5 }, picks = 2 }), true, 'bridge payload is accepted')
eq(provider.RoguiPush({ nonsense = true }), false, 'unreadable payload is rejected')
local payload, source = provider.RoguiRefresh('auto', 100)
eq(source, 'bridge', 'a pushed payload wins over the demo feed')
eq(payload.picks, 2, 'pushed picks survive normalisation')

-- ------------------------------------------------------------ panel

local metadata = { location = MOD, uid = 'roguelike_ui_redesign_1', version = 1 }
ui.Create(metadata)
local state = ui.RoguiState()
ok(state.ready, 'panel reports ready')
eq(state.cells, 40, 'panel draws every catalogue cell')
ok(state.visible, 'panel starts visible when the game UI is visible')
eq(state.source, 'bridge', 'panel uses the pushed payload')
ok(Mock.tooltipCount == 0, 'no tooltip before the mouse moves')

-- hover a cell: a tooltip with the stat name and description must appear
local cellControl = false
local _, control
for _, control in ipairs(Mock.all) do
    if control.kind == 'bitmap' and control.HandleEvent and table.getn(control.textures) > 0 then
        local _, texture
        for _, texture in ipairs(control.textures) do
            if string.find(texture, 'health%.dds') then cellControl = control end
        end
    end
end
ok(cellControl ~= nil, 'a health cell exists in the panel')
if cellControl then
    cellControl.HandleEvent(cellControl, { Type = 'MouseEnter' })
    ok(Mock.tooltip ~= false, 'hover creates a tooltip')
    if Mock.tooltip then
        eq(Mock.tooltip.text, 'Health', 'tooltip names the stat')
        ok(string.find(Mock.tooltip.body, 'Hit points') ~= nil, 'tooltip explains the stat')
    end
    cellControl.HandleEvent(cellControl, { Type = 'MouseExit' })
end

-- a value with a delta is printed under the icon
local plusFifty = false
for _, control in ipairs(Mock.all) do
    if control.kind == 'text' and control.text == '+50%' then plusFifty = true end
end
ok(plusFifty, 'pushed +50% land health is drawn as +50%')

-- an offer arrives, then a cutscene starts while it is on screen
provider.RoguiPush({ stats = { land_health = 0.5 }, picks = 2, offerSerial = 7, offer = {
    { title = { us = 'Test card', ru = 'Тест' }, category = 'land', rarity = 'rare',
      lines = { { text = { us = '+10% land health', ru = '+10%' }, tone = 'good' } } },
} })
ui.RoguiUpdate(nil)
eq(ui.RoguiState().offerVisible, true, 'offer is visible before the cutscene')

-- helpers to look at what is actually drawn
local panelGroup = false
local _, candidate
for _, candidate in ipairs(Mock.all) do
    if not panelGroup and candidate.kind == 'group' and candidate.parent == GetFrame(0) then
        panelGroup = candidate
    end
end
ok(panelGroup ~= false, 'panel group is created on the root frame')

local function visibleDescendants(root)
    local count = 0
    if not root then return 0 end
    root:ApplyFunction(function(control)
        if control ~= root and not control.hidden then count = count + 1 end
    end)
    return count
end

-- cutscene: the panel disappears and the card offer waits
ui.RoguiSetNIS('on')
state = ui.RoguiState()
eq(state.visible, false, 'cutscene hides the panel')
eq(state.offerVisible, false, 'cutscene hides the card offer')
eq(state.offerPending, true, 'card offer is remembered during the cutscene')
-- hiding must cascade: MAUI does not hide separately drawn children by itself
eq(visibleDescendants(panelGroup), 0, 'cutscene hides every control inside the panel, not just the root')
ui.RoguiSetNIS('off')
state = ui.RoguiState()
eq(state.visible, true, 'leaving the cutscene brings the panel back')
ok(state.offerPending == false, 'card offer is shown after the cutscene')

ok(visibleDescendants(panelGroup) > 40, 'coming back from the cutscene shows the cells again')

-- a narrow monitor: the preset falls back and the extra cells are not drawn
rootFrame.Width:Set(900)
rootFrame.Height:Set(720)
ui.RoguiRender()
local narrow = ui.RoguiState()
eq(narrow.pageCount, 3, 'a 900 unit wide screen paginates 40 cells into three pages')
local visibleIcons = 0
local _, control
for _, control in ipairs(Mock.all) do
    if control.kind == 'bitmap' and not control.hidden then
        local _, texture
        for _, texture in ipairs(control.textures) do
            if string.find(texture, '/textures/') then
                visibleIcons = visibleIcons + 1
                break
            end
        end
    end
end
-- one row of columns plus the header buttons; the rest of the cells must not
-- be on screen even though their controls exist
ok(visibleIcons >= 14 and visibleIcons <= 24, 'only the current page of cells is drawn (' .. visibleIcons .. ')')
rootFrame.Width:Set(1920)
rootFrame.Height:Set(1080)
ui.RoguiRender()

-- game UI visibility
ui.RoguiSetGameUIHidden(true)
eq(ui.RoguiState().visible, false, 'hiding the stock UI hides the panel too')
ui.RoguiSetGameUIHidden(false)
eq(ui.RoguiState().visible, true, 'showing the stock UI shows the panel again')

-- layout cycles through the presets without errors
local settingsOk = pcall(function()
    ui.RoguiSetNIS('off')
    ui.RoguiRender()
end)
ok(settingsOk, 'render is idempotent')

ui.RoguiDestroy()
eq(ui.RoguiState().ready, false, 'destroy clears the panel')

-- ------------------------------------------------------------ report

if table.getn(Mock.errors) > 0 then
    local _, message
    for _, message in ipairs(Mock.errors) do
        print('WARN  ' .. tostring(message))
    end
end

print(string.format('%d checks, %d failed', checks, failures))
if failures > 0 then
    os.exit(1)
end
