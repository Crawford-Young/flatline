# GODOT overrides; the default is the WinGet install on Windows, `godot` on PATH elsewhere
winget_godot := replace(env("LOCALAPPDATA", ""), "\\", "/") / "Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.1-stable_win64_console.exe"
godot := env("GODOT", if os() == "windows" { winget_godot } else { "godot" })

# run the game
run:
    "{{godot}}" --path .

# play with the capture probe on — each ride writes captures/ride_<stamp>.json
ride:
    "{{godot}}" --path . tools/probe/ride_probe.tscn

# hands-off headless ride on a fixed input timeline (proves probe + analyzer end to end)
ride-scripted:
    "{{godot}}" --headless --path . --fixed-fps 60 tools/probe/ride_probe.tscn -- --scripted

# feel numbers from a capture (default: the newest in captures/)
analyze file="":
    node tools/probe/analyze-ride.mjs {{quote(file)}}

# unit tests of the ride analyzer and the autoplay table (node, no deps)
test-probe:
    node --test tools/probe/analyze-ride.test.mjs tools/run_check/autoplay-table.test.mjs

# whole runs played by a bot: each ending and a restart after it; `just test-run defend:7` for others
test-run *runs:
    node tools/run_check/run-check.mjs "{{godot}}" {{runs}}

# a new player's first run as four kinds of bot: the opening comes, goes, and stays away
test-opening:
    node tools/run_check/run-check.mjs "{{godot}}" --opening

# how hard a run is: bots of a stated skill play whole runs headless, and a table says how they did; it changes and
# saves nothing. `just autoplay 20 sharp sloppy`: seeds 1 to 20 for each of those players
autoplay seeds="5" *players:
    node tools/run_check/autoplay.mjs "{{godot}}" {{seeds}} {{players}}

# open the editor
edit:
    "{{godot}}" --path . -e

# headless unit tests
test:
    "{{godot}}" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json

# import assets headlessly (after adding new assets)
import:
    "{{godot}}" --headless --path . --import

# headless launch smoke — 600 frames, the gate CI runs
launch:
    "{{godot}}" --headless --path . --quit-after 600

# Windows build into build/windows/ (needs the 4.7.1 export templates); it boots the ride probe, so every ride is captured
export-windows:
    mkdir -p build/windows
    touch build/.gdignore
    "{{godot}}" --headless --path . --export-release "Windows" build/windows/Flatline.exe

# what the opening paints over the game, read from the pixels of a virtual window (needs xvfb)
[linux]
test-paint:
    #!/usr/bin/env bash
    set -euo pipefail
    out=$(timeout 180 xvfb-run -a -s "-screen 0 1280x800x24" "{{godot}}" --path . --resolution 1280x720 \
        --audio-driver Dummy -s addons/gut/gut_cmdln.gd -gconfig= -gdir=res://tests/window -gexit 2>&1) || { echo "$out"; exit 1; }
    echo "$out"
    grep -Eq "^Passing Tests +2" <<< "$out"

# the exported game itself, not the editor: a Linux build with the same ride probe plays the scripted ride in a
# window (needs xvfb and the Linux export template); fails unless its capture analyzes and holds frame and GPU times
[linux]
test-export:
    #!/usr/bin/env bash
    set -euo pipefail
    rm -rf build/linux
    mkdir -p build/linux
    touch build/.gdignore
    "{{godot}}" --headless --path . --export-release "Linux" build/linux/Flatline.x86_64
    export XDG_DATA_HOME="$PWD/build/linux/user data"  # a user folder can hold a space
    timeout 180 xvfb-run -a build/linux/Flatline.x86_64 --resolution 320x180 --audio-driver Dummy -- --scripted 2>&1 | tee build/linux/ride.txt
    if grep -q "ERROR:" build/linux/ride.txt; then
        echo "test-export: the exported game reported errors" >&2
        exit 1
    fi
    "{{just_executable()}}" analyze "$XDG_DATA_HOME"/godot/app_userdata/Flatline/captures/ride_*.json | tee build/linux/report.txt
    for line in "frame time" "GPU time"; do
        if ! grep -Eq "^$line +median" build/linux/report.txt; then
            echo "test-export: the capture holds no $line" >&2
            exit 1
        fi
    done
