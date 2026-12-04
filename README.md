# Dance Dance Rotation

<img width="1280" height="720" alt="logo" src="https://github.com/user-attachments/assets/771a3f9d-f865-4aa8-b2a6-209b107e91cb" />

A RuneScape 3 plugin that turns a PvM rotation into a rhythm game on your own action bars. Squares fall onto the
real slots of your abilities. Press each one as its square lands and turns green, and keep your combo going.

Built on the official RS3 Client Plugin API (Lua). It runs at the **War's Retreat combat dummies** only: it is
for practising a rotation, not for playing one in a real fight.

## How it works

1. Open the plugin from its ribbon icon and pick a chart (a rotation) on the **Charts** tab.
2. The plugin finds every ability and item of that chart on your action bars (all 5) and in your backpack, and
   lists anything that is missing.
3. Press **Start**. Do the setup steps on the checklist (pre-pot, attack the dummy, ...), then use the first
   ability of the rotation: the run starts on its cast.
4. Squares fall onto your slots. Press each ability as its square lands. The slot you need next has a dashed
   border, which helps when bars are stacked.
5. When the run ends, the **Results** tab shows your clear rank, accuracy, best combo and, per ability, how many
   presses were Perfect, Great, Good, Early or missed and how late they were on average.
   
<img width="783" height="754" alt="rs2client_wVs6cw26MJ" src="https://github.com/user-attachments/assets/2cf344d1-bb74-42ee-a5ef-b7f57d25f52e" />

## Scoring

- **Timing is judged on game ticks**, against the cast the game really made. A press is scored on a sliding
  scale from the moment the square turns green: Perfect, Great, Good, Early, or a miss.
- **Combo and multiplier:** every hit adds to your combo; every 5 hits raise the multiplier (up to x4). Missing
  at a combo of 5 or more is a **COMBO BREAKER**.
- **Accuracy** is your points as a share of a perfect run, shown to one decimal place.
- **Clear rank**, DDR style, from accuracy:

  | Rank | Accuracy | Rank | Accuracy |
  | --- | --- | --- | --- |
  | AAA | 99%+ | B+ / B / B- | 75 / 70 / 69% |
  | AA+ / AA / AA- | 95 / 90 / 89% | C+ / C / C- | 65 / 60 / 59% |
  | A+ / A / A- | 85 / 80 / 79% | D+ / D | 55% / below |

  **E** is a run that was not cleared: it ended on too many misses, or was stopped.

## Charts

A few test charts are built in. More can be imported: paste a chart code (`DDR1;...`) on the Charts tab and press
**Import**. Codes are plain text, so they can be shared anywhere. The format is read by
[`src/chart/code.lua`](src/chart/code.lua).

## Settings

On the client's settings page (cog icon). Changes save at once and apply from the next Start.

| Setting | Choices |
| --- | --- |
| Cues | Drop (fall onto the slot) or Shrink (close in on it) |
| Look-ahead | 3, 6 or 9 ticks of warning |
| Colours | Default or colour-blind |
| Effects | Full (rings, sparks, shake) or Minimal (words only) |
| Score next to | Your character or the action bar |
| Items from | Bar first or backpack first |
| Assist tick | On or off: a tick sound as each square lands, like DDR's assist tick |
| Target Cycle key | The key you use to cycle targets |

Sounds: a tick as each square lands (when on), a voice on every Perfect, and one on a combo break. They play
through the game's sound-effects volume.

## Fair play

- **War's Retreat only.** The trainer shows nothing anywhere else, and nothing inside instances.
- **Charts are fixed.** The plugin never reads your adrenaline, buffs, health or the boss to decide what to show.
- **It never acts for you.** It does not click or press anything, and its overlay does not block or change your
  action bar: you play exactly as normal.
- Typing in a chat box cannot start a run or tick off a step: abilities count on their real cast, not the key.

## Install

Requires the [PrettyUI](https://github.com/PrettyRS/prettyui) plugin (BSD-3) to be installed too.

The plugin is in early development and not yet on mod.io. To run it from source on the Beta client, link or copy
`src/` to `C:\ProgramData\Jagex\RuneScape-BETA\dev_plugins\dance-dance-rotation`, then load it from the client
console with `prl dance-dance-rotation`. After adding new sound or image files, restart the client: it only reads
the `resources/` folder at start-up.

## Development

- `src/` is the plugin (`main.lua`, `plugin.json`, `resources/`); keep only shippable files there.
- `dev/` has dev tools (inspector, probe); see [`dev/README.md`](dev/README.md).
- `tests/` has the test suite and a fake game API (`tests/mock_api.lua`).
- API reference: the official [RS3 plugin API docs](https://developer.runescape.com/rs/).

Tests run under Lua 5.1 with a fake game API, so `src/` stays 5.1 and 5.4 compatible:

```bash
lua tests/run.lua
```

Lint with lua-language-server (`--check=. --checklevel=Information`). LuaLS type stubs:
[runescape-api-stubs](https://github.com/FriendlyDevelopment/runescape-api-stubs), cloned next to this repo.
