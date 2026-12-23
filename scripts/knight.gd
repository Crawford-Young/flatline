class_name Knight
extends Node3D
## The Leukocyte Knight (assets/player/leukocyte_knight.glb): the skin on the player's bones.
## pose() runs the clips and lays the aim over them in the same call, so nothing is a frame late.
## The clips key every bone except the blaster arm, which only follows the aim.

const SPINE_SHARE := 0.1  ## of the view's pitch, taken by each bone; the head ends up at their sum
const CHEST_SHARE := 0.15
const NECK_SHARE := 0.15
const HEAD_SHARE := 0.2
const SHOULDER_KICK := 0.25  ## of the blaster's kick back, taken by the shoulder; the elbow bends for the rest

var blend := SwimBlend.new()

var _tree: AnimationTree

@onready var _skeleton: Skeleton3D = $LeukocyteKnight/Skeleton3D
@onready var _hips := _skeleton.find_bone("hips")
@onready var _spine := _skeleton.find_bone("spine")
@onready var _chest := _skeleton.find_bone("chest")
@onready var _neck := _skeleton.find_bone("neck")
@onready var _head := _skeleton.find_bone("head")
@onready var _clavicle := _skeleton.find_bone("clavicle.R")
@onready var _upper_arm := _skeleton.find_bone("upper_arm.R")
@onready var _forearm := _skeleton.find_bone("forearm.R")


func _ready() -> void:
	_tree = AnimationTree.new()
	_tree.tree_root = _mixer()
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	add_child(_tree)
	_tree.anim_player = _tree.get_path_to($AnimationPlayer)
	_tree.active = true


## `pitch` is the view's. `shoulder` and the unit vector `aim` are in this node's space. `kick` is how
## far a shot has pushed the blaster back.
func pose(pitch: float, shoulder: Vector3, aim: Vector3, kick: float, delta: float) -> void:
	_set_weights()
	_tree.advance(delta * blend.tempo())
	_tip_up(_spine, pitch * SPINE_SHARE)
	_tip_up(_chest, pitch * CHEST_SHARE)
	_tip_up(_neck, pitch * NECK_SHARE)
	_tip_up(_head, pitch * HEAD_SHARE)
	_hang_from(shoulder)
	_point_blaster(pitch, shoulder, aim, kick)


## Every clip in a row, each blended over the ones before it. `sync` keeps the silent ones running,
## so the kicks stay in step and no clip starts over when it comes in.
func _mixer() -> AnimationNodeBlendTree:
	var mixer := AnimationNodeBlendTree.new()
	var last := &""
	for clip in SwimBlend.CLIPS:
		var source := AnimationNodeAnimation.new()
		source.animation = clip
		mixer.add_node(clip, source)
		if last == &"":
			last = clip
			continue
		var over := AnimationNodeBlend2.new()
		over.sync = true
		var over_name := StringName("over_" + clip)
		mixer.add_node(over_name, over)
		mixer.connect_node(over_name, 0, last)
		mixer.connect_node(over_name, 1, clip)
		last = over_name
	mixer.connect_node(&"output", 0, last)
	return mixer


func _set_weights() -> void:
	var weights := blend.weights()
	var so_far := weights[0]
	for i in range(1, weights.size()):
		so_far += weights[i]
		var share := weights[i] / so_far if so_far > 0.0 else 0.0
		_tree.set("parameters/over_%s/blend_amount" % SwimBlend.CLIPS[i], share)


## Turns the bone, and all it carries, about the body's x axis.
func _tip_up(bone: int, angle: float) -> void:
	_turn_to(bone, Basis(Vector3.RIGHT, angle) * _skeleton.get_bone_global_pose(bone).basis)


## Not set_bone_global_pose: it writes the scale too. No clip puts a scale back, so its rounding error
## would grow from frame to frame until the bones collapse.
func _turn_to(bone: int, turn: Basis) -> void:
	var parent := _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(bone))
	_skeleton.set_bone_pose_rotation(bone, (parent.basis.inverse() * turn).get_rotation_quaternion())


func _move_to(bone: int, at: Vector3) -> void:
	var parent := _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(bone))
	_skeleton.set_bone_pose_position(bone, parent.affine_inverse() * at)


## Moves the whole body so that the clavicle ends at the shoulder joint. The joint is where shots are
## worked out from, so the body has to come to it.
func _hang_from(shoulder: Vector3) -> void:
	var natural := _skeleton.get_bone_global_pose(_clavicle) * _skeleton.get_bone_rest(_upper_arm).origin
	_move_to(_hips, _skeleton.get_bone_global_pose(_hips).origin + shoulder - natural)


func _point_blaster(pitch: float, shoulder: Vector3, aim: Vector3, kick: float) -> void:
	# From the view's pitch the short way to the aim: a plain look-at would roll the arm near straight up.
	var view := Basis(Vector3.RIGHT, pitch)
	var turn := Basis(Quaternion(-view.z, aim)) * view
	var joint_rest := _skeleton.get_bone_global_rest(_upper_arm)
	var elbow_rest := _skeleton.get_bone_global_rest(_forearm)
	var joint := shoulder - aim * kick * SHOULDER_KICK
	var reach := turn * (elbow_rest.origin - joint_rest.origin)
	var elbow := shoulder + reach - aim * kick
	var bend := Basis(Quaternion(reach.normalized(), joint.direction_to(elbow)))
	_move_to(_upper_arm, joint)
	_turn_to(_upper_arm, bend * turn * joint_rest.basis)
	_move_to(_forearm, elbow)
	_turn_to(_forearm, turn * elbow_rest.basis)
