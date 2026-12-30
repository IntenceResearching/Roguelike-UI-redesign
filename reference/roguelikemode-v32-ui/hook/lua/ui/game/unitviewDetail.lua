-- Roguelike Mode - show the real build cost.
--
-- DisplayResources is where the build menu renders a unit's price:
--
--     View.BuildCostGroup.MassValue:SetText(string.format("%d (%d)", -mass, consumeMass))
--
-- The numbers come straight from the blueprint, so a cost discount or increase
-- would never appear. Editing the blueprint would fix the display and change
-- the price for every player in the game, so instead the sim syncs each army's
-- cost modifiers and this scales the figures on the way out.
--
-- It is a global in the base file, so it can simply be wrapped.
--
-- Explicit params only, no varargs.

local RLX_DisplayResources = DisplayResources

function DisplayResources(bp, time, energy, mass)
    local m = 1
    pcall(function()
        local mods = rawget(_G, 'RLX_UICostMods')
        if mods == nil then return end
        local army = GetFocusArmy()
        if army == nil or army < 1 then return end
        local mine = mods[army]
        if mine == nil or bp == nil then return end

        local cats = {}
        for _, c in bp.Categories or {} do cats[c] = true end

        -- url0401 is the Scathis: mobile, but priced as a building.
        local isBuilding = cats.STRUCTURE or false
        if bp.BlueprintId == 'url0401' then isBuilding = true end

        local discount = 0
        if isBuilding then
            local excluded = false
            -- Mirrors RLX_CostMultFor in modules/sim/apply.lua. Nuke silos and
            -- strategic missile defence are never discounted. Tactical missile
            -- launchers are, so SILO alone is not the test.
            if cats.STRUCTURE and cats.SILO and (cats.NUKE or cats.ANTIMISSILE) then
                excluded = true
            end
            if not excluded and not mine.heavy then
                if (cats.TECH3 and cats.ARTILLERY)
                   or (cats.STRUCTURE and cats.EXPERIMENTAL)
                   or bp.BlueprintId == 'url0401' then
                    excluded = true
                end
            end
            if not excluded then discount = mine.BUILDING or 0 end
        else
            discount = mine.UNIT or 0
            -- Swarm and Elite Cadre, units only. The sim always charged this,
            -- but the price shown here left it out, so with a cost card taken
            -- the menu showed only the card's discount and the class's 20
            -- percent looked gone.
            if mine.classUnit ~= nil then m = m * mine.classUnit end
        end
        m = m * (1 - discount * 0.01)

        local floor = mine.floor or 0.25
        if m < floor then m = floor end
    end)

    if m ~= 1 then
        energy = energy * m
        mass = mass * m
    end
    return RLX_DisplayResources(bp, time, energy, mass)
end
