================================================================
ROGUELIKE MODE - EDITING THE BUFF LISTS
================================================================

Everything in this data folder is plain text. Open it in Notepad,
change it, save it, restart the match. No other file needs touching.

Files:
    config.lua            rarity weights, timings, kill thresholds,
                          categories, colours
    buffs_common.lua      the Common pool
    buffs_uncommon.lua    the Uncommon pool
    buffs_rare.lua        the Rare pool
    buffs_legendary.lua   the Legendary pool
    spawn_units.lua       which unit each spawn card hands over

The four buff files all have the same shape:

    BUFFS = {
        { ...one card... },
        { ...another card... },
    }

Add a card by copying an existing one and changing the values.
Delete a card by deleting its whole { ... } block including the
trailing comma. Nothing else needs updating: the mod counts what
it finds when the match starts.


----------------------------------------------------------------
CARD FIELDS
----------------------------------------------------------------

id          REQUIRED. Any unique text. Never reuse an id between
            two cards, even across different rarity files.

name        REQUIRED. The title shown on the card.

desc        The flavour line under the title. Keep it short, it
            wraps at about 34 characters and is cut off after 3
            lines. The real numbers are generated automatically
            underneath, you do not need to write them in here.

weight      How likely this card is compared to others of the
            SAME rarity. Default 10 if you leave it out. A card
            at 20 is twice as likely as a card at 10. A card at 0
            never appears.

max         How many times a player may take this card in one
            game. 0 or missing means unlimited.

minMinutes  Not offered before this many minutes of game time.
            0 or missing means it can appear from the start.

maxMinutes  Not offered after this many minutes of game time.
            0 or missing means no limit.

effects     REQUIRED. A list of one or more effects, below.


----------------------------------------------------------------
EFFECT TYPES
----------------------------------------------------------------

1. A PERCENTAGE STAT

    { domain = 'LAND', stat = 'DAMAGE', pct = 10 }

   domain is one of:
       LAND    every mobile land unit, including SACUs and hover
       AIR     every air unit
       NAVY    every naval unit
       BASE    structures
       ACU     your commander only

   The "Roguelike: Navy Buffs" lobby option can suppress cards
   that touch NAVY and nothing else, for maps with no water. A
   card counts as navy-only when EVERY domain it names is NAVY,
   so the doctrines, which name land, air and navy together, are
   never affected. With the shipped lists that option removes 16
   cards out of 98 and leaves 82.

   stat is one of:
       HEALTH      maximum hitpoints
       DAMAGE      weapon damage
       SPEED       movement speed  (never valid on AIR or BASE)
       RANGE       weapon range
       ROF         rate of fire
       AOE         splash radius   (uses `add`, see below)
       BUILDPOWER  only meaningful on ACU, see below for the rest

   AOE IS THE ONE EXCEPTION to the percentage rule. FA stores
   splash as DamageRadiusMod, a flat number added to a weapon's
   blueprint radius, so AOE cards use `add` with an absolute
   radius instead of `pct`:

       { domain = 'LAND', stat = 'AOE', add = 0.5 }

   Ladder: uncommon 0.5, rare 0.8, legendary 1.3. There is no
   Common tier. For scale, 343 weapons in the game have splash
   and the median radius is 2.0, so +0.5 is about a quarter more
   on a typical weapon, and radius scales area quadratically.

   AOE applies to EVERY weapon, including ones with no splash at
   all, so a Brick gains a blast radius the same way a mobile
   artillery piece does. Set AoeOnlyExistingSplash in config.lua
   to restrict it to weapons that already splash.

   Splash invented on a weapon that had none deliberately does
   NOT damage its owner's own units. All 244 mobile weapons in
   the game with no splash leave DamageFriendly unset and FA
   defaults that to true, so without the override a blob of
   Bricks would shred itself the moment AOE was picked up.
   Weapons that already splash keep their blueprint behaviour,
   because artillery friendly fire is deliberate. Flip
   AoeNewSplashHurtsAllies if you disagree.

   pct is whole percentage points. 10 means +10%.

   RANGE stops at what an arcing gun can physically reach. A shell
   leaves the muzzle at the weapon's MuzzleVelocity and falls at
   4.9, so it can only land so far: worked out from the gun's real
   muzzle height and highest pitch, on level ground. The Fatboy's
   main guns fire at 25, which reaches about 130 against a base
   range of 100, so they stop growing at about +30 percent; T3
   mobile artillery at about +31, the UEF battleship at about +8.
   Firing down from a hill reaches further than the cap, uphill
   less. Only turreted arcing guns on ground and naval units are
   capped; flat firing guns, beams, missiles and aircraft weapons
   are not. See hook/lua/sim/weapon.lua.

   Note on BASE: HEALTH covers every building you own. The weapon
   stats (DAMAGE, RANGE, ROF, AOE) apply to the set in
   Categories.BaseWeapons in config.lua, which is every tech level
   of building EXCEPT T3 artillery. T3 point defence, T3 SAMs,
   HARMS and tactical missile launchers are all included; Duke,
   Emissary, Disruptor and Hovatham are not.

   Nuke silos and strategic missile defence take HEALTH and nothing
   else, whatever any lobby option says (Categories.StrategicSilo).
   Nuke and anti nuke weapons on any other unit, such as the
   missile submarines or the UEF commander's Billy, are never
   touched by a weapon stat either. Their missiles always fly
   exactly as the base game designed them.

   Tactical missile defence, anti-torpedo guns and strategic
   missile defence are never touched by a weapon stat: no damage,
   splash, range or rate of fire, buff or nerf, on any unit. The
   buildings still take health. Interceptors do 1 to 3 damage a
   shot against missiles with 1 to 3 HP and rely on a direct hit,
   so a damage nerf or any splash at all stopped them killing
   missiles. No card ever changes the HP of a projectile.


