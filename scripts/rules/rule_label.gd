class_name RuleLabel
extends CanvasLayer
## Names the rules being played, at the top right under the look's name. With rules that differ from today's it also
## counts down to the next wave and says when tissue has healed.

const NOTICE_TIME := 4.0  ## s
const TOP := 64.0  ## px, under the look's two lines

var label := Label.new()

var _game: Node
var _healed := 0  ## units since the notice came up
var _notice_left := 0.0


## `game` is a main.tscn in the tree.
func watch(game: Node) -> void:
	_game = game
	game.tissue_healed.connect(_on_tissue_healed)


func _ready() -> void:
	layer = 1
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	label.position += Vector2(-16.0, TOP)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
	_write()


func _process(delta: float) -> void:
	_notice_left -= delta
	if _notice_left <= 0.0:
		_healed = 0
	_write()


func _write() -> void:
	var lines: Array[String] = ["Rules: %s" % _game.rules.title]
	if _game.rules.wave_limit > 0.0 and not _game.run_state.is_ended():
		lines.append("Next wave in %d s" % ceili(_game.wave_director.next_wave_in()))
	if _healed > 0:
		lines.append("All bacteria dead: %d tissue unit%s healed" % [_healed, "" if _healed == 1 else "s"])
	label.text = "\n".join(lines)


func _on_tissue_healed(_index: int) -> void:
	_healed += 1
	_notice_left = NOTICE_TIME
