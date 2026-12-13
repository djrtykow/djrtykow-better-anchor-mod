# Changelog

## v0.7.1

* The towed vehicle assist checkbox no longer squeezes its label into a narrow column.
* The status chip now says REELING OUT instead of PAYING OUT.
* In-game name shortened to "Anchor mod" (panel header, fallback window, app list, Controls) so it no longer runs behind other items in menus.

## v0.7

* Works alongside RLS Career Overhaul: the on-foot walking character is never used as a winch vehicle or offered as an anchor.
* First public release, as "djrtykow's better anchor mod" (was "Anchor Winch" during testing).

## v0.2 changes (after the first test)

* **Winch window:** press **Alt+Shift+Q** to open or close it. It's built into the game, so there's no app browser to find. It has the anchor list, Attach, hold-to-reel buttons, cable length and tension bars, and the settings. The HTML UI app is still included if you prefer it.
* **Select, then confirm:** the first press of **Alt+Shift+W** shows the anchors as markers with numbers. The selected one is green and labelled. Choose with **Alt+Shift+Left/Right**, the mouse in the window, or by looking at it. Press **Alt+Shift+W** again to attach. **Alt+Shift+X** cancels.
* **Vehicle hook points:** every other vehicle in range now offers a **front hook** and a **rear hook** to pick from.
* **No more grabbing the road:** aimed objects must be upright surfaces such as poles, rocks or walls. Roads, terrain and flat ground are ignored.
* **Visible cable:** a thicker orange cable with a ball at each end, drawn at render time.
* **Logging:** attach, cable length and tension every 2 s, and the tow-assist gear change are now written to `beamng.log` under `anchorWinch`.

## v0.3 changes (after the second test)

* **The towed vehicle brakes itself.** While the cable is taut, its brakes stay off so it can be pulled. When the cable goes slack, it closes in on the lead vehicle, or the lead stops, it brakes in proportion to how fast it's closing. It also holds still when both vehicles are stopped. If the hooks get within 2 m of each other while closing, it brakes fully.
* **Visuals:**
  * The cable is steel grey and shifts to amber and then red as the load nears the pull limit.
  * Trees get an orange strap wrapped round the trunk, vehicles a red shackle, and objects a strap loop. The winch end has a fairlead block.
  * Anchor markers are rings facing you, numbered. The selected one is green and pulses, with its name and distance shown.
* **Window clean-up:** coloured status (taut / slack / heavy load / stalled), coloured length and tension bars, large REEL IN, PAY OUT, ATTACH and DETACH buttons, and Settings and Keys in collapsible sections.

## v0.4: simpler controls (one key + mouse)

Only three key bindings are left. They're all under Gameplay in Controls, so you can rebind them:

| Key | Action |
|---|---|
| **Alt+Shift+W** | Opens or closes the winch window. While it's open, the anchors in range are shown as numbered markers |
| **Alt+Shift+Up** (hold) | Reel in |
| **Alt+Shift+Down** (hold) | Reel out |

Everything else happens with the mouse in the window. Click an anchor in the list (or just look at it), click **ATTACH**, use the **REEL IN** and **REEL OUT** buttons (hold) or **Keep reeling in**, and click **DETACH**. Closing the window doesn't detach the cable. The prev/next, cancel and separate window keys from v0.2/v0.3 have been removed, so the bindings in the earlier sections no longer apply.

## v0.5: choose where the cable leaves your vehicle

* At the top of the winch window, **WINCH FROM** lists your vehicle's attach points: **Front**, **Rear**, and any couplers it has, such as the **Tow hitch**, pintle, gooseneck or fifth wheel. Click one to use it. While the window is open, the chosen point is marked on your vehicle with a green ring and a "Winch from: ..." label.
* The pull now comes from that point itself. Before, it was spread over the whole front or rear quarter of the vehicle, so it felt like it came from the middle. It now acts on the hook node plus its neighbours within about 0.8 m (at least 10 nodes), so towing from the hitch really pulls from the hitch.
* Other vehicles offer the same points as anchors, including a trailer's tongue.

## v0.5.1: fix for the towed vehicle's brakes

The towed vehicle now brakes only when the cable is clearly slack. As soon as the lead vehicle puts any load on the cable, it releases instantly. In v0.5 the brakes held on until about 7 kN of pull, and a short cable (under 2 m) also set off the "too close" safety brake, so the lead vehicle just spun its wheels.

## v0.6: new look for the cable and the panel

* **Cable:** drawn as galvanized steel wire rope, like the photos you sent. Up close you can see the twisted strands. The ends have a thimble eye with a crimped ferrule, and a yellow-zinc slip hook with a latch. On trees and objects the rope wraps round as a choker loop with the hook on it. The rope stays silver and only turns amber above 80% of the pull limit.
* **New panel (HTML overlay):** a dark card with a gold accent that you can drag anywhere (it remembers where you put it). It has a status chip (READY / CHOOSE / TAUT / SLACK / HEAVY / STALLED / REELING), WINCH FROM buttons, a list of anchors with icons and distances, and an ATTACH button. Once attached it shows a drum gauge, CABLE OUT / GAP / LOAD readouts, a load bar, hold-to-use REEL IN and REEL OUT buttons, KEEP REELING and DETACH. Settings are in a fold-out section.
* The layout ideas (status chip, readouts, big buttons, key hints at the bottom) came from looking at Yank Em. The code and graphics are all new.
* **Restart the game fully** after installing. The overlay loads when the game UI starts up. If the overlay doesn't show, the old ImGui window opens on its own after about 2 seconds, so you always have a panel.
* The key is still **Alt+Shift+W**.

## v0.6.1: red and black theme

* **PAY OUT is now REEL OUT** everywhere: the panel, the fallback window and the Controls list.
* Everything is now red and black:
  * **Panel:** black with red accents, plus red status chips (TAUT is red, HEAVY bright red, STALLED white with red text, SLACK dark with a red dashed edge), and red, white and grey icons.
  * **Fallback window and old app:** same colours, covering the title bar, sliders, headers and bars.
  * **In-game markers:** anchors are dark red rings, the selected one and the "Winch from" ring are bright red, with black label backgrounds.
* The cable and hooks still look like the galvanized wire rope and zinc hooks from your photos.

## v0.6.2: fix for the lead vehicle being held to about 10 mph

That was the mod, not the game. Each vehicle sees where the other end of the cable is a couple of frames late. When both are moving, the lead vehicle saw the cable as a few cm longer than it really was, and the towed one saw it as shorter. So the lead felt a strong drag that the towed vehicle never felt, and it grew with speed (your log showed about 10 kN at 9 mph). Now the two vehicles share their readings through the game engine and use the average, so both ends pull equally. Towing should only feel as heavy as the towed vehicle actually is. The log line now also shows both sides' stretch and the speed.

## v0.6.3: steadier towing at speed, tow speed limit, centred rear point

* **Towed vehicle steering at speed:** the assist now steers more gently and uses less maximum lock as speed rises, and it counter-steers against fishtailing. Before, it could go to full lock at 45 mph (your log showed exactly that just before it lost control).
* **Tow speed limit:** when you tow another vehicle, your vehicle's top speed is capped using the game's own speed limiter. The default is 30 mph (a guess), and you can change it under Settings with the "Tow speed limit" slider. Below 5 it's off. Hooking to trees or objects doesn't limit you, and the limit lifts as soon as you detach.
* **Front/Rear points are now centred:** the point used to be the node furthest forward or back, which on some vehicles is a light or bumper corner off to one side. It now prefers the vehicle's centreline. If your vehicle has a hitch, the **Tow hitch** option uses the actual hitch.
