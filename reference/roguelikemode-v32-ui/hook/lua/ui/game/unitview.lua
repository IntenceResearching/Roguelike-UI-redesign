-- Roguelike Mode - make the shield readout tell the truth.
--
-- The base game builds the shield line entirely from the BLUEPRINT:
--
--     local shieldMaxHealth = shield.ShieldMaxHealth or 0
--     local shieldHealth = math.floor(shieldMaxHealth * info.shieldRatio)
--
-- The RATIO is live from the sim, but the MAXIMUM is a blueprint constant, so a
-- buffed shield would keep reading its base number forever. Editing the
-- blueprint would fix the display and hand the buff to every player in the
-- game, so the sim publishes the real number per unit instead with
--     unit:UpdateStat('ModSetShieldMaxHealth', value)
-- and this reads it back with
--     info.userUnit:GetStat('ModSetShieldMaxHealth', 0).Value
--
-- That is FA's own sim to UI channel: per unit, event driven, no polling, and
-- the entry clears itself when the unit dies. It also needs no enhancement
-- walk, because the stat is a finished absolute rather than a multiplier on a
-- blueprint field, so the ACU's shield works with no special case.
--
-- UpdateWindow is a global in the base file and `controls` is a file level
-- global, so both are in scope here. The original runs first and only the one
-- string is overwritten afterwards.
--
-- Explicit params only, no varargs.

local RLX_UpdateWindow = UpdateWindow

function UpdateWindow(info)
    RLX_UpdateWindow(info)

    pcall(function()
        if info == nil or info.userUnit == nil then return end
        if (info.shieldRatio or 0) <= 0 then return end

        local maxHP = 0
        pcall(function()
            maxHP = info.userUnit:GetStat('ModSetShieldMaxHealth', 0).Value or 0
        end)
        if maxHP <= 0 then return end

        -- Shield regen is read from the BLUEPRINT by the base game, so a
        -- buffed value needs publishing separately from the maximum.
        local regen = 0
        pcall(function()
            regen = info.userUnit:GetStat('ModSetShieldRegen', 0).Value or 0
        end)
        if regen <= 0 then
            local bp = info.userUnit:GetBlueprint()
            if bp and bp.Defense and bp.Defense.Shield then
                regen = bp.Defense.Shield.ShieldRegenRate or 0
            end
        end

        local cur = math.floor(maxHP * info.shieldRatio)
        local txt = string.format("%d / %d", cur, maxHP)
        if regen > 0 then
            txt = txt .. string.format("+%d/s", regen)
        end

        controls.shieldText:Show()
        controls.shieldText:SetText(txt)
    end)
end
