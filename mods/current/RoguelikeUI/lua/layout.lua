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

--- Plan the grid.
--- input = {
---   widthUnits, heightUnits, preset, dock,
---   cellW, cellH, gapX, gapY, groupGap, padding, headerH,
---   totalCells, groupCount,
--- }
function RoguiPlan(input)
    local preset = RoguiPresetFor(input.widthUnits, input.preset)
    local padding = input.padding or 8
    local cellW = input.cellW or 46
    local cellH = input.cellH or 50
    local gapX = input.gapX or 4
    local gapY = input.gapY or 4
    local rowsAllowed = maxRows[preset] or 1

    -- Docked to the left or right edge the strip is narrower on purpose: it
    -- must not eat the map when the player keeps it there.
    local percent = 1
    if input.dock == 'left' or input.dock == 'right' then percent = 0.55 end

    local available = floor((input.widthUnits - padding * 2) * percent)
    -- A cap per preset keeps the sheet from becoming a full-width wall of
    -- cells: the wide preset may use 64 percent of the screen, the compact one
    -- 78 percent, the minimal one 90 percent.
    local fraction = 0.64
    if preset == 'compact' then fraction = 0.78 elseif preset == 'minimal' then fraction = 0.9 end
    local capped = floor(input.widthUnits * fraction)
    if available > capped then available = capped end
    if available < cellW + padding * 2 then available = cellW + padding * 2 end

    local columns = floor((available + gapX) / (cellW + gapX))
    if columns < 1 then columns = 1 end
    local maxColumns = floor((input.widthUnits - padding * 2 + gapX) / (cellW + gapX))
    if columns > maxColumns then columns = maxColumns end

    local rows = rowsAllowed
    local capacity = columns * rows
    local total = input.totalCells or 0
    if capacity > total and total > 0 then
        local needed = floor((total + columns - 1) / columns)
        if needed < 1 then needed = 1 end
        if needed < rows then rows = needed end
        capacity = columns * rows
    end

    local pageCount = 1
    if capacity > 0 and total > capacity then
        pageCount = floor((total + capacity - 1) / capacity)
    end

    local railH = input.railH or 15
    local showRail = preset ~= 'minimal'
    local railOffset = 0
    if showRail then railOffset = railH + 2 end

    local width = padding * 2 + columns * cellW + (columns - 1) * gapX
    local height = padding * 2 + (input.headerH or 22) + railOffset
        + rows * cellH + (rows - 1) * gapY
    if total == 0 then
        width = input.minWidth or 220
    end

    return {
        preset = preset,
        columns = columns,
        rows = rows,
        capacity = capacity,
        pageCount = pageCount,
        width = width,
        height = height,
        padding = padding,
        cellW = cellW,
        cellH = cellH,
        gapX = gapX,
        gapY = gapY,
        headerH = input.headerH or 22,
        railH = railH,
        railOffset = railOffset,
        showRail = showRail,
        showHeader = preset == 'wide',
        showValues = true,
        dock = input.dock or 'top',
    }
end

--- Arrange cells into a plan. Cells are given in catalogue order (category
--- major) and must not be split across a page break inside one category when
--- that can be avoided. Returns { {index=, slot=, row=, column=, x=, y=}, ... }
--- plus the page each cell belongs to.
function RoguiArrangeCells(plan, cells)
    local placed = {}
    local slot = 0
    local row = 0
    local column = 0
    local page = 0
    local i
    local groupStart = true
    local groupRemaining = 0
    local previousCategory = false
    local capacity = plan.capacity

    local function nextSlot()
        if column >= plan.columns then
            column = 0
            row = row + 1
        end
        if row >= plan.rows then
            row = 0
            column = 0
            page = page + 1
        end
    end

    for i = 1, table.getn(cells) do
        local cell = cells[i]
        if previousCategory ~= cell.category then
            -- Start a new category on its own line unless the rest of the
            -- current line can hold at least two of its cells.
            groupRemaining = 0
            local j
            for j = i, table.getn(cells) do
                if cells[j].category == cell.category then
                    groupRemaining = groupRemaining + 1
                else
                    break
                end
            end
            local free = plan.columns - column
            if column > 0 and free < 2 and groupRemaining > free then
                column = 0
                row = row + 1
                if row >= plan.rows then
                    row = 0
                    column = 0
                    page = page + 1
                end
            end
            previousCategory = cell.category
            groupStart = true
        end

        nextSlot()
        slot = slot + 1
        placed[slot] = {
            index = i,
            id = cell.id,
            category = cell.category,
            page = page,
            row = row,
            column = column,
            x = plan.padding + column * (plan.cellW + plan.gapX),
            y = plan.padding + plan.headerH + plan.railOffset + row * (plan.cellH + plan.gapY),
            groupStart = groupStart,
        }
        groupStart = false
        column = column + 1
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
