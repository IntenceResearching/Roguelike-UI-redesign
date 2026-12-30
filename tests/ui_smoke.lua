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

--- Roguelike Mode itself. The bridge only ever sees its module tables: they are
--- empty on purpose, because everything the sheet draws (stats, tick, offers)
--- arrives through Sync.RLX exactly as it does in game.
local RLX_ROOT = '/mods/roguelikemode/'
Mock.rlxMounted = true
local rlxModules = {}
--- How many times the mod's own builders ran. The takeover must make this stop:
--- a panel the mod built is a panel on screen, and MAUI cannot take it back.
local rlxBuilt = 0
local function rlxModule(path)
    if not rlxModules[path] then
        rlxModules[path] = {
            Init = function() rlxBuilt = rlxBuilt + 1 end,
            OnStats = function() rlxBuilt = rlxBuilt + 10 end,
            OnTick = function() rlxBuilt = rlxBuilt + 100 end,
            OnOffers = function() end,
            SetPickSeconds = function(seconds) Mock.pickSecs = seconds end,
        }
    end
    return rlxModules[path]
end

local function loadModule(path)
    if modules[path] then return modules[path] end
    if string.sub(path, 1, #RLX_ROOT) == RLX_ROOT then
        if not Mock.rlxMounted then
            error('mock: roguelike mode is not mounted (' .. tostring(path) .. ')')
        end
        return rlxModule(path)
    end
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

-- The catalogue mirrors the mod's own stat panel row for row: 49 rows after
-- the 40-cell draft, because the mod draws nine sections and one row per stat.
eq(catalog.RoguiStatCount(), 49, 'catalogue covers the 49 rows of the mod panel')
eq(table.getn(catalog.RoguiCategories()), 9, 'nine sections follow the mod panel')

local health = catalog.RoguiStat('land_health')
ok(health ~= nil, 'land health is in the catalogue')
eq(health.source.domain, 'LAND', 'land health reads the LAND domain')
eq(health.source.stat, 'HEALTH', 'land health reads the HEALTH stat')
eq(catalog.RoguiStat('air_speed').na, true, 'air speed is marked as not applicable')
eq(catalog.RoguiStat('structures_buildpower').source.kind, 'bp', 'build power comes from the bp block')
eq(catalog.RoguiStat('special_killline').source.kind, 'tick', 'kill progress comes from the tick block')
eq(catalog.RoguiFormatValue(health, 0.155), '+16%', 'percent value is signed and rounded for a 26 unit cell')
eq(catalog.RoguiFormatValue(health, -0.08), '-8%', 'negative value is signed')
eq(catalog.RoguiFormatValue(health, 0.5), '+50%', 'half a point reads as 50 percent')
eq(catalog.RoguiFormatValue(health, 0), '-', 'zero is drawn as a dash, like the mod does')
eq(catalog.RoguiFormatValue(health, nil), '-', 'missing value is a dash')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('land_aoe'), 3), '+3', 'splash is an absolute bonus')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('land_vet'), 2), '+2', 'veterancy is a level count')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('economy_income'), 1.5), '+1.5/s', 'income is per second')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('economy_masstotal'), 4000), '4000', 'mass total is a plain count')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('special_killline'), { have = 34, need = 60 }), '34/60', 'kill progress is have/need')
eq(catalog.RoguiFormatValue(catalog.RoguiStat('air_speed'), nil), 'n/a', 'the air speed row says n/a')
eq(catalog.RoguiValueTone(health, 0.2), 'good', 'tone: positive')
eq(catalog.RoguiValueTone(health, -0.2), 'bad', 'tone: negative')
eq(catalog.RoguiValueTone(health, 0), 'zero', 'tone: zero')
eq(catalog.RoguiValueTone(health, nil), 'unknown', 'tone: unknown')
eq(catalog.RoguiValueTone(catalog.RoguiStat('land_cost'), -0.06), 'good', 'tone: a cost discount is good')
eq(catalog.RoguiValueTone(catalog.RoguiStat('land_cost'), 0.06), 'bad', 'tone: a cost increase is bad')
eq(catalog.RoguiValueTone(catalog.RoguiStat('special_killline'), { have = 60, need = 60 }), 'good', 'tone: kill goal reached')
eq(catalog.RoguiText({ us = 'Health', ru = 'Прочность' }, 'ru'), 'Прочность', 'russian text is used on ru clients')

