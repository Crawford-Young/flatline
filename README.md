# Flatline

A 3D over-the-shoulder third-person cell shooter (hero-shooter camera: the cell sits left of the crosshair). You are a white blood cell defending a dying body from invaders. The first stage is a greybox: shapes and movement only, no art pass yet.

Built with Godot 4.7 (Forward+) and GDScript, tested with GUT.

## Run

Requires [just](https://github.com/casey/just) and Godot 4.7.1 (the `Justfile` uses the WinGet install on Windows and `godot` on PATH elsewhere; set `GODOT` to override).

- `just run` — play the game (no probe)
- `just ride` — play with the capture probe on; each ride writes `captures/ride_<stamp>.json` (gitignored)
- `just analyze` — feel numbers from the newest capture (`just analyze file=captures/ride_….json` for another): duration, samples, swim max speed (dash and carry spans excluded) and dash peak speed, mean speed, worst time to 90% of max speed from rest, worst stop distance (both skip episodes a dash or its carried speed touched), dash count/shortest/longest distance/smallest gap between starts (flagged under the min gap), a stamina replay (flags a dash with no charge or a logged charge count that disagrees; n/a before format v4), dash exit speed, shots fired, reloads (manual vs automatic; n/a before format v5)
- `just ride-scripted` — hands-off headless ride on a fixed input timeline (proves probe + analyzer end to end)
- `just edit` — open the editor
- `just test` — headless GUT unit tests
- `just test-probe` — analyzer unit tests (node, no deps)
- `just import` — headless asset import (run after adding assets)
- `just launch` — headless 600-frame launch smoke (the CI gate)
- `just export-windows` — Windows build into `build/windows/` (gitignored; needs the Godot 4.7.1 export templates)

## Ride a build without the source

Every CI run uploads a `flatline-windows` artifact (kept 90 days): unzip it, keep `Flatline.exe` and `Flatline.pck` together and run the `.exe`. It is unsigned, so Windows may warn before the first start. The build is a desktop one because a web export cannot use the Forward+ renderer. It always records: each ride writes `ride_<stamp>.json` to `%APPDATA%\Godot\app_userdata\Flatline\captures` when the game closes or restarts.

## Controls

| Input | Action |
|---|---|
| Mouse | Look (cursor captured; pitch stops at ±85°) |
| W / S | Swim forward / back along the camera's look direction, including pitch |
| A / D | Strafe left / right (horizontal) |
| Space / Ctrl | Swim up / down (world vertical) |
| Left Shift | Dash: a 0.22 s burst at 18 m/s along the swim direction (view forward, pitch included, when not swimming); each dash spends one of 3 charges (the HUD Dash pips), one comes back every 2.5 s, and the next dash waits 0.3 s from each dash start; the exit speed carries and bleeds down to swim speed; hold does not repeat |
| Left mouse | Fire (hold to repeat at the weapon's fire rate); shots fly to the point under the crosshair. Each shot flashes the muzzle and kicks the view up slightly (visual only: the aim does not move); a hit marker shows around the crosshair when a shot damages something |
| Esc | Release the cursor; click to recapture |
| R | Reload during the run (only with rounds spent and no reload running; the shot that empties the 20-round magazine reloads by itself, 1.5 s); once the run has ended, Restart (same as the end screen's Restart button) |

Feel tunables are the logic defaults: swim `max_speed` 7.0 m/s, `acceleration` 26.0 m/s², `braking` 12.0 m/s², `overspeed_drag` 20.0 m/s² (speed above max_speed bleeds at this rate); dash `speed` 18.0 m/s, `duration` 0.22 s, `min_gap` 0.3 s; stamina 3 charges, `refill_time` 2.5 s per charge; weapon `fire_rate` 5.0 /s, `damage` 12.0, `projectile_speed` 90.0 m/s (shots fly 120 m), `magazine_size` 20, `reload_time` 1.5 s; camera kick (`CameraKick`) `KICK_ANGLE` 1.8° per shot, `MAX_ANGLE` 6.0°, `RECOVERY_RATE` 10.0 /s (90% recovered in 0.23 s); arm kickback (`ArmKick`) `KICK_DISTANCE` 0.12 m per shot, `RECOVERY_RATE` 10.0 /s (visual only: the muzzle and aim do not move); camera follow (`CameraFollow`) `TIME_CONSTANT` 0.09 s (90% of a gap closed in 0.207 s, a trail of about speed x 0.09 s) and `MAX_TRAIL` 0.7 m (a dash is held at it), with mouse look instant; speed FOV (`MotionFeel`) `REST_FOV` 75° at rest, `SWIM_FOV` 79° at max swim speed, `DASH_FOV` 87° at dash speed, eased at `FOV_RATE` 6.0 /s (90% in 0.384 s); strafe roll `MAX_ROLL` 2.0° of camera roll at max speed sideways, eased at `ROLL_RATE` 8.0 /s (90% in 0.288 s); body bank `MAX_BANK` 12.0° of body tilt toward the velocity, eased at `BANK_RATE` 8.0 /s (90% in 0.288 s), level at rest. Shot feedback timings: muzzle flash `MuzzleFlash.DURATION` 0.06 s (light energy 3.0, range 4 m), hit marker `HitMarker.DURATION` 0.18 s, bacterium hit reaction `Bacterium.REACTION_TIME` 0.15 s (1.25x swell, emission 2.5).

## The run

You defend 12 tissue units (alveoli, `scenes/tissue.tscn`): red glowing domes spread evenly over the whole chamber wall, each with 150 health (15 bites). Eaten tissue darkens; dead tissue goes dark grey and collapses flat. Tissue has no collision, so shots pass through it to the wall (you cannot hurt it).

Bacteria arrive in waves (`WaveDirector`): wave 1 starts 2.0 s in with 5, each wave adds 2, one spawns every 0.8 s, and the next wave starts 4.0 s after the last one dies. They appear at 16 points 22 m from the chamber centre, never on top of each other and never within 12 m of the player. A bacterium within 8.0 m of you (`AGGRO_RADIUS` in `scripts/main.gd`) attacks you; any other goes for the nearest living tissue, and with no tissue left every bacterium hunts you.

Blood oxygen (0-100) rises with the share of living tissue and falls at a constant rate: it holds while at least two thirds of the tissue lives and drains to nothing once it is all gone. The run ends when you die (100 health) or oxygen runs out; your score is the time survived.

The run HUD sits top-left, clear of the crosshair: health and oxygen (number and bar), the Dash pips, Ammo (rounds left / 20, or Reloading with a progress bar), the wave and the elapsed time (m:ss.s). When the run ends the chamber dims and the end screen shows why ("You died" or "Oxygen ran out"), your survival time, and one action: Restart (click it, or press R), which starts a fresh run. The cursor is freed for the button and captured again by the new run; the HUD keeps its final values under the end screen.

The one enemy is a greybox green rod bacterium (`scenes/bacterium.tscn`, enemy layer 3). It swims at 3.5 m/s at its target with momentum (it gathers speed and brakes at 9.0 m/s², 0.39 s from rest to cruise, so it arcs into turns) and stops about 1 m off it. Within 1.5 m it winds up for 0.45 s, swelling toward 1.3x and turning amber, then bites for 10 damage only if you (or the tissue) are still within 1.5 m; a dash away makes it whiff. After a bite or a whiff it recovers for 0.9 s, so a bacterium in reach bites at most once per 1.35 s. It has 60 health (five 12-damage shots), shown by an always-on health bar above it, and every damaging hit floats its amount up about 1 m over 0.6 s; a shot flashes and swells it, breaks its wind-up, knocks it back at 4.0 m/s and stalls its chase for 0.2 s, and the killing shot destroys it. Bacteria pass through each other and the player and push apart when closer than 1.2 m, so a crowd spreads round its target; they collide with the arena walls. The camera ignores them; the crosshair and shots hit them.

After adding a `class_name` script, run `godot --headless --editor --quit --path .` once so headless GUT sees it.
