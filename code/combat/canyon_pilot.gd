class_name CanyonPilot
extends BotPilot
## Flies through the canyon, following its bends. Either flees from you, or hunts you through it.

var island: Island
var metres := -1.0                     # how far along the canyon it is
var way := 1.0                         # 1 toward the east coast, -1 the other way
var hunting := false
var out := false                       # has left the canyon: fights like any other pilot
## How a hunter behaves on easy, normal and hard: the gap it likes, the fastest it dares to fly here, how near it shoots.
const HUNT := [[1000.0, 295.0, 600.0], [800.0, 320.0, 720.0], [620.0, 350.0, 900.0]]
var level := 1
var row := 0.0                         # metres to the side, so that they do not fly into each other
var _swerve := randf() * TAU


func reset(p_level := 1) -> void:
	super.reset(p_level)
	level = p_level
	metres = -1.0
	out = false


func fly(fm: FlightModel, foe: FlightModel, ground: Callable, dt: float) -> void:
	metres = island.canyon_spot(fm.pos, metres)
	var left := island.canyon_length() - metres if way > 0.0 else metres
	if left < 900.0:
		out = true
	if out and hunting:
		super.fly(fm, foe, ground, dt)
		return
	_clock += dt
	_missile_rest -= dt
	trigger = false
	want_missile = false
	want_flares = false
	mode = "hunt" if hunting else "flee"
	var ahead := fm.speed * 1.0 + 60.0
	var at := metres + way * ahead
	# under the bridges and between their feet, whatever else is going on
	var high := 120.0 + sin(_clock * 0.7 + _swerve) * 45.0
	var side := (row + sin(_clock * 0.9 + _swerve) * 40.0) * way
	for b: float in Island.BRIDGES:
		if absf(at - b) < 500.0:
			high = minf(high, 125.0)
			side = clampf(side, -45.0, 45.0)
	var want := (island.in_canyon(at, high, side) - fm.pos).normalized()
	var pace := 250.0
	if foe and not foe.crashed:
		var to := foe.pos - fm.pos
		var gap := (island.canyon_spot(foe.pos, metres) - metres) * way      # how far you are ahead of it
		if hunting:
			pace = clampf(foe.speed + (gap - HUNT[level][0]) * 0.12, 170.0, HUNT[level][1])
			_take_aim(fm, foe, to, dt)
			var lead := Bullets.lead_point(fm.pos, fm.vel, foe.pos, foe.vel, foe.turn_push() * skill.predict)
			if to.length() < HUNT[level][2] and lead.is_finite() and (-fm.basis.z).angle_to(lead - fm.pos) < deg_to_rad(9.0) and _clear(fm, (lead - fm.pos).normalized(), ground):
				want = (lead - fm.pos).normalized()
				want = (want + fm.basis.x * sin(_clock * 1.3) * deg_to_rad(skill.wobble)).normalized()
				_shoot(fm, lead, to.length(), dt)
		else:
			# keeps ahead of you, but lets you come close if you fly well
			pace = clampf(262.0 + (900.0 + gap) * 0.05, 215.0, 292.0)
			if threat and threat.pos.distance_to(fm.pos) < 1100.0:
				want_flares = fmod(_clock, 1.6) < 0.3 and skill.flares > 0.6
	fm.throttle = clampf(0.75 + (pace - fm.speed) * 0.03, 0.05, 1.0)
	fm.airbrake = fm.speed > pace + 45.0
	fm.gear_down = false
	if _aim == Vector3.ZERO:
		_aim = want
	var before := _aim
	_aim = _aim.slerp(want, 1.0 - exp(-dt / 0.10)).normalized()
	_aim_rate = AimPilot.swing(before, _aim, _aim_rate, dt, 0.25)
	var s := AimPilot.steer(fm, _aim, _aim_rate)
	fm.in_pitch = clampf(s.x, -0.7, 1.0)
	fm.in_roll = s.y
	fm.in_yaw = s.z


func _take_aim(_fm: FlightModel, _foe: FlightModel, to: Vector3, _dt: float) -> void:
	want_missile = locked and _missile_rest <= 0.0 and to.length() > 350.0 and to.length() < 2500.0


## Room to fly this way for a moment.
func _clear(fm: FlightModel, dir: Vector3, ground: Callable) -> bool:
	for t: float in [0.5, 1.0, 1.6]:
		var p := fm.pos + dir * fm.speed * t
		if p.y < float(ground.call(p).height) + 30.0:
			return false
	return true
