class_name RuleSet
extends RefCounted
## The rules to pick from before a run: today's, and two gentler ones to compare in a ride. The choice outlives a
## restart. Whoever starts a run without asking (main.tscn on its own) plays today's.

## heals: units of tissue that come back to full when the last living bacterium of a wave dies.
## wave_limit: s from a wave's start to the next one's while some of its bacteria are left; 0 waits for the last.
## marks_bites: whether the screen shows which tissue is being bitten.
const TODAY := "now"
const SETS := {
	TODAY: {
		"title": "Today's rules", "heals": 0, "wave_limit": 0.0, "marks_bites": false,
		"words": "Dead tissue stays dead.\nThe next wave comes once you have killed every bacterium."},
	"heal": {
		"title": "Healing", "heals": 2, "wave_limit": 75.0, "marks_bites": false,
		"words": "Kill every bacterium and the {heals} worst-hurt tissue units heal, dead ones first.\n" +
			"The next wave comes soon after, or {wave_limit} seconds after the last one began if some are left."},
	"mark": {
		"title": "Healing, and bites shown", "heals": 2, "wave_limit": 75.0, "marks_bites": true,
		"words": "The same as 2.\nYellow marks also show which tissue is being bitten, and which way to turn to it."}}

static var chosen := TODAY


## The chosen set, with its name.
static func current() -> Dictionary:
	return SETS[chosen].merged({"name": chosen})


## What a set does, in plain words.
static func words(name: String) -> String:
	return SETS[name].words.format({"heals": SETS[name].heals, "wave_limit": int(SETS[name].wave_limit)})


## The set that `--rules=` names among `arguments`, or "" when there is none.
static func asked(arguments: PackedStringArray) -> String:
	for argument in arguments:
		var word := argument.trim_prefix("--rules=")
		if word != argument and SETS.has(word):
			return word
	return ""