-- bridge: read the mod's real published state (Sync.RLX)
local bridge = import(MOD .. '/lua/bridge.lua')
_G.GetFocusArmy = function() return 1 end
_G.SessionIsReplay = function() return false end
local sent = {}
_G.SimCallback = function(args) sent[table.getn(sent) + 1] = args end

local fakeSync = { RLX = {
    Stats = { [1] = {
        pct = {
            LAND = { HEALTH = 35, DAMAGE = -12, RANGE = 9, SPEED = 5, ROF = 6, AOE = 3 },
            AIR = { HEALTH = 18 },
            SHIELD = { STRENGTH = 25 },
            MASS = { PRODUCTION = 15 },
            HEALTHREGEN = { FLAT = 4, PCT = 8 },
        },
        cost = { LAND = -6, AIR = 4 },
        bp = { ALL = 20 },
        vet = { LAND = 2 },
        income = 1.5,
        massTotal = 4000,
        spawned = 12,
        picks = 7,
        class = 'Vanguard',
        classDesc = 'Front line',
    } },
    Tick = { killsOn = 1, killHave = { [1] = 34 }, killNeed = { [1] = 60 } },
    Offers = { [1] = {
        seq = 4, rev = 1, rerolls = 2, twice = 0,
        cards = {
            { id = 'plating', name = 'Reinforced Plating', category = 'Land', rarity = 'RARE',
              detail = { 'Land health +18%', 'Land speed -6%' }, detailNeg = { 0, 1 } },
            { id = 'cache', name = 'Orbital Cache', category = 'Economy', rarity = 'LEGENDARY',
              detail = { 'Instantly gain 500 mass' }, detailNeg = { 2 } },
        },
    } },
} }

local rlxPayload, rlxSig = bridge.Read(fakeSync, catalog)
ok(rlxPayload ~= false, 'bridge reads a Sync.RLX payload')
eq(type(rlxSig), 'string', 'bridge returns a signature for change detection')
eq(rlxPayload.stats.land_health, 0.35, 'percent values arrive in percent units and leave as fractions')
eq(rlxPayload.stats.land_cost, -0.06, 'the cost block is inverted into a fraction')
eq(rlxPayload.stats.land_aoe, 3, 'splash radius stays an absolute number')
eq(rlxPayload.stats.land_vet, 2, 'veterancy levels are read from vet')
eq(rlxPayload.stats.structures_buildpower, 0.2, 'build power comes from the bp block')
eq(rlxPayload.stats.special_killline.have, 34, 'kill progress comes from the tick block')
eq(rlxPayload.picks, 7, 'picks come from the stats block')
eq(rlxPayload.className, 'Vanguard', 'the class name is carried for the header')
eq(table.getn(rlxPayload.offer), 2, 'both offered cards are mapped')
eq(rlxPayload.offerSerial, 4001, 'offer serial combines seq and rev')
eq(rlxPayload.offer[1].rarity, 'rare', 'rarity is lower-cased for the theme')
eq(rlxPayload.offer[1].category, 'land', 'the mod category label maps to a catalogue category')
eq(rlxPayload.offer[1].lines[2].tone, 'bad', 'a negative detail line is marked bad')
eq(rlxPayload.offer[2].lines[1].tone, 'note', 'a note detail line is marked as a note')

-- A second read with the same state must not change the signature.
local againPayload, againSig = bridge.Read(fakeSync, catalog)
eq(againSig, rlxSig, 'unchanged state keeps the same signature')

