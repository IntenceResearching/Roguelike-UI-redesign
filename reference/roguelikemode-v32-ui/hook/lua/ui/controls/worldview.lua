-- Ground-fire cursor decal: show the splash radius the unit ACTUALLY has.
--
-- FA sizes that circle in this file, from the SHARED blueprint:
--
--     GetSelectedWeaponsWithReticules -> u:GetBlueprint().Weapon[i].DamageRadius
--     RadiusDecalFunction             -> scale = maxRadius * 2
--
-- Our splash buff is a per weapon instance `wep.DamageRadiusMod` set on the
-- sim, which the UI cannot see, so the circle could only ever draw the
-- unmodified blueprint value. The damage itself was always correct; only the
-- drawing was behind.
--
-- OnCursorDecals is a METHOD on the WorldView class and takes the decal
-- producing function as an argument, so the function is wrapped rather than
-- reimplemented: FA still decides which weapons qualify, which texture to use
-- and what the base radius is, and the wrapper only enlarges the result. If FA
-- changes any of that, this follows it.
--
-- scale is radius * 2, so adding bonus * 2 to scale adds exactly bonus to the
-- radius on screen.

local RLX_StatPanel = '/mods/roguelikemode/modules/ui/stat_panel.lua'
local RLX_Config    = '/mods/roguelikemode/data/config.lua'

-- Splash is INVENTED on weapons that had none unless this is on, which is the
-- case FA draws no ring for at all: RadiusDecalFunction bails out when the
-- largest blueprint DamageRadius is zero, so there is nothing to enlarge and
-- the ring has to be built from scratch. Read from config so the two sides
-- agree on whether that can happen.
local RLX_OnlyExisting = false
local RLX_OnlyRead     = false

local function RLX_AddsToWeaponsWithoutSplash()
    if not RLX_OnlyRead then
        RLX_OnlyRead = true
        pcall(function()
            local C = import(RLX_Config).CONFIG
            if C ~= nil then RLX_OnlyExisting = C.AoeOnlyExistingSplash and true or false end
        end)
    end
    return not RLX_OnlyExisting
end

-- FA's own texture and its own sizing rule, so a built ring matches an
-- enlarged one exactly.
local RLX_DECAL = '/textures/ui/common/game/AreaTargetDecal/weapon_icon_small.dds'

-- The attack cursors, BOTH of them. Attack and ground fire are separate
-- handlers with separate identifiers (OnCursorAttack and OnCursorAttackGround),
-- and ground fire is the one that matters here: gating on 'RULEUCC_Attack'
-- alone meant the ring was never built for the case it exists for.
--
-- Nuke, tactical and overcharge are deliberately not included. They draw rings
-- from their own blueprint fields and have nothing to do with our splash, so
-- inventing a ring there would be a lie.
local function RLX_IsAttackCursor(identifier)
    return identifier == 'RULEUCC_Attack'
        or identifier == 'RULEUCC_AttackGround'
end

-- Read once. The strings live in data/config.lua so the sim and this file
-- classify a unit the same way; if a category is retuned there, both move.
local RLX_CatsRead = false
local RLX_CatACU   = 'COMMAND'
local RLX_CatBase  = 'STRUCTURE'

local function RLX_ReadCats()
    if RLX_CatsRead then return end
    RLX_CatsRead = true
    pcall(function()
        local C = import(RLX_Config).CONFIG
        if C ~= nil and C.Categories ~= nil then
            RLX_CatACU  = C.Categories.ACU     or RLX_CatACU
            RLX_CatBase = C.Categories.BaseAll or RLX_CatBase
        end
    end)
end

-- Whether the Heavy Artillery option widened the structure set.
local RLX_HeavyRead = false
local RLX_Heavy     = false

local function RLX_HeavyArty()
    if not RLX_HeavyRead then
        RLX_HeavyRead = true
        pcall(function()
            local si = SessionGetScenarioInfo()
            local o = si and si.Options and si.Options.Roguelike_BigGuns
            RLX_Heavy = (tonumber(o) or 0) == 1
        end)
    end
    return RLX_Heavy
