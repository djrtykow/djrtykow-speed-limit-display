# Speed Limit Display (BeamNG.drive)

A small on-screen speed limit sign for the road you're on, with your live speed beside it, laid out like Google Maps. The sign shows the **same limit the police AI check your speed against**, so you can see what's actually enforced. Made with RLS Career Overhaul in mind, and it works on any map with a road network.

Tested on BeamNG.drive 0.40 (Windows) with RLS Career Overhaul 2.8.1 on Cabbage Creek.

![mph and km/h panels in white, yellow and red speed states](docs/panel_states.png)

## Features

* **The enforced limit:** reads the road tracker that BeamNG's traffic and police systems use, so the sign matches what the police see.
* **Looks like a real sign:** a US-style "SPEED LIMIT" sign in mph, or a European round red-ring sign in km/h. It switches with your game's unit setting.
* **Live speed:** your current speed in a round bubble to the right of the sign, on a black backing the same size and shape as the sign (rectangle for mph, circle for km/h). It uses the same units.
* **Clean numbers:** limits are rounded to the nearest 5 (31 shows as 30, 37 as 35).
* **Limit change glow:** two soft amber glows when the limit changes. A new limit has to hold for 0.6 s first, so it doesn't flicker at junctions.
* **Speed colours** (on the speed bubble; the limit sign stays white):
  * White: at or under the limit.
  * Yellow: getting close to the speed at which RLS police flag you.
  * Red with white lettering: over that speed.
* **No menus needed:** press a key to show or hide it, then drag it anywhere and resize it from its corner.

## Install

1. Download `speed_limit_display.zip` from [Releases](../../releases), or build it yourself (see below).
2. Put it in your mods folder **without unzipping it**: `%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\mods\`.
3. Fully restart the game, then check that it is enabled in Mods > Manage.

## Controls

| Key (default) | Action |
|---|---|
| Alt+Shift+L | Show or hide the panel (remembered between sessions) |

You can rebind the key in Options > Controls under **Gameplay**. Search for "Speed Limit Display".

Prefer the UI Apps menu? The mod also adds a **Speed Limit Display** app (under Vehicle info). It shows the limit only, without the speed bubble, colours or glow.

## How the limit and colours work

* **The limit:** BeamNG stores a speed limit on each road link. The map author sets it on some roads. On the rest, the game estimates it from the road's width, type and whether it's one-way. The police compare your speed against that value, and the sign shows it rounded to the nearest 5.
* **When the speed bubble turns red:** at the speed RLS Career Overhaul logs a speeding offence. That's the highest of these three:
  * the limit + 10 mph
  * the limit × 1.2
  * about 37 mph
* **When it turns yellow:** it fades from white to yellow between the limit and that speed.
* **Red turning off:** it drops back to yellow once you're about 2 mph under that speed.
* **Speed cameras:** these are a separate system with their own limit per camera, and the sign doesn't show them.

## Compatibility

* **RLS Career Overhaul:** works alongside it and doesn't change any of its files. Uses Alt+Shift+L, which neither RLS nor the base game binds.
* **Other mods:** all files use the internal name `speedLimitDisplay`, so it doesn't replace any game or mod files.
* **Maps:** works on any map with an AI road network. On roads without a network (off-road, some parking lots) the sign greys out and shows "--".

## Build from source

```
./build.sh          # Linux / macOS / Git Bash
.\build.ps1         # Windows PowerShell
```

Both create `dist/speed_limit_display.zip`.

## How it works

| File | Purpose |
|---|---|
| `lua/ge/extensions/speedLimitDisplay.lua` | Reads the current road's limit and your speed, decides the bubble colour and the glow, and draws the panel (ImGui) |
| `ui/modules/apps/SpeedLimitDisplay/` | Optional HTML UI app |
| `lua/ge/extensions/core/input/actions/speedLimitDisplay.json` and `settings/inputmaps/keyboard_speedLimitDisplay.json` | Key action and default binding |
| `scripts/speed_limit_display/modScript.lua` | Loads the extension on startup |

The limit comes from the player vehicle's traffic tracking object when the traffic system has one (the same object the police offence check reads). Otherwise it uses the same `map.findBestRoad` lookup that the tracker does.

## Troubleshooting

* **The sign doesn't show:** press Alt+Shift+L, since it may be hidden. Make sure you fully restarted the game after installing.
* **Something misbehaves:** check `beamng.log` in `%LOCALAPPDATA%\BeamNG\BeamNG.drive\current\` for lines containing `speedLimitDisplay`. Include them when you open an issue.

## Credits and notes

* Made by djrtykow.
* This is a fan-made mod and isn't affiliated with or endorsed by BeamNG GmbH or the RLS Career Overhaul team.

## License

MIT, © djrtykow. See [LICENSE](LICENSE).
