-- Design tokens for the Roguelike UI redesign.
-- Colours are FAF ARGB strings ('aarrggbb'), metrics are design units that the
-- panel scales through LayoutHelpers.ScaleNumber, never raw pixels.
-- Engine rules: Lua 5.0 only (no '#', no '%', no goto, no string.match).

local colors = {
    panel        = 'f2121a24',
    panelEdge    = 'ff2d3f52',
    header       = 'f21b2634',
    headerText   = 'ffdbe7ef',
    rail         = 'ff223142',
    cell         = 'ff1a2431',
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
    -- Smaller cells than the first draft: on a 1366x768 screen the sheet has to
    -- read as a strip, not as a slab. 40x44 with a 19 px icon is still one
    -- comfortably clickable target per stat.
    cellW        = 40,
    cellH        = 44,
    gapX         = 4,
    gapY         = 4,
    groupGap     = 9,
    padding      = 8,
    headerH      = 22,
    railH        = 15,
    hintH        = 26,
    iconSize     = 19,
    iconTop      = 4,
    valueTop     = 25,
    valueSize    = 11,
    -- Hard bound on how wide the sheet may get, whatever the monitor: twelve
    -- cells is 540 design units, about 40 percent of a 1366-wide screen.
    maxColumns   = 12,
    titleSize    = 13,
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
