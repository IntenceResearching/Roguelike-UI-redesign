-- Sync hook: lets a bridge (or the roguelike mod itself) push a payload that
-- is picked up immediately instead of on the panel's own timer.
--
-- Two entry points are checked, cheapest first:
--   * Sync.RoguelikeUI      - a table written by a sim/UI companion
--   * RoguelikeUI.Push(...) - a function call from anywhere in the UI env

do
    local path = false
    local mods = rawget(_G, '__active_mods')
    if type(mods) == 'table' then
        local _, mod
        for _, mod in pairs(mods) do
            if type(mod) == 'table' and type(mod.uid) == 'string'
                and string.find(mod.uid, '^roguelike_ui_redesign_%d+$') then
                path = mod.location
                break
            end
        end
    end

    local failures = 0
    local ui = false
    local function report(err)
        if failures >= 3 then return end
        failures = failures + 1
        WARN('[ROGUI] sync_ui_failed: ' .. tostring(err))
    end

    if path then
        local previous = OnSync
        function OnSync()
            previous()
            local sync = rawget(_G, 'Sync')
            if type(sync) ~= 'table' then return end
            local payload = sync.RoguelikeUI
            if payload == nil then return end
            local ok, err = pcall(function()
                if not ui then ui = import(path .. '/lua/ui.lua') end
                ui.RoguiUpdate(payload)
            end)
            if not ok then report(err) end
        end
    end
end
