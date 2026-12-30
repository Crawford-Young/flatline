# Flatline

A 3D over-the-shoulder cell shooter. You are a white blood cell defending a dying lung from bacteria: keep the tissue alive, or the blood runs out of oxygen.

The player is modelled and animated; the lung and the bacteria are still greybox shapes. Built with Godot 4.7 (Forward+) and GDScript, tested with GUT.

## Play

**Without the source:** every CI run uploads a `flatline-windows` artifact, kept for 90 days. Unzip it, keep `Flatline.exe` and `Flatline.pck` together and run the `.exe`. It is unsigned, so Windows may warn before the first start. The build is a desktop one because a web export cannot use the Forward+ renderer.

**From the source:** install [just](https://github.com/casey/just) and Godot 4.7.1, then `just run`. The `Justfile` finds the WinGet install on Windows and `godot` on PATH elsewhere; set `GODOT` to override.

| Input | Action |
|---|---|
| Mouse | Look |
| W / S | Swim forward / back along the look direction, up and down included |
| A / D | Swim left / right |
| Space / Ctrl | Swim up / down |
| Left Shift | Dash along the swim direction, or straight ahead when still |
| Left mouse | Fire; hold to keep firing |
| R | Reload (an empty magazine reloads by itself); after the run has ended, restart |
| L | In `just ride`, `just look` and the Windows build: step through today's look, A, B and C |
| 1 / 2 / 3, or a click | In the same three, before each run: pick the rules to play; Enter plays the last ones again |
| H | Hide the tips of the first run |
| Esc | Release the cursor; click to capture it again |

## The Leukocyte Knight

You play a white blood cell in ivory armour with a blaster for a right forearm. The blaster points where you aim, straight up and down included, and the head and chest turn part of the way with it. The legs and the free arm swim the way you move: a clip for each of the six directions, mixed on the diagonals, faster with speed, with a hard kick for the dash and a slow drift at rest.

## The run

- **Tissue.** 12 red domes sit on the chamber wall, 150 health each. Eaten tissue turns pale, and dead tissue goes grey and flat. Your shots pass through it.
- **Oxygen.** It holds while at least two thirds of the tissue lives, and falls faster the more tissue is lost.
- **The dying lung.** At 75, 50, 25 and 10 oxygen the chamber turns a step darker and greyer, and your sight fails with it: the edges of the view dim and lose their colour. The pillars and blobs get a faint light outline, so you can still see what you would swim into. Bacteria, tissue, the crosshair and the HUD stay readable, and you swim and shoot as before.
- **Waves.** The first starts after 2 s with 5 bacteria, one every 0.8 s. Each later wave adds 2 and starts 4 s after the one before is dead.
- **Bacteria.** Each goes for the nearest living tissue, or for you if you are within 8 m or no tissue is left. In reach it swells and turns amber for 0.45 s, then bites if its target is still in reach. Dash away and it misses. It swims round a pillar in its way. A shot breaks the wind-up and knocks it back; five shots kill it.
- **Rules to compare.** `just ride`, `just look` and the Windows build ask before each run which rules to play and keep the answer on screen. *Today's rules* are the ones above. With *Healing*, killing every bacterium brings the 2 worst-hurt tissue units back to full health, dead ones first, and the next wave comes 4 s later, or 75 s after the last one began if some bacteria are left. While more than two thirds of the tissue lives again, lost oxygen climbs back. *Healing, and bites shown* adds a yellow ring round each unit being bitten, or an arrow toward one out of view. `just run` plays today's without asking.
- **The end.** The run ends when you die or the oxygen runs out. Your score is the time survived. The end screen says what killed the run and one thing to try next time.
- **The first run** also explains itself while you play: what you are, then swimming, and shooting, dashing and reloading when each is first of use (shooting and dashing in any case after the first bite), and at the first bite where the tissue is being eaten and why that ends a run. A tip goes when you have done it, or after 4 to 10 s; what you did unasked is not explained. H hides them all. They don't come back in later runs: delete `opening_seen` from the game's user folder to see them again.

## Feel numbers

These are the main values the game ships with. Each lives as a constant or default in the script named.

| Player | Value | Script |
|---|---|---|
| Top swim speed | 7 m/s | `swim_motion` |
| Acceleration / braking | 26 / 12 m/s² | `swim_motion` |
| Loss of speed above the top speed | 20 m/s² | `swim_motion` |
| Dash | 18 m/s for 0.22 s; exit speed carries on | `dash` |
| Shortest time between dash starts | 0.3 s | `dash` |
| Dash charges | 3, one back every 2.5 s | `stamina` |
| Your health | 100 | `player` |
| Mouse look | 0.0025 rad per pixel | `player` |

| Weapon | Value | Script |
|---|---|---|
| Fire rate / damage | 5 per second / 12 | `weapon` |
| Shot speed / range | 90 m/s / 120 m | `weapon`, `projectile` |
| Magazine / reload | 20 rounds / 1.5 s | `weapon` |
| View kick per shot (looks only) | 1.8°, at most 6°, recovers at 10 /s | `camera_rig` |
| Arm kick per shot (looks only) | 0.12 m, recovers at 10 /s | `player_model` |

| Camera | Value | Script |
|---|---|---|
| Place | 0.55 m to the right of the head, 2.6 m behind | `camera_rig` |
| Follow lag | 0.09 s time constant, at most 0.7 m behind | `camera_follow` |
| Field of view at rest / swimming / dashing | 75° / 79° / 87°, eased at 6 /s | `motion_feel` |
| Camera roll when strafing | 2°, eased at 8 /s | `motion_feel` |
| Body bank into the motion | 12°, eased at 8 /s | `motion_feel` |

| Body (looks only) | Value | Script |
|---|---|---|
| Swim kicks | 1 per second, 1.5 at top speed; a change of direction eases at 8 /s | `swim_blend` |
| Into / out of the dash kick | 20 /s / 8 /s | `swim_blend` |
| Part of the view's pitch the chest / head turns | 0.25 / 0.6 | `knight` |

| Bacterium | Value | Script |
|---|---|---|
| Speed / acceleration | 3.5 m/s / 9 m/s² | `bacterium` |
| Health / bite damage | 60 / 10 | `bacterium` |
| Reach, wind-up, recovery | 1.5 m, 0.45 s, 0.9 s | `bacterium` |
| Stops short of its target / keeps apart from others | 1.1 m / 1.2 m | `bacterium` |
| Knockback / stagger when shot | 4 m/s / 0.2 s | `bacterium` |

## Work on it

| Recipe | What it does |
|---|---|
| `just run` | Play |
| `just look a` | Play with the looks to pick from, starting with `a`; L steps to the next: `now` today's, `a` wet living tissue, `b` backlit thin wall, `c` coloured electron microscope. Looks only: same collision, same play. Asks first which rules to play |
| `just ride` | Play and record a capture to `captures/ride_<stamp>.json`. Asks first which rules to play |
| `just analyze` | The rules and looks played, speeds, dashes, shots, damage, run numbers and frame rate (GPU time apart for each look) from the newest capture; `just analyze <path>` for another |
| `just ride-scripted` | A headless ride on fixed inputs, to prove the recorder and analyzer |
| `just edit` | Open the editor |
| `just test` | Unit tests (GUT, headless) |
| `just test-probe` | Tests of the ride analyzer and the autoplay table (node) |
| `just test-run` | A bot plays whole runs headless: one to each ending, one defended, with a restart after each; fails on any engine error or broken rule |
| `just test-opening` | Four bots (sharp, sloppy, idle, and one that does only what the tips say) each play a new player's first run headless; prints when each tip came and went, and fails when one of them misses a tip it needed or meets them again in the second run |
| `just autoplay` | How hard a run is: bots with a stated reaction time and aim play whole runs headless, and a table says how long they lasted and what ended them. `just autoplay 20 sharp` plays seeds 1 to 20 of one player, and `just autoplay 20 rules=heal` plays the Healing rules (`mark`: with bites shown); the players are in `tools/run_check/skill_bot.gd` |
| `just import` | Import assets; run it after adding or changing one |
| `just launch` | Run 600 frames headless; read the output, since an error does not change the exit code (CI checks for it) |
| `just export-windows` | Build into `build/windows/`; needs the Godot 4.7.1 export templates |
| `just test-export` | Linux only: export the game, let the exported program play the scripted ride in a virtual window (`xvfb-run`), and analyze what it recorded |

The Windows build always records. A ride is written when the game closes or restarts, to `%APPDATA%\Godot\app_userdata\Flatline\captures`; a line at the bottom of the screen names the folder for the first 8 seconds. If nothing can be written there, the ride goes to the game's data folder or the temp folder instead, and the line says so when that is known at the start. A ride is lost if every folder fails, or if the program crashes or is killed. Nothing is sent anywhere.

A capture is one JSON file: the values in effect, the player 60 times a second, every shot, dash and event, and the time each drawn frame took, in total and in rendering on the CPU and GPU. It also names the graphics card, renderer, window size, refresh rate and v-sync mode, and nothing about you. To read one, run `just analyze "<path>"`; the quotes keep a Windows path whole. With v-sync on, the frame rate stops at the screen's rate, so read the GPU time to see how much room is left.

### The player model

`tools/art/build_leukocyte_knight.py` builds the whole character: mesh, textures, rig and clips. To change it, edit the script, then:

```
python -m venv ../venv-art          # once, outside the project: Godot would import what is inside
../venv-art/bin/pip install bpy==5.3.1   # once; on Windows Scripts instead of bin
../venv-art/bin/python -I tools/art/build_leukocyte_knight.py
just import
```

It writes `assets/player/leukocyte_knight.glb`; the import unpacks the textures beside it. Commit all of them. The same script always gives the same model.

## Credits

The Leukocyte Knight is original work made for this repo. The model follows a concept sheet drawn with Gemini. It uses no outside models, textures or motion data.