2. BUILD POWER FOR EVERYTHING YOU OWN

    { stat = 'BUILDPOWER', target = 'ALL', pct = 12 }

   One pool for everything with a build rate: factories, engineers,
   and extractors, radar and shields that upgrade themselves. The
   commander takes it too, added to its own build power cards
   ({ domain = 'ACU', stat = 'BUILDPOWER', pct = 20 }), so a +12
   pool card and a +20 commander card give the commander +32.


3. INSTANT MASS

    { special = 'MASS', amount = 1500 }

   Paid straight into your bank. Anything past your storage
   capacity is lost, exactly like reclaiming into a full bank.


4. MASS OR ENERGY PRODUCTION

    { domain = 'ENERGY', stat = 'PRODUCTION', pct = 8, pctMax = 10 }

   A percentage on everything you own that produces that resource.

   pctMax makes the number ROLL: the card is worth a whole number
   from pct to pctMax, rolled each time it is offered. Leave it out
   for a fixed number. One roll per card. Classes and lobby options
   scale the rolled number like any other card.


5. PERMANENT MASS INCOME

    { special = 'INCOME', amount = 8 }

   Mass per second, forever, paid once a second.


6. VETERANCY ON SPAWN

    { special = 'VET', domain = 'LAND', amount = 1 }

   Units of that domain BUILT FROM NOW ON are born with this many
   veterancy levels. It does not retroactively promote the army
   you already have. Capped by MaxVetLevels in config.lua.


7. FREE UNITS

    { special = 'SPAWN', domain = 'LAND', count = 5 }

   count is the BASE count. The number actually spawned is
   count x the tier multiplier in config.lua, so a count of 5
   reads 15 at T1, 5 at T2 and 3 at T3 with the shipped settings.
   Tier is picked by game time, also in config.lua.

   WHICH unit you get is fixed, never random, and is set in
   data/spawn_units.lua per faction, domain and tech. The card
   names it before you take it, for example:

        15 x Mantis  (T1)

   Units appear in a ring around your ACU, or your newest factory
   if the ACU is gone. Air spawns above you.

   In the "Loot trucks only" source mode a Common truck set spawns
   alongside the rolled one, eight trucks per wave instead of
   four, because trucks are then the only source of upgrades in
   the game. See LootCommonEscort in config.lua.

   Only LAND spawn cards ship enabled. The naval and air ones are
   commented out in the buff lists: a naval unit is worth several
   times a land unit of the same tech, and a free air wing arrives
   already in position and can act immediately. Both made those
   cards far stronger than a land card of the same rarity.
   Uncomment them if you want them back. Naval and air STAT cards
   are unaffected and still appear normally.


