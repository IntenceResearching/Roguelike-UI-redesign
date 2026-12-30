-- Entry point for the redesign: created once per game, right after the stock
-- game UI exists, and kept in sync with the two engine states that matter:
-- "game UI hidden" (HideGameUI) and "cutscene running" (NISMode).
--
-- Everything is wrapped in `do ... end` so nothing leaks but the wrapper.
-- Engine rules used here: strict globals (rawget), UI has no sim API, and a
-- UI mod is loaded through __active_mods (its uid carries the version).

do
    local function location()
        local mods = rawget(_G, '__active_mods')
        if type(mods) ~= 'table' then return false end
        local _, mod
        for _, mod in pairs(mods) do
            if type(mod) == 'table' and type(mod.uid) == 'string'
                and string.find(mod.uid, '^roguelike_ui_redesign_%d+$') then
                return mod.location, mod
            end
        end
        return false
    end

    local function ui()
        local path = location()
        if not path then return false end
        local ok, module = pcall(import, path .. '/lua/ui.lua')
        if not ok then
            WARN('[ROGUI] import failed: ' .. tostring(module))
            return false
        end
        return module
    end

    local previousCreateUI = CreateUI
    function CreateUI(isReplay)
        previousCreateUI(isReplay)
        local path, mod = location()
        if not path then return end
        local ok, err = pcall(function()
            local module = import(path .. '/lua/ui.lua')
            module.Create(mod)
        end)
        if not ok then WARN('[ROGUI] create failed: ' .. tostring(err)) end
    end

    -- Following the stock game UI is what "hide it like the rest of the HUD"
    -- means: the engine hides its own clusters during a cutscene, when the
    -- loading screen runs and whenever a mission script asks for it.
    local previousHideGameUI = HideGameUI
    function HideGameUI(state)
        previousHideGameUI(state)
        local module = ui()
        if not module then return end
        local ok, err = pcall(module.RoguiSetGameUIHidden, state == 'on')
        if not ok then WARN('[ROGUI] hide hook failed: ' .. tostring(err)) end
    end

    -- NISMode is the cutscene switch. Card offers are held back while it is
    -- on, which is the "cards only when the cutscene is over" requirement.
    local previousNISMode = NISMode
    function NISMode(state)
        previousNISMode(state)
        local module = ui()
        if not module then return end
        local ok, err = pcall(module.RoguiSetNIS, state)
        if not ok then WARN('[ROGUI] nis hook failed: ' .. tostring(err)) end
    end
end