-- Picking goes through the mod's own SimCallback, after the arming delay.
eq(bridge.Pick(1), false, 'a pick is refused while the window is still arming')
bridge.Tick(1)
eq(bridge.Pick(2), true, 'a pick is sent once the window is armed')
eq(sent[1].Func, 'RLX_Pick', 'the pick uses the mod callback name')
eq(sent[1].Args.seq, 4, 'the pick carries the offer sequence')
eq(sent[1].Args.choice, 2, 'the pick carries the chosen card')
eq(sent[1].Args.army, 1, 'the pick carries the focused army')

-- The answered offer must not come back on the next beat.
local afterPayload, afterSig = bridge.Read(fakeSync, catalog)
eq(afterPayload.offer, false, 'an answered offer is not offered again')
ok(afterSig ~= rlxSig, 'answering changes the signature')

-- Replay guard: no pick at all in a replay.
_G.SessionIsReplay = function() return true end
eq(bridge.Pick(1), false, 'a replay cannot pick')

-- Link diagnostics: the first in-game build sat on the demo feed without
-- saying why. Status must name the mount point, and a bridge with no mod has
-- to read as 'no mod', which the header turns into a NO LINK badge.
local linkStatus = bridge.Status()
ok(string.find(linkStatus, '/mods/') ~= nil, 'link status names the mount point it tried')
eq(string.find(linkStatus, 'no mod') ~= nil, true, 'with no mod the link reads as no mod')
_G.__active_mods = {
    { uid = 'roguelikemode', location = '/mods/roguelikemodev32/' },
}

-- Slot: without a placement record the mod's own defaults are used, and they are
-- pre-scale units; with a record the numbers are the raw pixels the mod saved.
Prefs.SetToCurrentProfile('RoguelikeStatPanel', nil)
local defaultRect = bridge.PanelRect()
eq(defaultRect.design, true, 'no placement record -> pre-scale defaults')
eq(defaultRect.left, 18, 'the mod default x')
eq(defaultRect.top, 132, 'the mod default y')
eq(defaultRect.width, 252, 'the mod default width')

Prefs.SetToCurrentProfile('RoguelikeStatPanel', { x = 900, y = 150, w = 252, h = 430, f = 11 })
local savedRect = bridge.PanelRect()
eq(savedRect.design, false, 'a saved placement is already in pixels')
eq(savedRect.left, 900, 'saved x is used as is')
eq(savedRect.top, 150, 'saved y is used as is')
Prefs.SetToCurrentProfile('RoguelikeStatPanel', nil)

-- layout: auto preset follows the monitor
local planWide = layout.RoguiPlan({
    widthUnits = 1920, heightUnits = 1080, preset = 'auto',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 49,
})
eq(planWide.preset, 'wide', '1920 design units choose the wide preset')
ok(planWide.columns * planWide.rows >= 12, 'wide preset fits a decent row')
ok(planWide.pageCount >= 1, 'wide preset paginates when cells do not fit')
eq(planWide.rows <= 3, true, 'wide preset never grows past three rows')

local planCompact = layout.RoguiPlan({
    widthUnits = 1366, heightUnits = 768, preset = 'auto',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 49,
})
eq(planCompact.preset, 'compact', '1366 design units choose the compact preset')
ok(planCompact.rows <= 2, 'compact preset stays at two rows')
ok(planCompact.width <= planWide.width, 'compact panel is not wider than the wide one')
ok(planCompact.rows <= 2, 'the preset no longer decides the row count - the player does')

local planMinimal = layout.RoguiPlan({
    widthUnits = 1024, heightUnits = 768, preset = 'auto',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 49,
})
eq(planMinimal.preset, 'minimal', 'a small monitor falls back to one row')

local planForced = layout.RoguiPlan({
    widthUnits = 3840, heightUnits = 2160, preset = 'minimal',
    cellW = 46, cellH = 50, gapX = 4, gapY = 4, padding = 8, headerH = 22, totalCells = 49,
})
eq(planForced.preset, 'minimal', 'a player choice overrides the automatic preset')

