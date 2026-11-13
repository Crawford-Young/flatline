# CLAUDE.md — Flatline

Repo-specific notes only. Standards: [`../CLAUDE.md`](../CLAUDE.md) and [`../../CLAUDE.md`](../../CLAUDE.md).

- Recipes: `just run`, `just ride`, `just ride-scripted`, `just analyze`, `just edit`, `just test`, `just test-probe`, `just import`, `just launch`.
- Game logic lives in `scripts/logic/` as node-free `RefCounted`/`Resource` scripts, unit-tested in `tests/unit/`. Scenes and node scripts stay thin.
- Logic files: `swim_motion`, `dash`, `health`, `weapon`, `oxygen`, `tissue_field`, `wave_director`, `enemy_targeting`, `run_state`, `swim_controls` (wish direction, mouse look, crosshair aim), `mote_field` (plus `game_info`). GUT keeps one instance per test script, so build the subject in `before_each`.
- Scenes: `main.tscn` (arena + player at `LungArena/PlayerSpawn`), `lung_arena.tscn` (CSG greybox sac, world layer 1), `player.tscn` (player layer 2; 1.8 m capsule; greybox humanoid `Body` with visor/chest core and a `WeaponArm` that tracks `Player.aim_point`, shots leave from `Body/WeaponArm/Muzzle`; over-the-shoulder camera: the SpringArm3D origin sits 0.55 m right of the pivot (head height, 0.8 m), arm 2.6 m, FOV 75, and `Player.update_shoulder` pulls that offset in with a ray when a wall is on the right; crosshair at screen centre), `projectile.tscn`. Player velocity comes only from `SwimMotion.step`, or `Dash.velocity` while a dash is active (`dash` action, Left Shift; edge detected in the player so hand-ticked tests can drive it).
- Probe: `tools/probe/ride_probe.tscn` instances `main.tscn` unchanged and writes `captures/ride_<stamp>.json` on exit (format v2: dash tunables in the header, a `dashes` event list); `analyze-ride.mjs` reads it (speeds from position deltas, worst case per episode, dash spans excluded from swim max speed and stop/accel episodes; v1 captures still analyze).
- CSG spheres: keep the chamber sphere rotated off-axis — a ray lying in a sphere's meridian-seam plane slips between triangles (both GodotPhysics and Jolt), and unrotated seams sit on the world x=0/z=0 planes the spawn view aims along. `test_lung_arena` pins it.
- CI bumps `EXPECTED_SCRIPTS` in `.github/workflows/ci.yml` whenever a test script is added.
- Tracking: GitHub issues in Crawford-Young/flatline.
