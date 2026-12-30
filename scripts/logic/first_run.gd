class_name FirstRun
extends RefCounted
## Whether this player still has to be shown the game: until a run has shown it, which a small file remembers
## across launches. When it can't be saved, at least this launch does not show it again.

static var file := "user://opening_seen"
static var over := false  ## for this launch; tests and bots set it to play without the opening


static func is_first() -> bool:
	return not over and not FileAccess.file_exists(file)


static func finish() -> void:
	if over:
		return
	over = true
	var seen := FileAccess.open(file, FileAccess.WRITE)
	if seen != null:
		seen.store_line("The opening has been shown. Delete this file to see it again.")
