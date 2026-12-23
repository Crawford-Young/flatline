extends Node
## main.tscn with the looks to pick from, without the ride probe: `just look a`.

const MAIN := preload("res://scenes/main.tscn")
const Looks := preload("res://scripts/looks/looks.gd")


func _ready() -> void:
	var game := MAIN.instantiate()
	var looks := Looks.new()
	looks.dress(game)
	add_child(game)
	add_child(looks)
