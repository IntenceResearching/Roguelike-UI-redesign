-- Sync hook: hands the panel the state that only exists for one frame.
--
--   * Sync.RLX       - Roguelike Mode's own published state (lua/bridge.lua
--                      reads it; the engine clears Sync after the frame, so
--                      this hook is the only reliable place to look)
--   * Sync.RoguelikeUI - a table written by an optional companion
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
            local rlx = sync.RLX
            if payload == nil and rlx == nil then return end
            local ok, err = pcall(function()
                if not ui then ui = import(path .. '/lua/ui.lua') end
                -- RoguiUpdate with no argument reads Sync.RLX itself through the
                -- bridge; the optional payload is still honoured.
                ui.RoguiUpdate(payload)
            end)
            if not ok then report(err) end
        end
    end
end
