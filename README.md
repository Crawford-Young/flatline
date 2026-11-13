# Flatline

A 3D over-the-shoulder third-person cell shooter (hero-shooter camera: the cell sits left of the crosshair). You are a white blood cell defending a dying body from invaders. The first stage is a greybox: shapes and movement only, no art pass yet.

Built with Godot 4.7 (Forward+) and GDScript, tested with GUT.

## Run

Requires [just](https://github.com/casey/just) and Godot 4.7.1 (set `GODOT` to override the binary path in the `Justfile`).

- `just run` — play the game (no probe)
- `just ride` — play with the capture probe on; each ride writes `captures/ride_<stamp>.json` (gitignored)
- `just analyze` — feel numbers from the newest capture (`just analyze file=captures/ride_….json` for another): duration, samples, swim max speed (dash travel excluded) and dash peak speed, mean speed, worst time to 90% of max speed from rest, worst stop distance (both skip episodes a dash touched), dash count/shortest/longest distance/smallest gap between starts (flagged under the cooldown), shots fired
- `just ride-scripted` — hands-off headless ride on a fixed input timeline (proves probe + analyzer end to end)
- `just edit` — open the editor
- `just test` — headless GUT unit tests
- `just test-probe` — analyzer unit tests (node, no deps)
- `just import` — headless asset import (run after adding assets)
- `just launch` — headless 600-frame launch smoke (the CI gate)

## Controls

| Input | Action |
|---|---|
| Mouse | Look (cursor captured; pitch stops at ±85°) |
| W / S | Swim forward / back along the camera's look direction, including pitch |
| A / D | Strafe left / right (horizontal) |
| Space / Ctrl | Swim up / down (world vertical) |
| Left Shift | Dash: a 0.15 s burst at 24 m/s along the swim direction (view forward, pitch included, when not swimming); 1.5 s cooldown from each dash start; hold does not repeat |
| Left mouse | Fire (hold to repeat at the weapon's fire rate); shots fly to the point under the crosshair. Each shot flashes the muzzle and kicks the view up slightly (visual only: the aim does not move); a hit marker shows around the crosshair when a shot damages something |
| Esc | Release the cursor; click to recapture |

Feel tunables are the logic defaults: swim `max_speed` 8.0 m/s, `acceleration` 100.0 m/s², `braking` 120.0 m/s²; dash `speed` 24.0 m/s, `duration` 0.15 s, `cooldown` 1.5 s; weapon `fire_rate` 6.0 /s, `damage` 10.0, `projectile_speed` 40.0 m/s; camera kick (`CameraKick`) `KICK_ANGLE` 1.0° per shot, `MAX_ANGLE` 3.0°, `RECOVERY_RATE` 18.0 /s (90% recovered in 0.128 s). Shot feedback timings: muzzle flash `MuzzleFlash.DURATION` 0.06 s (light energy 3.0, range 4 m), hit marker `HitMarker.DURATION` 0.18 s, target reaction `PracticeTarget.REACTION_TIME` 0.15 s (1.25x swell, emission 2.5).

Four static practice targets (`scenes/practice_target.tscn`, world layer 1) stand in view of the spawn at about 9, 15, 19 and 29 m; each flashes and swells when hit and is never destroyed.

The player has 100 health. The one enemy, a greybox green rod bacterium (`scenes/bacterium.tscn`, enemy layer 3), is built but not yet spawned into the arena: it swims at 5.0 m/s straight at its target (holding 1.1 m off it), bites for 10 damage every 1.0 s within 1.5 m, has 30 health (three shots), flashes and swells when hit, and is destroyed by the killing shot. Bacteria pass through each other and the player and push apart when closer than 1.2 m, so a crowd spreads round its target; they collide with the arena walls. The camera ignores them; the crosshair and shots hit them.

After adding a `class_name` script, run `godot --headless --editor --quit --path .` once so headless GUT sees it.
