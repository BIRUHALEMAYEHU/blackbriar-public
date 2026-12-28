class_name AimPilot
extends RefCounted
## Turns "fly toward this direction" into stick inputs.
## Used by mouse flying now and by computer pilots later.

## How fast the aim direction is swinging (world radians per second), smoothed.
## Feed it to steer() so the nose keeps up with a moving target instead of trailing it.
static func swing(before: Vector3, now: Vector3, old_rate: Vector3, dt: float, smooth: float) -> Vector3:
	var rate := (before.cross(now) / maxf(dt, 0.001)).limit_length(0.6)
	return old_rate.lerp(rate, 1.0 - exp(-dt / smooth))


## Returns Vector3(pitch, roll, yaw), each -1..1.
static func steer(fm: FlightModel, aim: Vector3, aim_rate := Vector3.ZERO) -> Vector3:
	var local := fm.basis.transposed() * aim.normalized()
	var off := acos(clampf(-local.z, -1.0, 1.0))
	var body_rate := fm.basis.transposed() * fm.omega
	# the push needed to hold height and follow the swing of the aim
	var need := fm.basis.transposed() * (Vector3.UP * FlightModel.G + aim_rate.cross(fm.vel)) / FlightModel.G

	# Far off the nose: roll until the target is above the canopy, then pull.
	var turn_error := atan2(local.x, local.y)
	# A little below the nose: just push down, do not roll upside down to get there.
	var push := local.y < 0.0 and absf(local.x) < -local.y * 0.7 and off < deg_to_rad(22.0)
	if push:
		turn_error = -atan2(local.x, -local.y)
	# Nearly there: ask for a push in proportion to what is left, and bank so lift points that way.
	# With nothing left to correct that is wings level.
	need.x += clampf(local.x * 40.0, -7.0, 7.0)
	var upright := minf(need.y, 0.5)
	need.y += clampf(local.y * 25.0, -7.0, 7.0)
	var level_error := atan2(need.x, maxf(need.y, upright))      # never roll over just to look down a little
	level_error *= clampf(Vector2(need.x, need.y).length() * 2.0 - 0.6, 0.0, 1.0)   # no "level" when vertical
	var far := smoothstep(deg_to_rad(5.0), deg_to_rad(14.0), off)
	var roll_error := lerpf(level_error, turn_error, far)
	var roll := clampf(roll_error * 1.9 + body_rate.z * 0.24, -1.0, 1.0)

	var near_pitch := atan2(local.y, -local.z) * 9.0 + absf(local.x) * 1.5
	var far_pitch := off * 9.0 * clampf(cos(turn_error), 0.0, 1.0)
	if push:
		far_pitch = maxf(-far_pitch, -0.6)
	near_pitch *= fm.g_max / fm.pull_limit()
	var hold := fm.basis.y.y
	var follow := (need.y - hold) / (fm.pull_limit() - hold if need.y > hold else hold - fm.g_min)
	var pitch := clampf(lerpf(near_pitch, far_pitch, far) + follow, -1.0, 1.0)
	var yaw := clampf(local.x * 9.0, -1.0, 1.0) * (1.0 - far)
	return Vector3(pitch, roll, yaw)
