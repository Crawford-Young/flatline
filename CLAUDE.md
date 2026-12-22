# CLAUDE.md — Flatline

Repo-specific notes only. Standards: [`../CLAUDE.md`](../CLAUDE.md) and [`../../CLAUDE.md`](../../CLAUDE.md). Recipes, controls and the main feel numbers: `README.md`. What each script does: the comment at its top.

Tracking: GitHub issues in Crawford-Young/flatline.

## Where things live

- `scripts/logic/`: the rules, as node-free `RefCounted` scripts, tested in `tests/unit/`. Scenes and node scripts stay thin.
- `scripts/main.gd` owns the run: waves, spawning, each bacterium's target, oxygen, and the end. Nothing pauses the tree at the end, so the ride probe keeps sampling.
- `scripts/player.gd` and `scenes/player.tscn`: swimming, dashing, aim and firing. The camera is `scripts/camera_rig.gd`, the drawn body `scripts/player_model.gd`.
- `tools/probe/`: `ride_probe.tscn` plays `main.tscn` unchanged and records it from outside; `analyze-ride.mjs` reads the capture. The game does not know the probe exists.

## Rules the code relies on

- **Physics layers:** 1 world, 2 player, 3 enemy. The camera's sweeps check the world only; the crosshair ray and shots hit every layer.
- **Damage:** anything that can be hurt has `apply_damage(amount, direction := Vector3.ZERO)`. `Projectile` calls it without asking what it hit.
- **Smooth motion above 60 fps** comes from the engine's physics interpolation. Nodes a script places every frame (`CameraPivot`, the player's `Body`, a bacterium's `Cell` and `HealthBar`, damage numbers) turn it off, or they lag a tick. Move the player with `Player.place()`, never by setting its position: that would smear across a tick. `physics_jitter_fix` stays 0.
- **Aim:** a shot goes to the point under the crosshair on screen. The view kick, roll and field of view are looks only and never move the aim.
- **Bacteria** pass through each other and the player. `main.gd` hands each one its target and the crowd's positions every physics tick.
- **Arena collision** is the CSG's own triangle mesh. A ray exactly along a seam between two triangles can slip through it (#2). Keep the chamber sphere rotated off-axis, or its seams line up with the view from the spawn.
- **Tissue placement** depends on the wall. `test_main_scene` checks every bite point in the real physics space, so a geometry change can need a new `TISSUE_TURN_DEG`.
- **HUD order** is the CanvasLayer `layer`: crosshair 1, `RunHud` 2, `EndScreen` 10. HUD controls ignore the mouse, so a click still recaptures the cursor.
- **Reload and restart are both R.** Only the shown end screen reads `restart`, and the player's input is off by then.
- **Capture format** is v5. A new field raises the version, and the analyzer must still read the old ones.

## Testing

- GUT keeps one instance per test script, so build the subject in `before_each`.
- A hand-ticked `move_and_slide` moves a body by a delta the test does not control. Re-aim relative to the body each tick, or use far targets.
- `reload_current_scene` under GUT replaces the test runner. Swap `main.reload_scene` instead.
- Headless, the root viewport is 64 px and `Input.mouse_mode` always reads visible. Layout tests use a window-size SubViewport; cursor capture and release need a real window.
- After adding a `class_name`, run `godot --headless --editor --quit --path .` once. It also rewrites `addons/gut/*.import`: restore those.
- Adding or removing a test script changes `EXPECTED_SCRIPTS` in `.github/workflows/ci.yml`.

## Windows build

- The `Windows` preset sets the custom feature `ride`, which starts the ride probe instead of `main.tscn` and saves captures under `user://captures`, since `res://` is read-only once packed.
- CI job `windows-build` exports it, checks the package for dev files, boots the `.pck` headless and uploads it.
- `export_presets.cfg` is tracked: keep signing secrets out of it.
