-- =====================================================================
-- Roguelike Mode - central tuning file.
--
-- EDIT THIS IN NOTEPAD. Everything here is plain numbers and strings.
-- Nothing in this file needs the game restarted to be re-read beyond the
-- normal "restart the match" that any sim mod change needs.
--
-- The buff lists themselves live in:
--     data/buffs_common.lua
--     data/buffs_uncommon.lua
--     data/buffs_rare.lua
--     data/buffs_legendary.lua
-- See data/README.txt for the field reference.
-- =====================================================================

CONFIG = {

    -- ---------------------------------------------------------------
    -- Offers
    -- ---------------------------------------------------------------
    CardCount   = 3,    -- cards shown per offer
    PickSeconds = 30,   -- seconds before one is auto-picked at random

    -- Dead time after the offer window opens during which clicks on it do
    -- nothing. Stops a click you had already aimed at the map or a unit from
    -- landing on a card that appeared under your cursor. A click already on
    -- its way lands within a few tenths of a second; 0.8 was long enough to
    -- swallow deliberate clicks too.
    ClickGuardSeconds = 0.4,

    -- The same for the class window. A little longer, because a class is
    -- permanent and there is no next offer to correct a stray click on.
    ClassClickGuardSeconds = 0.6,

    -- ---------------------------------------------------------------
    -- Rarity roll weights.
    -- Rolled per card. Weights slide linearly from Early to Late
    -- between minute 0 and RampMinutes, then hold.
    -- These are relative weights, they do not have to add up to 100.
    -- ---------------------------------------------------------------
    RampMinutes = 35,

    WeightsEarly = { COMMON = 62, UNCOMMON = 28, RARE =  8, LEGENDARY =  2 },
    WeightsLate  = { COMMON = 28, UNCOMMON = 40, RARE = 23, LEGENDARY =  9 },

    -- If this many offers in a row contain nothing better than Uncommon,
    -- one card in the next offer is forced up to Rare or Legendary.
    -- Set to 0 to switch the pity counter off.
    PityOffers = 6,

    -- Rerolls. Pressing reroll pushes the pick deadline back by RerollSeconds
    -- rather than resetting it, so it buys thinking time without letting an
    -- offer be held open indefinitely. RerollEveryPicks is how many picks earn
    -- a banked reroll in the "every 5 rewards" mode.
    RerollSeconds    = 5,
    RerollEveryPicks = 5,

    -- Legendary cards and legendary loot trucks are locked out entirely for
    -- this many minutes at the start of a match, in every source mode. The
    -- early weight is only 2 in 100, but at a one minute interval with three
    -- cards that still surfaces one about a quarter of the time inside five
    -- minutes, which is far too early for a pick that can decide the game.
    LegendaryMinMinutes = 5,

    -- Shield cards are held back until shields actually exist in a game. T2
    -- shield generators are the first thing that can carry one, so before this
    -- the card is a guaranteed dud pick. 0 disables the gate.
    ShieldMinMinutes = 8,


    -- The rate is ASYMMETRIC, because the two resources are not worth the
    -- same. Buying mass with energy is the good trade and is priced harshly;
    -- buying energy with mass is the weaker trade, so it costs less mass than
    -- it would cost energy the other way round.
    --
    -- Energy pays (the card gives MASS):
    -- How much a domain doctrine's penalised domain pays, as a divisor of the
    -- bonus. 1 means it loses exactly what the other two gain. Does not apply
    -- to the economy doctrines, which roll their own rate below.
    DoctrinePenaltyDivisor = 1,

    -- Hard ceiling on any negative a CARD produces, in percent. Applied after
    -- the stat weighting and before class scaling, so this is what a card can
    -- charge and only a class can move it: one that doubles negatives takes a
    -- capped -15 to -30.
    MaxCardNerfPct         = 15,

    -- Every negative a card carries is then made this many percent smaller
    -- and rounded to a whole number, so a card that would charge 15 charges
    -- 12 and one that would charge 8 charges 6. Classes act on the reduced
    -- number. 0 switches the cut off.
    NerfCutPct             = 20,

    -- Scales the base a card charges, per rarity. Rare and Legendary carry two
    -- to four bonuses against one nerf; Uncommon carries one, so a flat rate
    -- hit it roughly three times as hard as a share of the card's value.
    -- Category affinity. Each card already taken in a category makes cards from
    -- that category more likely to be offered, up to a ceiling. Deliberately a
    -- nudge and not a guarantee: at the ceiling a category roughly doubles its
    -- share of the pool, which is very visible over a game without ever
    -- crowding the other categories out of an offer.
    -- Reset Picks. Inside the first ResetEarlyMinutes of the game a reset
    -- costs ResetEarlyLoss picks; after that ResetRefund of what you spent
    -- comes back, rounded down. ResetNoLegendPicks is how many of the
    -- refunded picks cannot roll Legendary.
    ResetEarlyMinutes   = 15,
    ResetEarlyLoss      = 1,
    ResetRefund         = 0.80,
    ResetNoLegendPicks  = 4,

    AffinityPerPick = 0.15,
    AffinityMax     = 2.5,

    NerfMultByRarity = {
        COMMON = 1, UNCOMMON = 0.5, RARE = 1, LEGENDARY = 1,
    },

    -- Economy doctrine exchange rate, expressed as bonus:penalty. A BIGGER
    -- number is a milder penalty, so 5 means +10 percent mass costs only 2
    -- percent energy. Rolled fresh for every offer so the trade is never
    -- quite the same twice. Legendary uses a lower ceiling because its bonus
    -- is far larger to begin with.
    EconRatioMin          = 2,
    EconRatioMax          = 5,
    EconRatioMaxLegendary = 4,
    -- Mass pays (the card gives ENERGY): milder, since energy is worth less.
    -- Flat extra energy cost on every economy doctrine, on top of the rolled
    -- exchange rate. The trade was too strong without it.
    EconPenaltyFlat           = 2,

    EconRatioMinMass          = 3,
    EconRatioMaxMass          = 7,
    EconRatioMaxMassLegendary = 6,

    -- ---------------------------------------------------------------
    -- Unit spawn cards.
    -- Final count = the card's own `count` * the tier multiplier below.
    -- Tier is chosen by game time.
    -- ---------------------------------------------------------------
    SpawnT2Minutes = 8,    -- T1 before this, T2 from here
    SpawnT3Minutes = 15,   -- T3 from here (nothing above T3 ever spawns)

    SpawnTierMult = { 3.0, 1.0, 0.6 },   -- [1] = T1, [2] = T2, [3] = T3

    -- Late game top-up. T3 is the ceiling and 3 units stops being interesting
    -- against a 40 minute economy, so past LateDropMinutes the count grows
    -- with time. Nothing else about drops changes: same tiers, same units.
    --
    --     count = base * tierMult * (1 + (minutes - LateDropMinutes) * Growth)
    --
    -- At the shipped 0.30 that is +30 percent of the base count per minute,
    -- so 25 min is unchanged, 30 min is 2.5x, 35 min is 4x, and the cap is
    -- reached just before minute 42.
    LateDropMinutes = 25,
    LateDropGrowth  = 0.30,
    LateDropMax     = 6.0,

    -- How far from the ACU spawned units are placed, and how far we will
    -- look for water before deciding a navy spawn card is impossible.
    SpawnRingMin   = 8,
    SpawnRingMax   = 13,
    SpawnWaterSeek = 60,

    -- ---------------------------------------------------------------
    -- Buying
    -- ---------------------------------------------------------------
    -- Escalating price formula is  cost * (BuyEscalation ^ purchases).
    -- 1.35 at a 2000 base price reads 2000 / 2700 / 3645 / 4920 / 6642.
    -- Set to 1.0 to make "escalating" behave the same as "flat".
    -- Fallback only. The live value comes from the "Pick Cost Escalation"
    -- lobby option, which drives the buy price and the mass-killed threshold
    -- from one number, and the ceiling comes from "Pick Cost Ceiling".
    BuyEscalation = 1.25,


    -- ---------------------------------------------------------------
    -- Area of effect
    -- ---------------------------------------------------------------
    -- AOE is the one stat measured in ABSOLUTE radius, not percent, because
    -- FA stores it as DamageRadiusMod, a flat number added to the weapon's
    -- blueprint radius. Cards use `add` instead of `pct` for it.
    --
    -- For scale: 343 weapons in the game have splash, the median radius is
    -- 2.0 and the mean is 3.1. So +0.5 is roughly a quarter more splash on a
    -- typical weapon, and radius scales area quadratically.
    --
    -- Ladder:  uncommon 0.5   rare 0.8   legendary 1.3
    --
    -- When false (the default) AOE gives splash to weapons that never had
    -- any, so a Brick gains a blast radius just like a mobile artillery piece
    -- does. Set it true to restrict AOE to weapons that already splash.
    AoeOnlyExistingSplash = false,

    -- ---------------------------------------------------------------
    -- Projectile lifetime
    -- ---------------------------------------------------------------
    -- A weapon's projectile expires after ProjectileLifetime seconds. Only
    -- weapons that set ProjectileLifetimeUsesMultiplier have that computed
    -- from MaxRadius; the rest use a FIXED number that does not move when we
    -- extend their range, so the shot dies in mid air short of the target.
    -- 151 weapons in the game are in that fixed group against 181 that scale.
    -- The Ythotha is a clean example: its LeftArm uses the multiplier and
    -- works, its RightArm is fixed at 1.0s with a muzzle velocity of 40 and a
    -- radius of 47, so it barely reaches even unbuffed.
    --
    -- When a unit has a range buff we set the lifetime ourselves from the
    -- buffed radius and the projectile's real speed. The margin covers arcs,
    -- which travel further than the straight line distance.
    ProjLifetimeMargin = 2.2,

    -- ---------------------------------------------------------------
    -- Beam length
    -- ---------------------------------------------------------------
    -- A beam's physical reach is MaximumBeamLength, a separate weapon field
    -- from MaxRadius, and the engine offers no way to change it at runtime:
    -- UnitWeapon has ChangeMaxRadius, ChangeDamage, ChangeRateOfFire and the
    -- rest, but nothing for beam length. So it has to be raised in the
    -- blueprint at load, which is what the Blueprints hook does.
    --
    -- Only 4 of the game's 19 beam weapons set the field at all; the other 15
    -- use an engine default that is evidently generous, so they are left
    -- alone rather than risk introducing a cap where none existed.
    --
    -- New length is MaxRadius * this, or the existing value if that is larger:
    --     Monkeylord MainGun      30 radius, 26 -> 90
    --     Aeon Quantum Beam       30 radius, 50 -> 90
    --     Cybran URB4201 Turret   31 radius, 60 -> 93
    --     Novax satellite         32 radius, 200 kept
    --
    -- NOT read from here. Beam length is set by merge blueprints, one small
    -- file per unit, in units/URL0402, units/UAA0310 and units/URB4201.
    -- Change the number in those files.
    BeamLength_SeeMergeBlueprints = 'units/<ID>/<ID>_unit.bp',

    -- Splash invented on a weapon that had none does NOT hurt its owner's own
    -- units. Every one of the 244 mobile weapons in the game with no splash
    -- leaves DamageFriendly unset, and FA defaults that to TRUE, so without
    -- this a blob of Bricks would shred itself the moment AOE was picked up.
    -- Weapons that already splash are left alone: artillery friendly fire is
    -- deliberate and players expect it.
    AoeNewSplashHurtsAllies = false,

    -- ---------------------------------------------------------------
    -- Loot trucks
    -- ---------------------------------------------------------------
    -- Wandering trucks carrying a named upgrade. Whoever lands the killing
    -- blow takes the reward. Spawned in mirrored sets so every corner of the
    -- map gets the same opportunity at the same moment.
    LootBlueprint = 'rlx0001',      -- our own copy, see units/RLX0001
    LootSetSize   = 4,              -- mirrored copies per wave
    LootFirstWave = 1.0,            -- multiplier on the interval for wave one
    LootSpeedMult = 1.2,            -- a touch faster than its blueprint speed
    LootWanderSeconds = 25,         -- how often it picks a new destination
    LootWanderRadius  = 0,          -- 0 roams the whole map; set e.g. 220 to
                                    -- keep each truck near where it spawned
    LootMaxAlive      = 0,          -- 0 means no limit; set >0 to skip a wave
                                    -- while that many trucks are still alive

    -- Health by the rarity of the reward it carries. A legendary truck should
    -- take a real force to bring down, not one raiding party.
    LootHealth = {
        COMMON    =  2000,
        UNCOMMON  =  4000,
        RARE      = 10000,
        LEGENDARY = 22500,
    },

    -- Rarity roll for what a truck carries. Uncommon is the floor: a truck
    -- that takes a while to kill must never pay out a common.
    LootWeights = { UNCOMMON = 40, RARE = 44, LEGENDARY = 16 },

    -- In the "Loot trucks only" source mode, trucks are the sole way to earn
    -- anything, so every wave also spawns a mirrored set of COMMON trucks
    -- alongside the rolled one. Eight trucks per wave instead of four.
    LootCommonEscort = true,

    -- Fallback interval used if someone picks "Loot trucks only" while the
    -- Loot Trucks option is Off, which would otherwise be a game with no
    -- upgrades in it at all.
    LootOnlyFallbackInterval = 300,

    -- ---------------------------------------------------------------
    -- Earning picks from destruction (the "Mass Destroyed" lobby modes)
    --
    -- Measured in MASS VALUE destroyed, not kill count, read from the engine's
    -- own Enemies_MassValue_Destroyed stat. That is the same figure veterancy
    -- uses, so killing one experimental is worth hundreds of scouts and there
    -- is no reward for farming cheap units.
    -- ---------------------------------------------------------------
    -- Mass worth of enemy units you must destroy to earn the NEXT pick:
    --
    --     KillBase * (KillGrowth ^ n)      n = upgrades you already hold
    --
    -- With the shipped 1000 and 1.28 that reads:
    --     1st pick   1000 mass destroyed   (1000 total)
    --     2nd pick   1280               (2280 total)
    --     3rd pick   1638               (3918)
    --     5th pick   2684               (8699)
    --    10th pick   9223               (38591)
    --    15th pick  32255               (145700)
    --
    -- Raise KillGrowth to punish snowballing harder, lower it toward 1.0
    -- to make every pick cost the same. The count that drives it is the number
    -- of picks EARNED FROM KILLS only: buying one, taking a timed one or
    -- claiming a loot truck does not raise the bar, mirroring how the buy
    -- price counts purchases alone. Counted by the engine's
    -- own Enemies_MassValue_Destroyed stat, so reclaim and your own losses
    -- do not count, only enemy units you actually destroyed.
    KillBase   = 1000,
    KillGrowth = 1.28,

    -- ---------------------------------------------------------------
    -- Caps
    -- ---------------------------------------------------------------
    -- Most veterancy levels a player can stack onto a newly built unit.
    --
    -- 5 is the engine's own ceiling: AddVetExperience clamps with
    -- MathMin(level, 5) in lua/defaultcomponents.lua, so asking for more does
    -- nothing. This used to be 3, which quietly clipped two Legendary vet cards
    -- to 3 instead of 4.
    MaxVetLevels = 5,

    -- Floor for any stat multiplier. Rare and Legendary doctrines carry a
    -- penalty on one domain, and stacking several of them must never drive a
    -- stat to zero or below: 0.25 means a stat can never fall past -75%.
    MinMult = 0.25,

    -- ---------------------------------------------------------------
    -- Which units each domain and target covers.
    -- These are FA category expressions and are parsed at match start,
    -- so a typo shows up in the log as a parse warning rather than a crash.
    -- Class tokens are UPPERCASE. If you ever put a specific unit id in
    -- here it must be lowercase (categories.uel0201, not UEL0201).
    -- ---------------------------------------------------------------
    Categories = {
        -- ACU only. SACUs deliberately fall through to LAND.
        ACU = 'COMMAND',

        -- Structure health applies to every building you own.
        BaseAll = 'STRUCTURE',

        -- Structure weapon stats (damage, range, rate of fire, splash)
        -- apply ONLY to this set: every tech level of building EXCEPT
        -- T3 artillery, which outranges everything that could answer it.
        --
        -- Note that ParseEntityCategoryProperly evaluates strictly LEFT TO
        -- RIGHT with no operator precedence, so the brackets below are load
        -- bearing. "A * B - C" is (A * B) - C, but "A - B * C" is (A - B) * C.
        --
        -- Tactical missile launchers ARE included. Nuke and anti nuke silos
        -- are not carved out here because StrategicSilo below keeps them out
        -- of everything except health, under both this set and the heavy one.
        --
        -- Drop "- (TECH3 * ARTILLERY)" to include T3 artillery.
        BaseWeapons = 'STRUCTURE * (TECH1 + TECH2 + TECH3) - (TECH3 * ARTILLERY)',

        -- Used instead of the above when the "Heavy Artillery" lobby option is
        -- On. Every structure, with nothing carved out: T3 artillery and
        -- experimental buildings. Silos are still held back by StrategicSilo.
        BaseWeaponsHeavy = 'STRUCTURE',

        -- Nuke silos and strategic missile defence. These take HEALTH and
        -- nothing else: no weapon stats, no build power, no regeneration, no
        -- economy, no veterancy rate, no build cost discount, and the Heavy
        -- Artillery option does not change that.
        --
        -- The missiles they fire must fly exactly as the base game designed
        -- them. An interception is solved between two stock projectiles, so
        -- changing the speed, lifetime or hitbox of either one makes strategic
        -- missile defence miss. Build power was the hidden one: a silo builds
        -- its own missiles with its build rate, so the build power pool was
        -- quietly speeding up nuke and anti nuke production.
        --
        -- Matches all five nuke silos (four factions plus the Yolona Oss) and
        -- the four strategic missile defences. Tactical missile launchers are
        -- NOT silos of this kind and are buffed normally. Tactical missile
        -- defence takes health like any building, but its interceptor gun is
        -- frozen per weapon in apply.lua (IsFrozenWeapon), as are the nuke
        -- weapons on submarines, the Hauthuum and the UEF commander's Billy.
        StrategicSilo = 'STRUCTURE * SILO * (NUKE + ANTIMISSILE)',

        -- Units that receive NO buffs at all, unless Heavy Artillery is on, in
        -- which case nothing is excluded and this is not consulted.
        --
        -- SATELLITE is xea0002, the Novax defence satellite itself, which is
        -- the half that carries the weapon. xeb2402, the station that builds
        -- it, has no weapons at all and is an ordinary structure either way.
        -- url0401 is the Scathis: its gun has a 4000 radius, so a percentage
        -- range buff on it is meaningless at best and absurd at worst. We
        -- already keep experimental artillery BUILDINGS out through
        -- BaseWeapons; the Scathis is the mobile one that slipped through.
        -- Blueprint ids used here must be LOWERCASE or they silently match
        -- nothing. Candidates you may want to add: xnl0403 Jericho (410
        -- radius) and uas0401 Tempest (150).
        Exclude = 'SATELLITE + url0401',

        -- Buildings kept OUT of the cost discount unless the Heavy Artillery
        -- lobby option is on. Matches what that option governs for weapon
        -- stats: T3 artillery and experimental structures. url0401 is the
        -- Scathis, which counts as a building for cost purposes even though it
        -- is mobile. Tactical missile launchers are NOT excluded, matching
        -- BaseWeapons above. Nuke and anti nuke silos are excluded always,
        -- through StrategicSilo, whatever Heavy Artillery is set to.
        CostExcluded = '(STRUCTURE * TECH3 * ARTILLERY) + (STRUCTURE * EXPERIMENTAL) + url0401',

        -- Build power targets.
        Factory  = 'STRUCTURE * FACTORY',
        Engineer = 'MOBILE * ENGINEER - COMMAND',
    },

    -- ---------------------------------------------------------------
    -- Weapon exclusions, split per stat rather than all or nothing.
    -- A weapon being wrong for one stat does not make it wrong for the
    -- others, and treating them as one list is what stopped Overcharge
    -- from ever receiving the ACU range buff.
    -- ---------------------------------------------------------------

    -- Never touched by anything. Death explosions and the teleport weapon
    -- have a radius of 1 and no meaningful stats.
    SkipWeapons = {
        DeathWeapon    = true,
        DeathImpact    = true,
        TeleportWeapon = true,
    },

    -- Excluded from DAMAGE only. OverchargeProjectile sets DamageAmount to
    -- zero on impact and recomputes it from stored energy, so the blueprint
    -- damage and any DamageMod on it are simply thrown away.
    SkipDamage = {
        OverCharge     = true,
        AutoOverCharge = true,
    },

    -- Excluded from RATE OF FIRE only. The overcharge cooldown is a Lua
    -- thread doing WaitSeconds(1 / self.Blueprint.RateOfFire), so it reads
    -- the BLUEPRINT value and ignores anything set on the live weapon.
    -- Changing it would look like a buff and do nothing.
    SkipRateOfFire = {
        OverCharge     = true,
        AutoOverCharge = true,
    },

    -- Interceptors (WeaponCategory 'Defense': every tactical missile defence,
    -- anti-torpedo gun and strategic missile defence) and nuke weapons are
    -- never touched by any weapon stat, on any unit. See IsFrozenWeapon in
    -- apply.lua for why each stat broke interception. That is decided per WEAPON in apply.lua rather
    -- than by unit category: half the navy carries ANTIMISSILE for a point
    -- defence gun, so a unit-level rule took rate of fire away from the main
    -- guns of every battleship and cruiser that has one.

    -- ---------------------------------------------------------------
    -- Card looks. Colours are ARGB hex strings.
    -- The only effect is the glow behind the card. Rarity is read off
    -- how THICK it is and how fast it breathes. Nothing sweeps across
    -- the card and nothing touches the rest of the screen.
    --
    --   glow     border thickness in pixels
    --   pulse    seconds for one breath, 0 means a steady glow
    --   alphaLo  dimmest point of the breath
    --   alphaHi  brightest point of the breath
    -- ---------------------------------------------------------------
    Rarity = {
        COMMON    = { order = 1, label = 'COMMON',    color = 'ff9aa0a6',
                      glow = 2, pulse = 0,   alphaLo = 0.50, alphaHi = 0.50 },
        UNCOMMON  = { order = 2, label = 'UNCOMMON',  color = 'ff44cc55',
                      glow = 3, pulse = 2.4, alphaLo = 0.35, alphaHi = 0.85 },
        RARE      = { order = 3, label = 'RARE',      color = 'ff3399ff',
                      glow = 5, pulse = 1.2, alphaLo = 0.40, alphaHi = 1.00 },
        LEGENDARY = { order = 4, label = 'LEGENDARY', color = 'ffff9a1f',
                      glow = 9, pulse = 0.6, alphaLo = 0.60, alphaHi = 1.00 },
    },

    RarityOrder = { 'COMMON', 'UNCOMMON', 'RARE', 'LEGENDARY' },
}