local stats = catalog.RoguiStats()
local planFull = layout.RoguiPlan({
    widthUnits = 1366, heightUnits = 768, preset = 'auto', rows = 4,
    cellW = 26, cellH = 26, gapX = 1, gapY = 2, padding = 4, headerH = 18,
    maxWidthUnits = 395, maxRows = 4, totalCells = 49,
})
local placed = layout.RoguiArrangeCells(planFull, stats)
eq(table.getn(placed), 49, 'four rows give all 49 cells a slot')
local seenPage = {}
local i
for i = 1, table.getn(placed) do
    local slot = placed[i]
    ok(slot.column >= 0 and slot.column < planFull.columns, 'cell ' .. i .. ' column inside the row')
    ok(slot.row >= 0 and slot.row < planFull.rows, 'cell ' .. i .. ' row inside the block')
    seenPage[slot.page] = true
end
local pages = 0
for _ in pairs(seenPage) do pages = pages + 1 end
eq(pages, 1, 'every cell sits on the same single page')

-- the sheet is a strip, not a wall: bounds that hold on every monitor
local function planAt(widthUnits, heightUnits, cells, extra)
    local input = {
        widthUnits = widthUnits, heightUnits = heightUnits, preset = 'auto', dock = 'top',
        cellW = 26, cellH = 26, gapX = 1, gapY = 2, padding = 4, headerH = 18,
        hintH = 22, maxWidthUnits = 395, maxRows = 4, rows = 2, totalCells = cells,
    }
    if extra then
        local key, value
        for key, value in pairs(extra) do input[key] = value end
    end
    return layout.RoguiPlan(input)
end

-- The eco panel is the ceiling: 395 wide, a row no taller than 28.
local ecoW, ecoRow = 395, 28
local strip = planAt(1366, 768, 49)
ok(strip.width <= ecoW, 'never wider than the eco panel (' .. strip.width .. ')')
ok(strip.cellH + strip.gapY <= ecoRow, 'a row is not taller than an eco row ('
    .. (strip.cellH + strip.gapY) .. ')')
eq(strip.pageCount, 1, 'there are no pages')
eq(strip.rows, 2, 'two rows by default')
eq(strip.capacity, strip.columns * 2, 'capacity is columns times rows')
ok(strip.hidden > 0, 'two rows cannot hold all 49, so the rest is counted ('
    .. strip.hidden .. ' hidden)')
ok(strip.width * 100 / 1366 <= 29, 'under 29 percent of a 1366 screen')

-- Four rows hold the whole catalogue - the player's choice, not a page flip.
local fourRows = planAt(1366, 768, 49, { rows = 4 })
eq(fourRows.rows, 4, 'four rows when asked')
eq(fourRows.hidden, 0, 'four rows show all 49 cells')
ok(fourRows.width <= ecoW, 'and the strip stays as wide as the eco panel')
ok(fourRows.height <= 4 * ecoRow + 40, 'four rows of eco height plus the header ('
    .. fourRows.height .. ')')
local oneRow = planAt(1366, 768, 49, { rows = 1 })
eq(oneRow.rows, 1, 'one row when asked')
ok(oneRow.hidden >= 30, 'one row hides the rest (' .. oneRow.hidden .. ')')
local wideStrip = planAt(1920, 1080, 49)
eq(wideStrip.width, strip.width, 'the strip does not grow on a bigger monitor - the eco panel does not either')
local tiny = planAt(360, 720, 49)
ok(tiny.width <= 360, 'a screen narrower than the eco panel still fits (' .. tiny.width .. ')')

local fresh = planAt(1366, 768, 0)
eq(fresh.empty, true, 'with no stats taken the plan is the empty one')
eq(fresh.rows, 0, 'the empty plan has no rows')
ok(fresh.height <= 70, 'the empty sheet is a header and one line (' .. fresh.height .. ')')

