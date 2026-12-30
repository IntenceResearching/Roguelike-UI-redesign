name = "Roguelike UI Redesign"
uid = "roguelike_ui_redesign_10"
version = 10
author = "MacJoystick"
copyright = "MIT License. Copyright (c) 2026 MacJoystick (https://github.com/IntenceResearching). Hooked FAF/Gas Powered Games files retain their original copyrights."
url = "https://github.com/IntenceResearching/Roguelike-UI-redesign"
github = "https://github.com/IntenceResearching/Roguelike-UI-redesign"
description = "Draws the Roguelike Mode stats as a horizontal sheet: one icon per stat with the value under it and the full description on hover, plus the card offers in the same style.\n"
    .. "Enable it as a UI mod together with Roguelike Mode. Click the gear in the panel header to pick the layout, the dock edge, when the panel hides; drag the header to move it.\n"
    .. "UI mod only (ui_only = true): no sim files are hooked, no sim state is written; the only sim-facing calls are Roguelike Mode's own RLX_Pick and RLX_Reroll, sent from the UI.\n"
    .. "Requires Roguelike Mode (roguelike-mode-v32). Without it the mod stays dormant: nothing is drawn, no tab appears, no numbers are invented.\n"
    .. "AI disclosure: analysis, implementation, icons, documentation and tests were produced with substantial AI assistance; MacJoystick defines the design and provides in-game testing.\n"
    .. "Hides with the stock game UI and during a cutscene; card offers wait until the cutscene ends. A small arrow tab on the screen edge tucks the whole panel away and brings it back.\n"
    .. "Replaces Roguelike Mode's own stat panel and card window (its modules are taken over in memory, no file of it is edited); the gear menu can hand the original panel back, where AutoPick and Reset Picks live.\n"
    .. "Data: read from Roguelike Mode's own Sync.RLX, so the numbers match its panel; picks and rerolls go back through its own RLX_Pick / RLX_Reroll callbacks.\n"
    .. "License: MIT, see LICENSE. Compatibility: FAF 3841, single player tested first; multiplayer is not established.\n"
    .. "Bug reports (logs are welcome) in discord to power526."
selectable = true
enabled = true
exclusive = false
ui_only = true
requires = {}
conflicts = {}
