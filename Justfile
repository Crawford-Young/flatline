godot := env_var_or_default("GODOT", "C:/Users/young/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.1-stable_win64_console.exe")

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
    node tools/probe/analyze-ride.mjs {{file}}

# analyzer unit tests (node, no deps)
test-probe:
    node --test tools/probe/analyze-ride.test.mjs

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