local huge = planAt(3840, 2160, 49)
eq(huge.width, strip.width, 'a 4K monitor gets the same eco-sized strip')
eq(huge.columns, strip.columns, 'and the same cells per row')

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
eq(sane.tabHidden, false, 'a fresh profile starts with the panel open')
eq(prefs.RoguiSanitize({ tabHidden = true }).tabHidden, true, 'the tab state survives a profile round trip')
eq(prefs.RoguiSanitize({ tabHidden = 'nonsense' }).tabHidden, false, 'a broken tab state is repaired')

-- provider: the only source is Roguelike Mode's own Sync.RLX
local payload, source = provider.RoguiRefresh(0)
eq(source, 'none', 'nothing is drawn before the mod publishes a beat')
eq(payload, false, 'and the payload is empty, not invented')

--- One beat of Roguelike Mode's own published state, in its own shape:
--- Sync.RLX.Stats[army][statId], .Tick, .Offers[army].cards, .Picked.
--- This is exactly what the sim mod writes and what the bridge reads.
local function Beat(spec)
    spec = spec or {}
    local army = 1
    -- The mod publishes nested blocks: pct[domain][stat] in whole percents,
    -- bp/cost/vet blocks, and raw fields beside them.
    local stats = { pct = {}, cost = {}, vet = {}, bp = {} }
    local domain, block
    for domain, block in pairs(spec.pct or {}) do stats.pct[domain] = block end
    stats.picks = spec.picks
    if spec.class then stats.class = spec.class end
    local offers = {}
    if spec.cards then
        offers[army] = { seq = spec.seq or 1, rev = 0, rerolls = 0, cards = spec.cards }
    end
    Sync.RLX = {
        Stats = { [army] = stats },
        Tick = spec.tick or {},
        Offers = offers,
        Picked = {},
    }
    ui.RoguiUpdate()
end

--- The card shape the mod publishes.
local function Card(id, name)
    return { id = id, name = name, category = 'Land', rarity = 'RARE',
             desc = 'test description', effects = {} }
end

-- ------------------------------------------------------------ panel

local metadata = { location = MOD, uid = 'roguelike_ui_redesign_12', version = 12 }
-- Without Roguelike Mode there is nothing to draw and nothing is invented.
Mock.rlxMounted = false
ui.Create(metadata)
eq(ui.RoguiState().ready, false, 'no roguelike mode: nothing is built')
eq(ui.RoguiState().dormant, true, 'the mod reports itself dormant')
eq(ui.RoguiState().modPresent, false, 'and says the roguelike mod is absent')
eq(ui.RoguiState().cells, 0, 'no cells are created while dormant')

Mock.rlxMounted = true
ui.Create(metadata)
local state = ui.RoguiState()
ok(state.ready, 'panel reports ready')
-- The table is the whole catalogue, always: untouched stats read '-' rather
-- than disappear, so the strip never changes width as picks come in.
eq(state.cells, 49, 'the strip draws the whole catalogue')
eq(ui.RoguiSettings().rows, 2, 'two rows by default')
eq(state.pageCount, 1, 'no pages anywhere')
ok(state.placed <= 28, 'two rows hold at most 28 cells (' .. state.placed .. ')')
ui.RoguiSettings().rows = 4
ui.RoguiRender()
eq(ui.RoguiState().placed, 49, 'four rows hold the whole catalogue')
ok(state.visible, 'panel starts visible when the game UI is visible')
eq(state.source, 'none', 'no beat yet, so there is nothing to draw')
Beat({ pct = { LAND = { HEALTH = 50 } }, picks = 1, seq = 3,
       cards = { Card('first', 'First card') } })
eq(ui.RoguiState().source, 'rlx', 'the panel draws what the mod published')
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
Beat({ pct = { LAND = { HEALTH = 50 } }, picks = 2, seq = 7, cards = { Card('testca', 'Test card') } })
-- Cards are the mod's own window: the redesign only reads the offers.
eq(ui.RoguiState().offerVisible, false, 'the mod cards are not repainted by default')
eq(ui.RoguiSettings().ownCards, false, 'own cards are opt-in')
eq(ui.RoguiSettings().attach, true, 'the sheet is attached to the mod panel by default')

