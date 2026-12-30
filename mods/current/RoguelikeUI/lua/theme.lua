-- Design tokens for the Roguelike UI redesign.
-- Colours are FAF ARGB strings ('aarrggbb'), metrics are design units that the
-- panel scales through LayoutHelpers.ScaleNumber, never raw pixels.
-- Engine rules: Lua 5.0 only (no '#', no '%', no goto, no string.match).

local colors = {
    -- A plate, not a slab: the fill is a scrim over the map rather than a solid
    -- box, and cells carry no background of their own (see cellNone) - only the
    -- 2 px category bar, the icon and the number.
    -- Transparency follows the eco panel: it is a scrim, not a plate. The stock
    -- eco plate reads about a third of the terrain through it, so anything
    -- heavier looks like a foreign window.
    panel        = '6b0f151d',
    panelEdge    = 'ff243544',
    header       = 'a81b2634',
    headerText   = 'ffdbe7ef',
    rail         = 'ff223142',
    cell         = 'ff1a2431',
    cellNone     = '00000000',
    cellAlt      = 'ff1d2937',
    cellHover    = 'ff27394b',
    cellEmpty    = '80131b24',
    accent       = 'ff57c7d9',
    accentDim    = 'ff2f7c8b',
    good         = 'ff7fe3a1',
    bad          = 'ffff8a80',
    zero         = 'ff8fa0ad',
    unknown      = 'ff6b7a86',
    note         = 'ffc8b273',
    na           = 'ff5a6874',
    text         = 'ffe3edf4',
    textDim      = 'ff9fb0bc',
    textFaint    = 'ff67798a',
    card         = 'f2182029',
    cardEdge     = 'ff33465a',
    cardHover    = 'f2212e3c',
    tabFill      = 'f01a2230',
    tabHover     = 'f0242f40',
    shadow       = 'a0000000',
    -- The settings sheet: a plate of its own, opaque enough to read over the
    -- map, with a header strip and hairlines between rows.
    menuFill     = 'f60d131b',
    menuEdge     = 'ff33475c',
    menuHead     = 'ff1b2634',
    menuRow      = '00ffffff',
    menuRowHover = '1affffff',
    separator    = '1affffff',
    demoBadge    = 'ffffc95c',
}

-- Rarity is the same scale the roguelike mod uses for its offers.
local rarity = {
    common    = 'ffb8c4cc',
    uncommon  = 'ff79d68a',
    rare      = 'ff64b5f6',
    epic      = 'ffc184f0',
    legendary = 'ffffc95c',
}

local rarityOrder = { 'common', 'uncommon', 'rare', 'epic', 'legendary' }

-- Group accents keep the spreadsheet readable when many categories are shown.
local categoryAccent = {
    land       = 'ff9fd18a',
    navy       = 'ff6fb8e8',
    air        = 'ffb6a3ef',
    structures = 'ffd5c184',
    drops      = 'ffe2a06a',
    economy    = 'ff7fd9c4',
    special    = 'ffe08ac0',
    acu        = 'ff8fb8ff',
}

-- Design units. A cell is icon + value under it, as requested.
local metrics = {
    -- A strip, not a slab. 36x38 with a 17 px icon still leaves a comfortable
    -- click target per stat (the game's own buttons are around 30 units) while
    -- twelve cells fit in 488 units - a quarter of a 1920 screen.
    -- The strip: one row for the whole catalogue, cell width computed from the
    -- screen (RoguiPlan), so 49 cells fit a 1366 screen at ~25 units each.
    -- Measured on the player's 1366x768 screenshot: the stock eco panel is
    -- 395x57 units with two rows of ~28. That is the ceiling for this mod - the
    -- strip is never wider than the eco panel and a row is never taller than an
    -- eco row.
    ecoWidth     = 395,
    ecoHeight    = 57,
    ecoRowH      = 28,
    cellW        = 26,
    cellH        = 26,
    gapX         = 1,
    gapY         = 2,
    groupGap     = 4,
    padding      = 4,
    headerH      = 18,
    railH        = 14,
    hintH        = 22,
    iconSize     = 17,
    iconTop      = 1,
    valueTop     = 17,
    valueSize    = 9,
    minCellW     = 18,
    maxCellW     = 32,
    maxRows      = 4,
    titleSize    = 12,
    smallSize    = 10,
    minWidth     = 220,
    maxRowsWide  = 3,
    maxRowsCompact = 2,
    maxRowsMinimal = 1,
    -- Edge tab: the little arrow strip on the screen border that hides the
    -- whole panel, the way the stock UI does it.
    tabW         = 26,
    tabH         = 14,
    tabIcon      = 12,
    cardW        = 168,
    cardH        = 236,
    cardLines    = 6,
    cardGap      = 6,
}

local presets = { 'auto', 'wide', 'compact', 'minimal' }
local hideModes = { 'follow_ui', 'idle_fade', 'always' }
local docks = { 'top', 'bottom', 'left', 'right' }

--- Colour table for the whole mod.
function RoguiColors()
    return colors
end

--- ARGB colour for a rarity name, falling back to the common tint.
function RoguiRarityColor(name)
    return rarity[name] or rarity.common
end

--- Rarity names ordered from cheapest to rarest.
function RoguiRarityOrder()
    return rarityOrder
end

--- Accent colour for a stat category.
function RoguiCategoryColor(name)
    return categoryAccent[name] or colors.accent
end

--- Metrics in design units.
function RoguiMetrics()
    return metrics
end

--- User-selectable enumerations, in cycling order.
function RoguiEnums()
    return {
        presets = presets,
        hideModes = hideModes,
        docks = docks,
        originalPanels = { 'hide', 'show' },
    }
end
