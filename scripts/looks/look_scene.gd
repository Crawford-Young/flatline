extends Node
## main.tscn with the looks and the rules to pick from, without the ride probe: `just look a`.

const MAIN := preload("res://scenes/main.tscn")
const Looks := preload("res://scripts/looks/looks.gd")


func _ready() -> void:
	RulePicker.ask(self, _start)


func _start() -> void:
	var game := MAIN.instantiate()
	var looks := Looks.new()
	looks.dress(game)
	add_child(game)
	add_child(looks)
	var rule_label := RuleLabel.new()
	rule_label.watch(game)
	add_child(rule_label)
