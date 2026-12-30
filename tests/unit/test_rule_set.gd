extends GutTest
## The rule sets to pick from before a run: what each one's numbers are, its words, and the command line's say.


func after_each() -> void:
	RuleSet.chosen = RuleSet.TODAY


func test_todays_rules_are_the_default_and_change_nothing() -> void:
	# A fresh copy of the script: other tests have set the shared one.
	var fresh := GDScript.new()
	fresh.source_code = FileAccess.get_file_as_string("res://scripts/logic/rule_set.gd").replace("class_name RuleSet\n", "")
	assert_eq(fresh.reload(), OK)
	assert_eq(fresh.get("chosen"), "now")
	RuleSet.chosen = RuleSet.TODAY
	var today := RuleSet.current()
	assert_eq([today.name, today.heals, today.wave_limit, today.marks_bites], ["now", 0, 0.0, false])


func test_there_are_three_and_the_third_only_adds_the_marks() -> void:
	assert_eq(RuleSet.SETS.keys(), ["now", "heal", "mark"])
	var heal: Dictionary = RuleSet.SETS.heal
	var mark: Dictionary = RuleSet.SETS.mark
	assert_gt(heal.heals, 0)
	assert_gt(heal.wave_limit, 0.0)
	assert_false(heal.marks_bites)
	assert_eq([mark.heals, mark.wave_limit, mark.marks_bites], [heal.heals, heal.wave_limit, true])


func test_the_words_name_the_numbers_played() -> void:
	assert_string_contains(RuleSet.words("heal"), "the %d worst-hurt tissue units" % RuleSet.SETS.heal.heals)
	assert_string_contains(RuleSet.words("heal"), "%d seconds" % RuleSet.SETS.heal.wave_limit)
	for name: String in RuleSet.SETS:
		assert_false(RuleSet.words(name).contains("{"), name)


func test_the_command_line_can_name_one() -> void:
	assert_eq(RuleSet.asked(["--look=a", "--rules=mark"]), "mark")
	assert_eq(RuleSet.asked(["--rules=none"]), "", "no such set")
	assert_eq(RuleSet.asked(["heal"]), "")
	assert_eq(RuleSet.asked([]), "")
