class_name PlayerModel
extends Node3D
## The drawn body: posed once per rendered frame, banked into the swim, the weapon arm on the aim point.
## WeaponArm is where shots are worked out from; the knight's own arm is drawn along it.

const ARM_KICK := 0.12  ## m the arm model snaps back per shot; it does not stack

var _recoil := Recoil.new(ARM_KICK, ARM_KICK)

@onready var knight: Knight = $Knight
@onready var _arm: Node3D = $WeaponArm
@onready var _muzzle: Marker3D = $WeaponArm/Muzzle
@onready var _kickback: Node3D = $WeaponArm/Kickback
@onready var _flash: MuzzleFlash = $WeaponArm/Muzzle/MuzzleFlash


## `bank` is MotionFeel's: x leans right, y leans forward.
func pose(at: Vector3, yaw: float, bank: Vector2, aim_point: Vector3, view_forward: Vector3, delta: float) -> void:
	global_position = at
	rotation = Vector3(-bank.y, yaw, -bank.x)
	var direction := SwimControls.arm_direction(_arm.global_position, aim_point, view_forward)
	var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	_arm.global_basis = Basis.looking_at(direction, up)
	# Only the arm model and the flash slide back; the muzzle, where shots start, stays put.
	_recoil.tick(delta)
	_kickback.position.z = _recoil.offset
	_flash.position.z = _recoil.offset
	knight.pose(asin(clampf(view_forward.y, -1.0, 1.0)), _arm.position, -_arm.basis.z, _recoil.offset, delta)


func muzzle_position() -> Vector3:
	return _muzzle.global_position


func show_shot() -> void:
	_flash.flash()
	_recoil.kick()
