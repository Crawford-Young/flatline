extends Node3D
## Root of the game: the lung arena with the player placed at its spawn.

@onready var _player: Player = $Player
@onready var _spawn: Marker3D = $LungArena/PlayerSpawn


func _ready() -> void:
	_player.global_position = _spawn.global_position
