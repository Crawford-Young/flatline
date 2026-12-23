class_name SwimControls
extends RefCounted
## Pure input math for the swimming camera: wish direction, mouse look, and crosshair aim.

## Pitch stops short of straight up/down so the view basis never flips.
const MAX_PITCH := deg_to_rad(85.0)
## Closer than this a weapon arm cannot take a sane pose toward the target.
const MIN_ARM_AIM_DISTANCE := 1.5
const ARM_DISTANCE_TOLERANCE := 0.0001
## m short of a point-blank target a shot starts: clear of a body that moves before the shot's first tick.
const CONTACT_GAP := 0.3


## Wish direction from the view (yaw/pitch, radians) and the three input axes in [-1, 1].
## forward follows the full view incl. pitch; strafe stays horizontal; vertical is world up.
static func wish_direction(yaw: float, pitch: float, forward: float, strafe: float, vertical: float) -> Vector3:
	var view := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	return -view.z * forward + view.x * strafe + Vector3.UP * vertical


## New (yaw, pitch) after a mouse motion of `relative` pixels at `sensitivity` rad/pixel.
static func look(yaw: float, pitch: float, relative: Vector2, sensitivity: float) -> Vector2:
	return Vector2(
		wrapf(yaw - relative.x * sensitivity, -PI, PI),
		clampf(pitch - relative.y * sensitivity, -MAX_PITCH, MAX_PITCH))


## Whether a weapon at `origin` can take a sane pose toward `target`: far enough, and in front of the view.
static func can_aim(origin: Vector3, target: Vector3, view_forward: Vector3) -> bool:
	var to_target := target - origin
	return to_target.length() >= MIN_ARM_AIM_DISTANCE - ARM_DISTANCE_TOLERANCE and to_target.dot(view_forward) > 0.0


## Unit direction a weapon at `origin` points at `target`; `view_forward` (normalised) when it cannot aim there.
static func arm_direction(origin: Vector3, target: Vector3, view_forward: Vector3) -> Vector3:
	if can_aim(origin, target, view_forward):
		return (target - origin).normalized()
	return view_forward.normalized()


## Where a shot starts. The muzzle, unless it is no use there; then on the crosshair ray, which the view sees
## is clear. If the target is too close for the muzzle to aim at (it may already be past it): CONTACT_GAP short
## of the target. If the muzzle is `behind_wall`, poked into it or through: level with the muzzle.
static func shot_origin(muzzle: Vector3, target: Vector3, view_origin: Vector3, view_forward: Vector3,
		behind_wall := false) -> Vector3:
	var forward := view_forward.normalized()
	if not can_aim(muzzle, target, view_forward):
		return target - forward * minf(CONTACT_GAP, view_origin.distance_to(target))
	if behind_wall:
		return view_origin + forward * maxf((muzzle - view_origin).dot(forward), 0.0)
	return muzzle
