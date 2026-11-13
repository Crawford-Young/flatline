# Flatline

A 3D third-person cell shooter. You are a white blood cell defending a dying body from invaders. The first stage is a greybox: shapes and movement only, no art pass yet.

Built with Godot 4.7 (Forward+) and GDScript, tested with GUT.

## Run

Requires [just](https://github.com/casey/just) and Godot 4.7.1 (set `GODOT` to override the binary path in the `Justfile`).

- `just run` — play the game
- `just edit` — open the editor
- `just test` — headless GUT unit tests
- `just import` — headless asset import (run after adding assets)
- `just launch` — headless 600-frame launch smoke (the CI gate)

After adding a `class_name` script, run `godot --headless --editor --quit --path .` once so headless GUT sees it.
