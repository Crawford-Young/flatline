class_name SwimControls
extends RefCounted
## Pure input math for the swimming camera: wish direction, mouse look, and crosshair aim.

## Pitch stops short of straight up/down so the view basis never flips.
const MAX_PITCH := deg_to_rad(85.0)
const MIN_AIM_LENGTH_SQUARED := 0.000001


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


## Unit direction from origin to target; `fallback` (normalised) when they coincide.
static func aim_direction(origin: Vector3, target: Vector3, fallback: Vector3) -> Vector3:
	var to_target := target - origin
	if to_target.length_squared() < MIN_AIM_LENGTH_SQUARED:
		return fallback.normalized()
	return to_target.normalized()