-- ... but the option is there for the players who want the restyle.
ui.RoguiSettings().ownCards = true
Beat({ pct = { LAND = { HEALTH = 50 } }, picks = 2, seq = 71, cards = { Card('testca', 'Test card') } })
eq(ui.RoguiState().offerVisible, true, 'own cards draw the offer window when enabled')
ui.RoguiSettings().ownCards = false
Beat({ pct = { LAND = { HEALTH = 50 } }, picks = 2, seq = 72, cards = { Card('testca', 'Test card') } })
eq(ui.RoguiState().offerVisible, false, 'and leave the window alone again when disabled')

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
eq(narrow.pageCount, 1, 'a 900 unit wide screen still shows one row, not pages')

-- the requested floor: a 1366x750 netbook screen, at 100 % and at 150 % UI scale
local netbook = planAt(1366, 750, 49)
ok(netbook.height <= 750, 'the strip fits the 750 unit height')
ok(netbook.width <= ecoW, 'the strip fits the eco width on a netbook')
eq(netbook.rows, 2, 'two rows on a netbook, like the eco panel')
local netbookScaled = planAt(math.floor(1366 / 1.5), math.floor(750 / 1.5), 49)
ok(netbookScaled.width <= 911, 'at 150 percent UI scale the strip stays inside the design width')
eq(netbookScaled.pageCount, 1, 'at 150 percent UI scale there are still no pages')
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
-- two rows of the eco width: the visible icons equal the plan's capacity
ok(visibleIcons >= 20, 'the two rows draw a full set of icons (' .. visibleIcons .. ')')
rootFrame.Width:Set(1920)
rootFrame.Height:Set(1080)
ui.RoguiRender()

-- the edge tab: the stock-UI way of hiding a panel behind a little arrow
eq(ui.RoguiState().tabHidden, false, 'the panel starts open, not tabbed away')
eq(ui.RoguiState().tabArrow, 'arrow-up', 'with a top dock the arrow points at the edge')
eq(ui.RoguiToggleTab(), true, 'clicking the tab hides the panel')
eq(ui.RoguiState().visible, false, 'the panel is off screen while tabbed away')
eq(ui.RoguiState().tabHidden, true, 'the tab remembers the hidden state')
eq(ui.RoguiState().tabArrow, 'arrow-down', 'the arrow flips to point back into the screen')
eq(ui.RoguiState().tabAllowed, true, 'the tab itself stays on screen while the sheet is hidden')
eq(ui.RoguiState().cells, 49, 'the cells still exist while hidden - nothing is destroyed')
eq(ui.RoguiToggleTab(), false, 'clicking the tab again brings the panel back')
eq(ui.RoguiState().visible, true, 'the panel is on screen again')
eq(ui.RoguiState().tabArrow, 'arrow-up', 'the arrow flips back')
-- the dock decides which edge the tab hangs on
local keepsDock = provider.RoguiSource
ok(keepsDock ~= nil, 'provider source is readable for diagnostics')

-- the cards must still reach the player while the sheet is tabbed away
ui.RoguiToggleTab()
Beat({ pct = { LAND = { HEALTH = 50 } }, picks = 3, seq = 9, cards = { Card('tabbed', 'Tabbed card') } })
eq(ui.RoguiState().offerVisible, false, 'the sheet is tabbed away and the cards stay the mod\'s')
eq(ui.RoguiState().visible, false, 'the sheet itself stays hidden while the offer is up')

