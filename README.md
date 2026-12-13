# djrtykow's better anchor mod (BeamNG.drive)

A pretty decent anchor mod, similar to something like SnowRunner, usable in BeamNG. Compatible with most mods, including Career Overhaul.

A winch for any vehicle. Hook it to trees, rocks, poles, buildings or other vehicles, then reel in and out from an on-screen panel. The cable never breaks. If the load gets too high, the drum brake slips instead.

Tested on BeamNG.drive 0.39 (Windows), in Freeroam and alongside the RLS Career Overhaul.

## Features

* **Anchor to almost anything:**
  * Trees within range are found automatically.
  * Rocks, poles and walls work when you aim the camera at them.
  * Other vehicles work at their front, rear or tow hitch, pintle, gooseneck or fifth wheel.
* **Choose where the cable leaves your vehicle** (WINCH FROM): Front, Rear or Tow hitch.
* **Towed vehicle assist:** a vehicle you winch to goes into neutral, steers to follow you and brakes if it's about to run into you. Its gear, shifter mode and AI are restored when you detach.
* **Tow speed limit:** while you tow a vehicle, your top speed is capped using the game's own limiter. The default is 30 mph, and you can change it or turn it off.
* **Wire rope visuals:** galvanized steel rope with visible strands, thimble eyes, crimped ferrules and a zinc slip hook with a latch. On trees and objects the rope wraps round as a loop.
* **Red and black overlay panel:** drag it anywhere. It has a status chip, an anchor list with distances, a drum gauge, readouts for cable out, gap and load, and settings. An ImGui window takes over if the overlay can't load.

![The Anchor mod panel: picking an anchor (left) and hooked up, reeling in (right)](docs/panel.png)

*The panel while picking an anchor (left) and while hooked up and reeling in (right). These show the mod's own panel code filled with sample values.*

In game, the mod shows up under the short name **Anchor mod** (panel, window, app list and Controls).

## Install

1. Download `djrtykow_better_anchor_mod.zip` from [Releases](../../releases), or build it yourself (see below).
2. Put it in your mods folder **without unzipping it**: `%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods\`.
3. Fully restart the game, then check that it is enabled in Mods > Manage.

**Upgrading from a test build?** Delete any old `anchor_winch.zip` from your mods folder first. Both builds use the same internal names, so having both installed will clash.

## Controls

| Key (default) | Action |
|---|---|
| Alt+Shift+W | Open or close the winch panel. While it's open, anchors in range are marked in the world |
| Alt+Shift+Up (hold) | Reel in |
| Alt+Shift+Down (hold) | Reel out |

Everything else is done with the mouse in the panel:

1. Pick WINCH FROM.
2. Click an anchor, or look at it.
3. Click ATTACH.
4. Hold REEL IN or REEL OUT, or use KEEP REELING.
5. Click DETACH when you're done.

You can rebind the keys in Options > Controls under **Gameplay** (search "Anchor mod").

## Settings (in the panel)

| Setting | Default | Range |
|---|---|---|
| Pull force | 40 kN | 5 to 150 kN |
| Line speed | 0.5 m/s | 0.1 to 1.5 m/s |
| Tow speed limit | 30 mph | off, or 5 to 70 mph |
| Towed vehicle assist | on | on / off |

Other values are fixed: 40 m of cable, 30 m attach range, and the drum brake slips at 1.5x the pull force.

## Compatibility

* **RLS Career Overhaul:**
  * Works alongside it. No files, extension names or key bindings overlap.
  * Its own winch ("Project Yankem") uses Alt+W. Don't hook both winches to the same vehicles at once.
  * The on-foot walking character is ignored, so get in a vehicle to use the winch.
* **Other mods:** all files use the internal name `anchorWinch`, so it doesn't replace any game or mod files.

## Build from source

```
./build.sh          # Linux / macOS / Git Bash
.\build.ps1         # Windows PowerShell
```

Both create `dist/djrtykow_better_anchor_mod.zip`.

## How it works

| File | Purpose |
|---|---|
| `lua/ge/extensions/anchorWinch.lua` | Game-engine side: anchor search, cable state (reel, drum brake), drawing, panel state, ImGui fallback |
| `lua/vehicle/extensions/anchorWinchVeh.lua` | Vehicle side: applies cable tension every physics step, attach points, towed vehicle assist, tow speed limit |
| `ui/modModules/anchorWinch/` | The overlay panel (HTML, CSS and JS) |
| `lua/ge/extensions/core/input/actions/anchorWinch.json` and `settings/inputmaps/keyboard_anchorWinch.json` | Key actions and default bindings |
| `scripts/anchor_winch/modScript.lua` | Loads the extension on startup |

The cable is a one-way spring, with tension only and no push. Each vehicle applies it at physics rate, around its hook node. The two vehicles share their view of the cable stretch so that both ends pull equally.

## Troubleshooting

* **The panel doesn't show:** make sure you fully restarted the game after installing. If the overlay can't load, a built-in window opens instead after about 2 seconds.
* **Something misbehaves:** check `beamng.log` in `%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\` for lines containing `anchorWinch`. Include them when you open an issue.

## Credits and notes

* Made by djrtykow.
* The cable look is based on real galvanized wire rope with zinc slip hooks. The panel layout took some ideas from the RLS Career Overhaul's winch UI. All code and graphics in this mod are original.
* This is a fan-made mod and isn't affiliated with or endorsed by BeamNG GmbH.

## License

MIT, © djrtykow. See [LICENSE](LICENSE).
