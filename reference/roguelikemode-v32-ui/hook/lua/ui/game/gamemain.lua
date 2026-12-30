-- Roguelike Mode - build the UI panels once the in-game UI exists.
do
    local oldCreateUI = CreateUI
    function CreateUI(isReplay)
        oldCreateUI(isReplay)
        pcall(function()
            import('/mods/roguelikemode/modules/ui/stat_panel.lua').Init()
        end)
        pcall(function()
            import('/mods/roguelikemode/modules/ui/buy_panel.lua').Init()
        end)
    end
end
