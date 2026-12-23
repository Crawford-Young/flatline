class_name RulePicker
extends CanvasLayer
## Asks which rules to play before a run starts, in the scenes that compare them (the ride probe and `just look`):
## three buttons, or the keys 1, 2 and 3; Enter plays the same as last time. `--rules=<name>` answers it, and a
## scripted ride plays today's. It takes no answer in its first moment: a press may be left over from the end
## screen that the restart came from.

signal picked

const DELAY := 0.4  ## s
const SCRIPTED_FLAG := "--scripted"

var buttons: Array[Button] = []  ## in the order of RuleSet.SETS

var _shown_for := 0.0
var _done := false


## Calls `start` once the rules are chosen, at once when the command line has settled it.
static func ask(host: Node, start: Callable) -> void:
	var arguments := OS.get_cmdline_user_args()
	var asked := RuleSet.TODAY if arguments.has(SCRIPTED_FLAG) else RuleSet.asked(arguments)
	if not asked.is_empty():
		RuleSet.chosen = asked
		start.call()
		return
	var picker := RulePicker.new()
	picker.name = "RulePicker"
	picker.picked.connect(start)
	host.add_child(picker)


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var back := ColorRect.new()
	back.color = Color(0.03, 0.03, 0.05)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	centre.add_child(rows)
	rows.add_child(_line("Which rules for this run?", 32))
	for name: String in RuleSet.SETS:
		rows.add_child(_choice(name))
	rows.add_child(_line("Click one or press 1, 2 or 3. Enter plays \"%s\" again."
		% RuleSet.SETS[RuleSet.chosen].title, 16))


func _process(delta: float) -> void:
	_shown_for += delta


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var names := RuleSet.SETS.keys()
	if key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]:
		pick(RuleSet.chosen)
	elif key.physical_keycode >= KEY_1 and key.physical_keycode < KEY_1 + names.size():
		pick(names[key.physical_keycode - KEY_1])
	elif key.physical_keycode >= KEY_KP_1 and key.physical_keycode < KEY_KP_1 + names.size():
		pick(names[key.physical_keycode - KEY_KP_1])


func pick(name: String) -> void:
	if _done or _shown_for < DELAY:
		return
	_done = true
	RuleSet.chosen = name
	hide()
	picked.emit()
	queue_free()


func _choice(name: String) -> Button:
	var button := Button.new()
	button.text = "%d.  %s\n%s" % [buttons.size() + 1, RuleSet.SETS[name].title, RuleSet.words(name)]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 20)
	button.toggle_mode = true
	button.button_pressed = name == RuleSet.chosen
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, _box(state))
	button.pressed.connect(pick.bind(name))
	buttons.append(button)
	return button


## The last choice, drawn as pressed, has a yellow edge.
func _box(state: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.26, 0.26, 0.32) if state.begins_with("hover") else Color(0.14, 0.14, 0.18)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(12.0)
	box.set_border_width_all(2)
	box.border_color = BiteMarks.COLOR if state.ends_with("pressed") else box.bg_color
	return box


func _line(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	return label
