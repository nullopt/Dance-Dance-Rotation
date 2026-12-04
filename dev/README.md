# Dev tools (not shipped)

Debug tools used while building the trainer on the Beta client. They live outside `src/` so they never
ship; their tests still run with `tests/run.lua`.

| File | Key | What it does |
|---|---|---|
| `inspector.lua` | F12 | Outlines every action-bar and backpack slot and saves a report (`inspector_report`). |
| `probe.lua` | F11 (F10 inside) | Logs key presses with the matched slot, menu selections, server-tick cadence, target pick and location (`probe_report`). F10 opens a smoke-test window. |
| `target.lua` | — | Picks the player's target among same-named NPCs (used by the probe). |
| `devkeys.lua` | — | Wires F11/F12 to the tools above. |

Reports land in PersistentDB (`C:\ProgramData\Jagex\RuneScape-BETA\plugins\PluginData.db`); read one with
`python tools/read-report.py probe_report`.

## Turning them on

1. Copy `dev/*.lua` into `src/dev/` (the plugin root is `src/`, so they load as `dev/...`).
2. In `src/main.lua`, after the other requires, add:

   ```lua
   local DevKeys = require("dev/devkeys")
   DevKeys.Init()
   ```

   and call `DevKeys.Shutdown()` inside `PluginShutdown`.
3. In the client console: `prl dance-dance-rotation`.

Delete `src/dev/` and revert `main.lua` before committing; `src/` holds only shipped files.
