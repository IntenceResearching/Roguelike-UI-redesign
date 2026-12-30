-- The bridge: the only file to touch when wiring this redesign to Roguelike
-- Mode. `Read(sync)` is called once a second with the UI `Sync` table (the
-- table the sim publishes) and must return a payload or false.
--
-- Payload shape (docs/INTEGRATION.md has the full description):
--   {
--     stats = { land_health = 0.35, drops_dropsize = 3, ... },  -- cell id -> value
--     picks = 7,
--     offerSerial = 12,                 -- bump when a NEW offer arrives
--     offer = { { title = {...}, category = 'land', rarity = 'rare',
--                 lines = { { text = {...}, tone = 'good' } } }, ... },
--   }
--
-- Where to look in the roguelike mod (it is a sim mod, so its UI half has the
-- numbers): inside the folder FAF put in
--   ...\my games\Gas Powered Games\Supreme Commander Forged Alliance\mods\<uid>\
-- open its UI files and grep for `Sync`, `SimCallback`, `OnSync` or the name of
-- its stats window. Whatever table it hands its own panel is exactly what
-- belongs here. Example for a mod that publishes Sync.RogueModeStats:
--
--   function Read(sync)
--       if type(sync) ~= 'table' or type(sync.RogueModeStats) ~= 'table' then return false end
--       local raw = sync.RogueModeStats
--       return {
--           stats = raw.buffs,          -- keys must match lua/catalog.lua ids
--           picks = raw.picks,
--           offerSerial = raw.offerId,
--           offer = raw.offer,
--       }
--   end
--
-- Returning false is safe and means "no data": the panel then falls back to
-- the discovery path and finally to the badged demo feed.

function Read(sync)
    return false
end