end

-- Mirrors DomainOf in modules/sim/apply.lua, in the same order. Every category
-- involved is a single plain name, so CategoriesHash answers it directly and no
-- expression parsing is needed.
local function RLX_DomainOf(bp)
    if bp == nil or bp.CategoriesHash == nil then return 'LAND' end
    RLX_ReadCats()
    local h = bp.CategoriesHash
    if h[RLX_CatACU]  then return 'ACU'  end
    if h[RLX_CatBase] then return 'BASE' end
    if h['AIR']       then return 'AIR'  end
    if h['NAVAL']     then return 'NAVY' end
    return 'LAND'
end

-- Silos never draw a ring. Nuke silos and strategic missile defence take no
-- weapon stats at all (StrategicSilo in data/config.lua), so without this a
-- nuke silo, which is a STRUCTURE and would report the structure splash bonus,
-- would draw an enlarged ring for a buff it never receives. Tactical missile
-- launchers are SILO too and do take weapon stats, but they fire on the
-- tactical missile command, which never reaches this ring, so excluding all of
-- SILO is safe. T3 artillery is carved out unless Heavy Artillery is on.
local function RLX_TakesWeaponBuff(bp, dom)
    if dom ~= 'BASE' then return true end
    if bp == nil or bp.CategoriesHash == nil then return false end
    local h = bp.CategoriesHash
    if h['SILO'] then return false end
    if RLX_HeavyArty() then
        -- BaseWeaponsHeavy: 'STRUCTURE'. Everything else qualifies.
        return true
    end
    -- BaseWeapons: 'STRUCTURE * (TECH1 + TECH2 + TECH3) - (TECH3 * ARTILLERY)'
    if h['TECH3'] and h['ARTILLERY'] then return false end
    if not (h['TECH1'] or h['TECH2'] or h['TECH3']) then return false end
    return true
end

-- Experimentals take half of every percentage when the lobby option is on, and
-- splash is halved with the rest, so the circle has to halve it too or it
-- over-reports on a Mavor or a Scathis.
local RLX_ExpHalfRead = false
local RLX_ExpHalf     = false

local function RLX_IsExpHalf()
    if not RLX_ExpHalfRead then
        RLX_ExpHalfRead = true
        pcall(function()
            local si = SessionGetScenarioInfo()
            local o = si and si.Options and si.Options.Roguelike_ExpHalf
            RLX_ExpHalf = (tonumber(o) or 0) == 1
        end)
    end
    return RLX_ExpHalf
end

-- Does anything selected actually take our splash and have a weapon to put it
-- on?
--
-- Deliberately does NOT require SHOWATTACKRETICLE. Only 77 of the game's 506
-- units carry that category, essentially artillery, bombers and commanders, and
-- FA draws no ring for anything else whether it splashes or not. That is a
-- sensible default when splash comes from the blueprint, because a unit either
-- has it forever or never. It is the wrong rule once splash can be GRANTED: a
-- buffed Mantis or point defence really does splash now, and the whole point of
-- this hook is to show it. FA's own path is untouched; this only governs the
-- ring we build ourselves.
-- Weapons the sim never touches, so they never gain splash and must not raise a
-- ring. Same list as C.SkipWeapons in data/config.lua.
local RLX_SkipWeapon = {
    DeathWeapon    = true,
    DeathImpact    = true,
    TeleportWeapon = true,
}

