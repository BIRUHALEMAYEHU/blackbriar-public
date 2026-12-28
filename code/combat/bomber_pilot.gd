class_name BomberPilot
extends BotPilot
## Flies a heavy bomber straight to its target, drops its bombs and turns for home.

const HEIGHT := 2600.0
const SPEED := 180.0
var goal := Vector3.ZERO
var home := Vector3.ZERO
var released := false
var row := 0.0                         # metres to the side, so they fly in formation


func fly(fm: FlightModel, _foe: FlightModel, _ground: Callable, dt: float) -> void:
	_clock += dt
	trigger = false
	want_missile = false
	want_flares = threat != null and threat.pos.distance_to(fm.pos) < 1500.0 and fmod(_clock, 2.5) < 0.3
	mode = "go home" if released else "bomb run"
	var to := (home if released else goal) - fm.pos
	to.y = 0.0
	if not released:
		var way := to.normalized()
		to += way.cross(Vector3.UP) * (row * clampf(to.length() / 6000.0, 0.0, 1.0))
	var want := to.normalized()
	# never ask for more than a gentle turn
	var nose := Vector3(fm.vel.x, 0, fm.vel.z).normalized()
	var turn := nose.signed_angle_to(want, Vector3.UP)
	want = nose.rotated(Vector3.UP, clampf(turn, -0.30, 0.30))
	want.y = clampf((HEIGHT - fm.pos.y) / 1200.0 - fm.vel.y * 0.01, -0.12, 0.12)
	var s := AimPilot.steer(fm, want.normalized())
	fm.in_pitch = clampf(s.x, -0.4, 0.7)
	fm.in_roll = clampf(s.y, -0.6, 0.6)
	fm.in_yaw = s.z
	fm.throttle = clampf(0.55 + (SPEED - fm.speed) * 0.02, 0.1, 1.0)
	fm.gear_down = false
