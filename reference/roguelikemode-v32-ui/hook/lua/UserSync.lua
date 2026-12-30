-- Roguelike Mode - sim to UI bridge. Routes offers, picks, stats and the
-- one-second tick to their UI modules. Runs after the original OnSync.
local RLX_OnSync = OnSync
function OnSync()
    RLX_OnSync()

    if not Sync.RLX then return end

    -- Class offer. Republished every tick while one is pending, because Sync
    -- is cleared after each UI frame and a single publish was missed entirely
    -- by clients whose panel was not yet listening.
    if Sync.RLX.ClassOffers ~= nil then
        pcall(function()
            import('/mods/roguelikemode/modules/ui/class_panel.lua')
                .StoreOffers(Sync.RLX.ClassOffers)
        end)
    end

    if Sync.RLX.Offers ~= nil then
        pcall(function()
            import('/mods/roguelikemode/modules/ui/offer_panel.lua').OnOffers(Sync.RLX.Offers)
        end)
    end

    if Sync.RLX.Picked ~= nil then
        pcall(function()
            import('/mods/roguelikemode/modules/ui/offer_panel.lua').OnPicked(Sync.RLX.Picked)
        end)
    end

    if Sync.RLX.Stats ~= nil then
        pcall(function()
            import('/mods/roguelikemode/modules/ui/stat_panel.lua').OnStats(Sync.RLX.Stats)
        end)
    end

    if Sync.RLX.Tick ~= nil then
        pcall(function()
            import('/mods/roguelikemode/modules/ui/buy_panel.lua').OnTick(Sync.RLX.Tick)
        end)
        pcall(function()
            import('/mods/roguelikemode/modules/ui/stat_panel.lua').OnTick(Sync.RLX.Tick)
        end)
    end
    -- Build cost modifiers for hook/lua/ui/game/unitviewDetail.lua. Stored on
    -- _G because that hook lives in a different file environment.
    if Sync.RLX ~= nil and Sync.RLX.CostMods ~= nil then
        rawset(_G, 'RLX_UICostMods', Sync.RLX.CostMods)
    end

end