local function RLX_SelectionCanShowRing()
    local ok = false
    pcall(function()
        local sel = GetSelectedUnits()
        if sel == nil then return end
        for i = 1, table.getn(sel) do
            local bp = nil
            pcall(function() bp = sel[i]:GetBlueprint() end)
            if bp ~= nil and bp.Weapon ~= nil then
                local dom = RLX_DomainOf(bp)
                if RLX_TakesWeaponBuff(bp, dom) then
                    for _, w in bp.Weapon do
                        -- Exactly what ApplyWeapons in modules/sim/apply.lua
                        -- requires before it will touch a weapon: not a Death
                        -- weapon, not in the skip list, and doing real damage.
                        --
                        -- This used to also demand RangeCategory. That field is
                        -- present on ZERO of the game's 677 weapon blueprints,
                        -- so the test was never true and no ring was ever built
                        -- for anything. The commander looked like it worked
                        -- only because it already has splash on Overcharge and
                        -- its tactical missile, so it was taking the enlarge
                        -- path instead.
                        -- Interceptors ('Defense': TMD, anti-torpedo, SMD)
                        -- never take splash either, see IsFrozenWeapon.
                        local cat = w.WeaponCategory or ''
                        local lbl = w.Label or ''
                        if cat ~= 'Death' and cat ~= 'Defense' and not RLX_SkipWeapon[lbl]
                           and (w.Damage or 0) > 0 then
                            ok = true
                        end
                    end
                end
            end
        end
    end)
    return ok
end

-- The largest splash bonus across the current selection.
--
-- FA already takes the MAX radius over everything selected, so taking the max
-- bonus matches it: a mixed selection shows one circle either way.
--
-- Starts at nil rather than 0 so an all-negative selection still reports a
-- negative. Seeding it at 0 would mean a shrunken radius silently drew at full
-- size.
local function RLX_SelectionAoeBonus()
    local best = nil
    pcall(function()
        local sel = GetSelectedUnits()
        if sel == nil then return end
        local panel = import(RLX_StatPanel)
        if panel == nil or panel.AoeBonusFor == nil then return end
        local half = RLX_IsExpHalf()
        for i = 1, table.getn(sel) do
            local u = sel[i]
            local bp = nil
            pcall(function() bp = u:GetBlueprint() end)
            if bp ~= nil then
                local dom = RLX_DomainOf(bp)
                local v = 0
                if RLX_TakesWeaponBuff(bp, dom) then
                    v = panel.AoeBonusFor(dom)
                end
                if half and bp.CategoriesHash ~= nil
                   and bp.CategoriesHash['EXPERIMENTAL'] then
                    v = v * 0.5
                end
                if best == nil or v > best then best = v end
            end
        end
    end)
    if best == nil then return 0 end
    return best
end


local RLX_OldOnCursorDecals = WorldView.OnCursorDecals
function WorldView:OnCursorDecals(identifier, enabled, changed, getDecalsBasedOnSelection)
    local inner = getDecalsBasedOnSelection

    if inner ~= nil then
        getDecalsBasedOnSelection = function()
            local data = inner()

            -- FA returns `false` when nothing selected has any blueprint splash
            -- at all. That is the case a unit with no splash falls into, so a
            -- bonus on it had nothing to enlarge and drew nothing. Build the
            -- ring here instead, using FA's own texture and sizing.
            if type(data) ~= 'table' then
                if not RLX_IsAttackCursor(identifier) then return data end
                if not RLX_AddsToWeaponsWithoutSplash() then return data end
                local b = RLX_SelectionAoeBonus()
                if b <= 0 then return data end
                if not RLX_SelectionCanShowRing() then return data end
                return { { texture = RLX_DECAL, scale = b * 2 } }
            end

            local bonus = RLX_SelectionAoeBonus()
            if bonus ~= 0 then
                for k, instance in data do
                    local _i = instance
                    if type(_i) == 'table' and type(_i.scale) == 'number' then
                        local ns = _i.scale + bonus * 2
                        -- Clamp the finished radius, not the bonus, matching
                        -- apply.lua. A negative scale would reach
                        -- decal:SetScale, and nothing good comes of that.
                        if ns < 0 then ns = 0 end
                        _i.scale = ns
                    end
                end
            end
            return data
        end
    end

    return RLX_OldOnCursorDecals(self, identifier, enabled, changed,
                                 getDecalsBasedOnSelection)
end