----------------------------------------------------------------
THE NUMBER LADDER
----------------------------------------------------------------

The shipped cards follow this ladder. You do not have to, but
staying near it keeps the rarities feeling distinct.

                          Common  Uncommon  Rare  Legendary
    Health (mobile)            8       15      25      40
    Health (structure)         5       10      17      27
    Damage (land/navy/ACU)     8       15      25      40
    Damage (air/structure)     8/7     12      20      32
    Speed                      5       10      17      27
    Rate of fire (land/ACU)    8       15      25      40
    Rate of fire (air/base)    8       12      20      32
    Rate of fire (navy)        7       12      20      32
    Build power (factory)      8       12      20      32
    Build power (engineer)     -        -      20      32
    Build power (ACU)          8       15      25      40
    Range (land/air/base)      5        8      13      21
    Range (navy)               4        7      12      19
    Range (ACU)                4        8      13      21

    Mass production            -        6      11      17
    Energy production          -     8-10   14-17   22-25
    One-time mass           1500     3000    6000   12000
    Income per second          -        -      10       -
    Spawn base count           -        5       8      12
    Veterancy                  -        -      +1      +2

Legendary cards and legendary loot trucks never appear in the
first LegendaryMinMinutes of a match (5 by default, config.lua),
in every source mode.

Rare is 5/3 of the Uncommon number and Legendary is 8/3 of it,
so an Uncommon 15 reads 25 at Rare and 40 at Legendary. Common
and Uncommon are hand tuned per domain, which is why air and
naval damage do not match land.

Rare and Legendary have NO single stat cards. Every one of them
is either one stat across land, air and navy with a penalty on
one of the three, or several stats on one domain at Uncommon
numbers.

Range is on purpose the stingiest line on the board. It is the
strongest stat in the game per percentage point, and structure
range is stingier still because a static defence that outranges
what shoots at it never loses a trade.

The Buff Power lobby option multiplies every one of these numbers
before it is applied, so Chaos at 2.5x turns a Legendary +50%
health into +125%.


----------------------------------------------------------------
SCOPE CONVENTIONS USED BY THE SHIPPED CARDS
----------------------------------------------------------------

    Common      one stat, one domain
    Uncommon    one stat, one domain, double the number
    Rare        one stat across all three mobile domains, POSITIVE
                on two of them and NEGATIVE on the third at half
                strength, or two stats in one domain at Uncommon
                numbers
    Legendary   the same two-up-one-down split at the Legendary
                number, or a full kit on one domain

A negative pct is perfectly legal in an effect, for example
    { domain = 'NAVY', stat = 'DAMAGE', pct = -13 }
Every negative, written here or rolled by a trade, is shown and
applied 20 percent smaller than its number, rounded to a whole
percent (NerfCutPct in config.lua). Stacked penalties are floored by MinMult in config.lua, which
ships at 0.25, so no stat can ever fall past -75%.

Structures and the ACU never ride along on an "all domains"
card. They always need a card of their own. That is what stops a
single Rare pick from buffing an entire empire at once.

Air never receives a speed buff anywhere in the mod. The stat
panel shows the row as "n/a" so it is clear that is deliberate
rather than a gap.


----------------------------------------------------------------
IF SOMETHING GOES WRONG
----------------------------------------------------------------

A syntax error in one of these files means that whole rarity
fails to load. The game will not crash: the log will say

    Roguelike Mode: failed to load buffs_rare.lua, that rarity
    will be empty

and offers will just be drawn from the pools that did load. The
usual causes are a missing comma between two cards, a missing
closing brace, or a quote that was never closed.
