class_name Stunt
extends RefCounted
## An air show move. For a few seconds it flies the jet instead of the stick, and a missile that is close loses you.
## A roll keeps your course. A cobra and a backflip brake hard, so that whoever is behind flies past.
## A half loop and a dive loop turn you around, one going up and one going down.

const NAMES := {"roll_left": "BARREL ROLL", "roll_right": "BARREL ROLL", "cobra": "COBRA", "flip": "BACKFLIP", "half_loop": "HALF LOOP", "dive_loop": "DIVE LOOP"}
const EASE := 0.25                     # seconds to get from how you flew into the move
const ROOM := 170.0                    # metres left under a dive loop

var what := ""
var age := 0.0
var length := 1.8
var done := false
var view := Basis.IDENTITY             # how the outside camera should be turned
var _from := Basis.IDENTITY
var _ahead := Vector3.FORWARD
var _up := Vector3.UP
var _side := Vector3.RIGHT
var _speed := 0.0
var _turned := 0.0                     # radians round the loop so far
var _spin := 0.0                       # the half roll before or after a loop


## The move a jet makes with Space and a direction: x right, y pull. "" when it has none.
static func choose(kind: Dictionary, push: Vector2) -> String:
	if kind.get("back", "") == "":
		return ""
	if absf(push.x) > absf(push.y):
		return "roll_right" if push.x > 0.0 else "roll_left"
	return kind.back if push.y > 0.0 else "dive_loop"


## Why it cannot be done now, or "".
static func refuse(fm: FlightModel, move: String) -> String:
	if fm.speed < (95.0 if move in ["cobra", "flip"] else 125.0):
		return "Too slow for that"
	if move in ["roll_left", "roll_right"]:
		return ""
	if absf(fm.vel.y) > fm.speed * 0.85:
		return "Level out first"
	if move in ["cobra", "flip"]:
		return "Too fast: slow down below 1300 km/h" if fm.speed > 361.0 else ""
	if move == "dive_loop" and fm.ground.is_valid():
		var need := 2.0 * fm.speed * fm.speed / (fm.pull_limit() * FlightModel.G) * 1.12 + fm.speed * 0.15 + ROOM
		for ahead: float in [0.0, 0.7, 1.4]:
			if fm.pos.y - float(fm.ground.call(fm.pos + fm.vel * ahead).height) < need:
				return "Too low for that"
	return ""


static func start(fm: FlightModel, move: String) -> Stunt:
	var s := Stunt.new()
	s.what = move
	s._from = fm.basis
	s._speed = fm.speed
	s._ahead = fm.vel.normalized()
	s._up = fm.basis.y
	if not move in ["roll_left", "roll_right"]:      # these go straight up or down, however you were banked
		s._up = Vector3.UP
	s._side = s._ahead.cross(s._up).normalized()
	s._up = s._side.cross(s._ahead)
	s.view = Basis(s._side, s._up, -s._ahead)
	s.length = {"roll_left": 1.7, "roll_right": 1.7, "cobra": 3.0, "flip": 2.6}.get(move, 30.0)
	fm.stunt = s
	return s


## The part of the move that throws off a missile.
func dodging() -> bool:
	return not done and age > 0.2 and (length > 20.0 or age < length - 0.15)


func fly(fm: FlightModel, dt: float) -> void:
	age += dt
	var want := _from
	match what:
		"roll_left", "roll_right":
			want = _roll(fm, dt, 1.0 if what == "roll_right" else -1.0)
		"cobra", "flip":
			want = _brake(fm, dt)
		_:
			want = _loop(fm, dt)
	fm.basis = Basis(_from.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), smoothstep(0.0, EASE, age))).orthonormalized()
	fm.omega = Vector3.ZERO
	if what in ["roll_left", "roll_right", "cobra", "flip"] and age >= length:
		done = true


## Round the outside of a barrel: the canopy always faces its middle.
func _roll(fm: FlightModel, dt: float, side: float) -> Basis:
	var u := clampf(age / length, 0.0, 1.0)
	var out := _up.rotated(_ahead, side * TAU * smoothstep(0.0, 1.0, u))
	var lean := 0.46 * sin(PI * u)
	var way := (_ahead * cos(lean) + out * sin(lean)).normalized()
	_speed -= _speed * 0.05 * dt
	fm.vel = way * _speed
	fm.g_load = 1.0 + 4.5 * sin(PI * u)
	var up := (out - way * out.dot(way)).normalized()
	return Basis(way.cross(up), up, -way)


## The nose goes up past straight up, or all the way round, while the jet keeps going forward and slows down.
func _brake(fm: FlightModel, dt: float) -> Basis:
	var u := clampf(age / length, 0.0, 1.0)
	var pitch := TAU * smoothstep(0.02, 0.98, u)
	if what == "cobra":
		pitch = deg_to_rad(118.0) * smoothstep(0.0, 0.34, u) * (1.0 - smoothstep(0.52, 1.0, u))
	var broad := absf(sin(pitch))      # how much of its belly the jet shows to the wind
	_speed = maxf(_speed - _speed * broad * 0.75 * dt, minf(_speed, 78.0))
	var way := (_ahead + _up * broad * 0.12).normalized()
	fm.vel = way * _speed
	fm.g_load = 1.0 + 5.0 * broad * clampf(_speed / 200.0, 0.3, 1.0)
	return Basis(_side, (_up).rotated(_side, pitch), (-_ahead).rotated(_side, pitch))


func _loop(fm: FlightModel, dt: float) -> Basis:
	var up_first := what == "half_loop"
	var roll_time := 0.75
	if not up_first and _spin < 1.0:
		_spin = minf(_spin + dt / roll_time, 1.0)
	elif _turned < PI:
		var pull := fm.pull_limit()
		_turned = minf(_turned + pull * FlightModel.G / maxf(_speed, 60.0) * dt, PI)
		_speed = maxf(_speed - (fm.vel.normalized().y * FlightModel.G + _speed * 0.018 - 6.0) * dt, 85.0)
		fm.g_load = pull
	elif up_first and _spin < 1.0:
		_spin = minf(_spin + dt / roll_time, 1.0)
		fm.g_load = 1.0
	else:
		done = true
	var pitch := _turned * (1.0 if up_first else -1.0)
	var way := _ahead.rotated(_side, pitch)
	var up := _up.rotated(_side, pitch)
	fm.vel = way * _speed
	view = Basis(_side, up, -way) if _turned < PI * 0.5 else Basis(-_side, -up, -way)
	# a dive loop flies upside down through the turn, a half loop only at its end
	var over := PI * smoothstep(0.0, 1.0, _spin)
	up = up.rotated(way, over)
	return Basis(way.cross(up), up, -way)