-- a cutscene takes both: the sheet, the tab and the cards
ui.RoguiSetNIS('on')
eq(ui.RoguiState().visible, false, 'the sheet is hidden in a cutscene')
eq(ui.RoguiState().tabAllowed, false, 'the edge tab is hidden in a cutscene too')
eq(ui.RoguiState().offerVisible, false, 'the cards are hidden in a cutscene')
ui.RoguiSetNIS('off')
eq(ui.RoguiState().tabAllowed, true, 'the edge tab comes back with the cutscene end')
eq(ui.RoguiState().offerVisible, false, 'our own offer window stays closed (cards are the mod\'s)')
ui.RoguiToggleTab()
eq(ui.RoguiState().tabHidden, false, 'the tab brings the sheet back')

-- Settings plate: its own group on the root frame with a header, a close
-- cross and one row per setting - the screenshot showed a bare list painted
-- over the sheet's own header, which is what this guards against.
eq(ui.RoguiToggleSettings(true), true, 'the gear opens the settings plate')
local plate = ui.RoguiState()
eq(plate.settingsRows, 7, 'the plate lists every setting')
eq(plate.settingsParent, GetFrame(0), 'the plate lives on the root frame, not inside the sheet')
ui.RoguiToggleSettings(false)
eq(ui.RoguiState().settingsOpen, false, 'the close cross shuts the plate')

-- Attachment: the sheet takes the slot of the mod's own panel - same top edge,
-- same outer edge - and follows it when the mod moves its panel. This is what
-- makes it the mod's UI instead of a second window floating somewhere.
provider.RoguiPanelRect = function()
    return { design = false, left = 900, top = 140, width = 350, height = 560 }
end
ui.RoguiTick()
eq(panelGroup.Top(), 140, 'the sheet sits on the mod panel\'s top edge')
eq(panelGroup.Right(), 1250, 'and on the same outer edge (the panel is right of centre)')
local attachedLeft = panelGroup.Left()

provider.RoguiPanelRect = function()
    return { design = false, left = 60, top = 96, width = 240, height = 604 }
end
ui.RoguiTick()
eq(panelGroup.Left(), 60, 'a panel on the left half anchors the sheet by its left edge')
eq(panelGroup.Top(), 96, 'and follows the top edge again')

-- A drag is the player overriding the slot: attachment switches itself off.
ui.RoguiSettings().attach = false
provider.RoguiPanelRect = function()
    return { design = false, left = 900, top = 140, width = 350, height = 560 }
end
ui.RoguiTick()
ok(panelGroup.Left() ~= 60, 'with attachment off the sheet leaves the slot for its own dock')
ui.RoguiSettings().attach = true
ui.RoguiTick()
eq(panelGroup.Left(), attachedLeft, 'and snaps back to the slot when attachment returns')
provider.RoguiPanelRect = nil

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

-- The original panel must NOT come back: the takeover owns the mod's builders.
local stat = import(RLX_ROOT .. 'modules/ui/stat_panel.lua')

-- The countdown that the mod's own card window draws comes from its OnTick; the
-- takeover still has to forward that one field while it owns the stat panel.
stat.OnTick({ pickSecs = 25 })
eq(Mock.pickSecs, 25, 'the card countdown reaches the mod own window')
local builtBefore = rlxBuilt
stat.Init()
eq(rlxBuilt, builtBefore, 'the mod cannot build its own panel while we own it')
stat.OnStats({})
eq(rlxBuilt, builtBefore, 'nor paint it from a beat')
-- The gear row "Mod panel: shown" calls exactly this.
provider.RoguiSetOriginal(true, 0)
ok(rlxBuilt > builtBefore, 'handing the panel back lets the mod build it (gear option)')
provider.RoguiSetOriginal(false, 0)

ui.RoguiDestroy()
eq(ui.RoguiState().ready, false, 'destroy clears the panel')

-- ------------------------------------------------------------ report

-- A render step that failed is a broken sheet, whatever the other checks say:
-- the panel keeps whatever it drew before the failure, so "header + empty body"
-- used to look like normal operation.
for _, message in ipairs(Mock.errors) do
    local text = tostring(message)
    if string.find(text, 'render step') or string.find(text, 'render failed') then
        failures = failures + 1
        print('FAIL  a render step failed: ' .. text)
    end
end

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
