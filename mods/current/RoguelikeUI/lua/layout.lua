-- Layout planner: pure functions, no MAUI, no game globals.
-- Everything here is expressed in design units; the UI multiplies them by
-- LayoutHelpers.ScaleNumber. Keeping the maths separate is what makes the
-- "adjustable by user or automatic by resolution" part testable outside the
-- game (tests/test_layout.py runs these functions on Lua 5.1/5.5).
--
-- Engine rules: Lua 5.0 only. No '#', no '%', no goto, no string.match.

local maxRows = { wide = 3, compact = 2, minimal = 1 }

local function floor(value)
    return math.floor(value)
end

--- Pick a concrete preset. 'auto' follows the monitor: the number is the
--- screen width in design units (already divided by the UI scale), so a 4K
--- screen with 200 percent UI scale is treated as a 1920-wide one, which is
--- what the player actually sees.
function RoguiPresetFor(widthUnits, requested)
    if requested == 'wide' or requested == 'compact' or requested == 'minimal' then
        return requested
    end
    if widthUnits >= 1600 then return 'wide' end
    if widthUnits >= 1100 then return 'compact' end
    return 'minimal'
end

--- Plan the strip.
---
--- Two hard rules, both taken from the stock eco panel (measured on a 1366x768
--- screenshot: 395x57 units, two rows of ~28):
---
---   * the strip is never wider than the eco panel;
---   * a row is never taller than an eco row.
---
--- Rows are the player's choice (1..4); the row count only decides how many
--- cells fit, never how big a cell is.
---
--- input = {
---   widthUnits, heightUnits, totalCells, rows,
---   cellW, cellH, gapX, gapY, padding, headerH, minWidth, hintH,
---   maxWidthUnits (eco width), maxRows,
--- }
function RoguiPlan(input)
    local padding = input.padding or 4
    local headerH = input.headerH or 18
    local hintH = input.hintH or 22
    local total = input.totalCells or 0
    local widthUnits = input.widthUnits or 1920
    local preset = RoguiPresetFor(widthUnits, input.preset)
    local dock = input.dock or 'top'
    local maxWidth = input.maxWidthUnits or 395

    if total == 0 then
        return {
            preset = preset, columns = 0, rows = 0, capacity = 0, pageCount = 1,
            cellW = 0, cellH = 0, iconSize = 0, iconOnly = false,
            width = input.minWidth or 220,
            height = padding * 2 + headerH + hintH,
            padding = padding, gapX = input.gapX or 1, headerH = headerH,
            dock = dock, empty = true, showRail = false, hidden = 0, fits = true,
        }
    end

    local cellW = input.cellW or 26
    local cellH = input.cellH or 26
    local gapX = input.gapX or 1
    local gapY = input.gapY or 2

    -- Width: what the eco panel allows, priced in cells.
    local maxRows = input.maxRows or 4
    local rows = input.rows or 2
    if rows < 1 then rows = 1 end
    if rows > maxRows then rows = maxRows end
    rows = floor(rows)

    local columns = floor((maxWidth - padding * 2 + gapX) / (cellW + gapX))
    if columns < 1 then columns = 1 end
    local capacity = columns * rows
    local width = padding * 2 + columns * cellW + (columns - 1) * gapX
    -- A screen narrower than the eco panel: shrink the cells, never the rules.
    if width > widthUnits then
        columns = floor((widthUnits - padding * 2 + gapX) / (cellW + gapX))
        if columns < 1 then columns = 1 end
        capacity = columns * rows
        width = padding * 2 + columns * cellW + (columns - 1) * gapX
    end

    -- Icon + value have to share the cell without touching: 12 is the icon, 9
    -- the number, the rest is the gap between them.
    local iconSize = cellH - 12
    if iconSize > 20 then iconSize = 20 end
    if iconSize < 12 then iconSize = 12 end

    local hidden = total - capacity
    if hidden < 0 then hidden = 0 end

    return {
        preset = preset,
        columns = columns,
        rows = rows,
        capacity = capacity,
        pageCount = 1,
        cellW = cellW,
        cellH = cellH,
        iconSize = iconSize,
        iconOnly = false,
        width = width,
        height = padding * 2 + headerH + rows * cellH + (rows - 1) * gapY,
        padding = padding,
        gapX = gapX,
        gapY = gapY,
        headerH = headerH,
        dock = dock,
        showRail = false,
        hidden = hidden,
        fits = hidden == 0,
    }
end

--- Arrange cells into the strip: left to right, row by row, no pages. Cells
--- past the capacity are simply not placed - the header says how many are
--- missing and one more row shows them.
function RoguiArrangeCells(plan, cells)
    local placed = {}
    local i
    for i = 1, table.getn(cells) do
        if plan.capacity > 0 and i > plan.capacity then break end
        local cell = cells[i]
        local slot = i - 1
        local row = floor(slot / plan.columns)
        local column = slot - row * plan.columns
        placed[i] = {
            index = i,
            id = cell.id,
            category = cell.category,
            page = 0,
            row = row,
            column = column,
            x = plan.padding + column * (plan.cellW + plan.gapX),
            y = plan.padding + plan.headerH + row * (plan.cellH + plan.gapY),
            groupStart = i == 1 or cells[i - 1].category ~= cell.category,
        }
    end
    return placed
end

--- Where the panel sits, in design units. `widthUnits` and `heightUnits` are
--- the screen in design units, `panelW`/`panelH` the planned panel size.
function RoguiDockOrigin(dock, widthUnits, heightUnits, panelW, panelH, offset)
    offset = offset or 8
    local x = floor((widthUnits - panelW) / 2)
    local y = offset
    if dock == 'bottom' then
        y = heightUnits - panelH - offset
    elseif dock == 'left' then
        x = offset
        y = floor((heightUnits - panelH) / 2)
    elseif dock == 'right' then
        x = widthUnits - panelW - offset
        y = floor((heightUnits - panelH) / 2)
    end
    if x < offset then x = offset end
    if y < offset then y = offset end
    if x + panelW > widthUnits - offset then x = widthUnits - panelW - offset end
    if y + panelH > heightUnits - offset then y = heightUnits - panelH - offset end
    if x < 0 then x = 0 end
    if y < 0 then y = 0 end
    return x, y
end
