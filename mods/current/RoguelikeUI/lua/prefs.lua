-- Persistence of the panel configuration in the FAF profile.
--
-- A UI mod cannot add lobby options (those are sim-side), and it should not
-- inject rows into the stock Options screen either. The configuration lives in
-- the player profile under one field and is edited from the panel's own gear
-- menu: preset, dock, hide mode, zero cells, position, page, pin.
--
-- Engine rules: strict globals (read only through rawget), Lua 5.0 only.

local FIELD = 'roguelike_ui_redesign'

local function prefsModule()
    return rawget(_G, 'Prefs')
end

--- Factory defaults. Every value here is also the repair value used when a
--- stored value fails validation (an old profile, a hand-edited file).
function RoguiDefaults()
    return {
        preset = 'auto',
        dock = 'top',
        hideMode = 'follow_ui',
        -- "Changed only", like the original panel: the sheet shows the stats
        -- that were actually touched and stays small until picks accumulate.
        showZeros = false,
        rails = false,
        collapsed = false,
        pinned = false,
        page = 0,
        x = nil,
        y = nil,
        source = 'auto',
        -- The sheet sits on the mod's own panel: same corner, same anchor, and
        -- it moves when the mod moves its panel. Only a drag breaks the tie.
        attach = true,
        -- Rows of the strip: the player's choice, 1..4. Each row is exactly the
        -- height of an eco row, and the strip never gets wider than the eco
        -- panel, so more rows means more stats, not a bigger cell.
        rows = 2,
        -- Cards stay the mod's: the redesign does not repaint the offer window.
        ownCards = false,
        -- 'hide' takes over Roguelike Mode's own stat panel; 'show' hands it
        -- back for the players who want its AutoPick and Reset Picks controls.
        originalPanel = 'hide',
        -- Hidden by the edge tab, not by the game UI: the player asked for a
        -- clear map and expects the little arrow to bring the panel back.
        tabHidden = false,
        -- Demo feed. OFF by default: without Roguelike Mode the mod draws
        -- nothing at all instead of inventing numbers. Only a developer profile
        -- (or the test suite) turns this on to see the layout without the mod.
        demo = false,
    }
end

local function isOneOf(value, list)
    local i
    for i = 1, table.getn(list) do
        if list[i] == value then return true end
    end
    return false
end

--- Repair any stored table into a usable configuration.
function RoguiSanitize(stored)
    local config = RoguiDefaults()
    if type(stored) ~= 'table' then return config end

    local enums = { 'auto', 'wide', 'compact', 'minimal' }
    if isOneOf(stored.preset, enums) then config.preset = stored.preset end
    if isOneOf(stored.dock, { 'top', 'bottom', 'left', 'right' }) then config.dock = stored.dock end
    if isOneOf(stored.hideMode, { 'follow_ui', 'idle_fade', 'always' }) then config.hideMode = stored.hideMode end
    if isOneOf(stored.source, { 'auto', 'bridge', 'demo' }) then config.source = stored.source end
    if isOneOf(stored.originalPanel, { 'hide', 'show' }) then config.originalPanel = stored.originalPanel end
    if stored.showZeros == true or stored.showZeros == false then config.showZeros = stored.showZeros end
    if stored.collapsed == true or stored.collapsed == false then config.collapsed = stored.collapsed end
    if stored.pinned == true or stored.pinned == false then config.pinned = stored.pinned end
    if stored.tabHidden == true or stored.tabHidden == false then config.tabHidden = stored.tabHidden end
    if stored.rails == true or stored.rails == false then config.rails = stored.rails end
    if stored.attach == true or stored.attach == false then config.attach = stored.attach end
    if stored.demo == true or stored.demo == false then config.demo = stored.demo end
    if stored.ownCards == true or stored.ownCards == false then config.ownCards = stored.ownCards end
    if type(stored.rows) == 'number' and stored.rows >= 1 and stored.rows <= 4 then
        config.rows = math.floor(stored.rows)
    end
    if type(stored.page) == 'number' and stored.page >= 0 then config.page = math.floor(stored.page) end
    if type(stored.x) == 'number' then config.x = stored.x end
    if type(stored.y) == 'number' then config.y = stored.y end
    return config
end

--- Load the stored configuration. Never throws: a missing or unreadable
--- profile simply yields defaults.
function RoguiLoad()
    local prefs = prefsModule()
    if not prefs then return RoguiDefaults() end
    local ok, stored = pcall(function() return prefs.GetFromCurrentProfile(FIELD) end)
    if not ok then return RoguiDefaults() end
    return RoguiSanitize(stored)
end

--- Store the configuration. Returns true when it was written.
function RoguiSave(config)
    local prefs = prefsModule()
    if not prefs then return false end
    local clean = RoguiSanitize(config)
    local ok = pcall(function() prefs.SetToCurrentProfile(FIELD, clean) end)
    return ok
end
