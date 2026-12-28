class_name BotPilot
extends RefCounted
## The computer pilot's brain. It flies the same jet by the same rules as the player,
## using only the stick, throttle and trigger.

const LEVELS := [
	# pull: how hard it dares to turn. lag: slow reactions. wobble: aiming error in degrees.
	{"name": "Easy", "pull": 0.50, "lag": 0.7, "wobble": 1.0, "range": 500.0, "burst": 0.4, "rest": 2.2, "evade": 0.35, "predict": 0.0, "flares": 0.45, "missile_rest": 22.0},
	{"name": "Normal", "pull": 0.75, "lag": 0.45, "wobble": 0.3, "range": 600.0, "burst": 0.7, "rest": 1.2, "evade": 0.75, "predict": 0.92, "flares": 0.75, "missile_rest": 14.0},
	{"name": "Hard", "pull": 1.0, "lag": 0.18, "wobble": 0.25, "range": 700.0, "burst": 0.9, "rest": 0.5, "evade": 1.0, "predict": 1.0, "flares": 0.95, "missile_rest": 9.0},
]

var skill: Dictionary = LEVELS[1]
var mode := "patrol"
var trigger := false
var threat: Missiles.Missile           # missile chasing this jet
var locked := false                    # own seeker has a lock
var want_missile := false
var want_flares := false
var _missile_rest := 6.0
var _known_threat: Missiles.Missile
var _sees_threat := false
var _threat_delay := 0.0
var ace := false                       # knows the air show moves too
var leaving := false                   # has had enough: flies out to sea
var _ace_rest := 6.0
var empty := false                     # no ammo left: break away until reloaded
var _aim := Vector3.ZERO
var _aim_rate := Vector3.ZERO
var _seen_vel := Vector3.ZERO
var _clock := 0.0
var _burst_left := 0.0
var _rest_left := 0.0
var _jink := 1.0
var _jink_left := 0.0
var _will_evade := true
var _extend_left := 0.0


func reset(level: int) -> void:
	skill = LEVELS[level]
	_aim = Vector3.ZERO
	_aim_rate = Vector3.ZERO
	mode = "patrol"
	trigger = false
	threat = null
	_known_threat = null
	_missile_rest = 6.0
	_extend_left = 0.0


## foe may be null. ground.call(pos) gives the land height.
func fly(fm: FlightModel, foe: FlightModel, ground: Callable, dt: float) -> void:
	_clock += dt
	_missile_rest -= dt
	trigger = false
	want_missile = false
	want_flares = false
	fm.boost_wish = false
	if ace and _show_off(fm, foe, dt):
		return
	var want := _choose(fm, foe, dt)
	if leaving:
		mode = "leave"
		fm.throttle = 0.85
		var sea := Vector3(1.0, 0.0, -0.35).normalized()
		want = (sea + Vector3.UP * clampf((1200.0 - fm.pos.y) / 1500.0, -0.2, 0.3)).normalized()
		trigger = false
		want_missile = false
	var climb := _danger(fm, ground)
	if climb > 0.0:
		mode = "avoid ground"
		var level := Vector3(fm.vel.x, 0, fm.vel.z).normalized()
		want = (level + Vector3.UP * lerpf(0.4, 2.5, climb)).normalized()
		_aim = want                                # no slow reactions near the ground
		fm.throttle = 1.0
	if _aim == Vector3.ZERO:
		_aim = -fm.basis.z
	var before := _aim
	var delay: float = skill.lag * 0.35
	var ahead: Vector3 = _aim_rate * delay * skill.predict     # good pilots anticipate a steady turn
	if ahead.length() > 0.0001:
		want = want.rotated(ahead.normalized(), ahead.length())
	_aim = _aim.slerp(want, 1.0 - exp(-dt / delay)).normalized() if _aim.angle_to(want) < 3.0 else want
	_aim_rate = AimPilot.swing(before, _aim, _aim_rate, dt, 0.25)
	var s := AimPilot.steer(fm, _aim, _aim_rate)
	var pull: float = 1.0 if climb > 0.0 else skill.pull
	# coming back around after a pass, even a cautious pilot pulls hard
	if (-fm.basis.z).angle_to(_aim) > deg_to_rad(40.0):
		pull = maxf(pull, 0.8)
	fm.in_pitch = clampf(s.x, -0.6, pull)
	fm.in_roll = s.y
	fm.in_yaw = s.z
	fm.gear_down = false


## An ace rolls away from missiles, and stands on the brakes when you are close behind.
func _show_off(fm: FlightModel, foe: FlightModel, dt: float) -> bool:
	if fm.stunt:
		return true
	_ace_rest -= dt
	if leaving or _ace_rest > 0.0 or foe == null or foe.crashed:
		return false
	var move := ""
	if threat and threat.pos.distance_to(fm.pos) < 1300.0:
		move = "roll_left" if randf() < 0.5 else "roll_right"
	else:
		var to := foe.pos - fm.pos
		if to.length() < 420.0 and to.normalized().dot(-fm.basis.z) < -0.8 and (-foe.basis.z).dot(-to.normalized()) > 0.95:
			move = "cobra"
	if move == "" or Stunt.refuse(fm, move) != "" or _danger(fm, fm.ground) > 0.0:
		return false
	_ace_rest = [16.0, 11.0, 7.0][LEVELS.find(skill)] if skill in LEVELS else 11.0
	Stunt.start(fm, move)
	return true


## 0 when safe, up to 1 when it must pull up right now.
func _danger(fm: FlightModel, ground: Callable) -> float:
	var worst := 0.0
	for t: float in [1.0, 2.5, 4.0, 6.0, 8.0]:
		var p := fm.pos + fm.vel * t
		var spare: float = p.y - float(ground.call(p).height)
		var need := 120.0 + fm.speed * 0.25
		if spare < need:
			worst = maxf(worst, clampf((need - spare) / 350.0 + (8.0 - t) * 0.08, 0.05, 1.0))
	return worst


func _choose(fm: FlightModel, foe: FlightModel, dt: float) -> Vector3:
	var forward := fm.vel.normalized()
	if foe == null or foe.crashed:
		mode = "patrol"
		fm.throttle = 0.75
		var flat := Vector3(forward.x, 0, forward.z).normalized()
		flat = flat.rotated(Vector3.UP, 0.12)      # wide gentle circle
		return (flat + Vector3.UP * clampf((1600.0 - fm.pos.y) / 1500.0, -0.3, 0.3)).normalized()

	var to := foe.pos - fm.pos
	var dist := to.length()
	var dir := to / maxf(dist, 1.0)
	var behind_me := dir.dot(-fm.basis.z) < -0.2
	var aimed_at_me := (-foe.basis.z).dot(-dir) > cos(deg_to_rad(30.0))

	var dodge := _dodge_missile(fm, forward, dt)
	if dodge != Vector3.ZERO:
		return dodge

	# too slow to fight: unload and get speed back
	_extend_left -= dt
	if fm.indicated_speed() < 120.0:
		_extend_left = 3.0
	if _extend_left > 0.0 and dist > 250.0:
		mode = "regain speed"
		fm.throttle = 1.0
		return (Vector3(forward.x, 0, forward.z).normalized() + Vector3.DOWN * 0.18).normalized()

	# someone is on my tail: turn hard across their nose, changing direction now and then
	if behind_me and aimed_at_me and dist < 1600.0:
		_jink_left -= dt
		if _jink_left <= 0.0:
			_jink_left = randf_range(2.5, 5.0)
			_will_evade = randf() < skill.evade
			_jink = signf(dir.dot(fm.vel.cross(Vector3.UP))) if randf() < 0.7 else -_jink
			if _jink == 0.0:
				_jink = 1.0
		if _will_evade:
			mode = "evade"
			fm.throttle = 1.0
			var side := forward.cross(Vector3.UP).normalized() * _jink
			return (side + forward * 0.25 + Vector3.DOWN * 0.22).normalized()

	if empty:
		mode = "break away"
		fm.throttle = 1.0
		return (Vector3(-dir.x, 0, -dir.z).normalized() + Vector3.UP * 0.1).normalized()

	mode = "attack"
	_seen_vel = _seen_vel.lerp(foe.vel, 1.0 - exp(-dt / skill.lag))
	var lead := Bullets.lead_point(fm.pos, fm.vel, foe.pos, _seen_vel + foe.turn_push() * skill.lag * skill.predict, foe.turn_push() * skill.predict)
	if not lead.is_finite():               # no shot can reach it now
		lead = foe.pos
	var aim := (lead - fm.pos).normalized()
	if dist > 1500.0:
		aim = dir
		# hurry only when pointing the right way and not already very fast
		fm.throttle = clampf(1.0 - (fm.indicated_speed() - 300.0) * 0.01, 0.6, 1.0)
		# somebody is running away at great speed: go after them
		if foe.speed > 400.0 and dist > 2200.0 and dir.dot(-fm.basis.z) > 0.94 and dir.dot(foe.vel) > foe.speed * 0.5 and fm.speed < foe.speed + 40.0:
			fm.throttle = 1.0
			fm.boost_wish = true
	else:
		# match speed so it does not fly past
		var closing := (fm.vel - foe.vel).dot(dir)
		var wanted := clampf((dist - 280.0) * 0.12, -30.0, 90.0)
		fm.throttle = clampf(0.80 + (wanted - closing) * 0.012, 0.1, 1.0)
	fm.airbrake = dist < 400.0 and (fm.vel - foe.vel).dot(dir) > 60.0
	# in a turning fight, hold the speed that turns tightest instead of racing past
	var turning := (-fm.basis.z).angle_to(dir) > deg_to_rad(25.0)
	if turning:
		var over := fm.indicated_speed() - lerpf(240.0, 195.0, skill.evade)
		fm.throttle = clampf(0.9 - over * 0.02, 0.1, 1.0)
		fm.airbrake = over > 50.0
	# do not ram
	if dist < 260.0 and (fm.vel - foe.vel).dot(dir) > 40.0:
		mode = "avoid crash"
		return (forward + fm.basis.y * 0.5).normalized()

	var error := deg_to_rad(skill.wobble)
	aim = (aim + fm.basis.x * sin(_clock * 1.3) * error + fm.basis.y * cos(_clock * 1.9) * error).normalized()
	_shoot(fm, lead, dist, dt)
	want_missile = locked and _missile_rest <= 0.0 and dist > 600.0 and dist < 3500.0
	return aim


func missile_away() -> void:
	_missile_rest = skill.missile_rest * randf_range(0.8, 1.3)


## Cool the engine, turn across the missile's path and throw flares.
func _dodge_missile(fm: FlightModel, forward: Vector3, dt: float) -> Vector3:
	if threat == null:
		_known_threat = null
		return Vector3.ZERO
	if threat != _known_threat:
		_known_threat = threat
		_sees_threat = randf() < skill.flares     # weaker pilots often miss the danger
		_threat_delay = skill.lag * randf_range(0.8, 2.0)
	_threat_delay -= dt
	if not _sees_threat or _threat_delay > 0.0:
		return Vector3.ZERO
	mode = "dodge missile"
	fm.throttle = 0.45
	var to := threat.pos - fm.pos
	want_flares = to.length() < 2200.0 and fmod(_clock, 0.8) < 0.3
	var across := to.cross(Vector3.UP).normalized()
	if across.dot(forward) < 0.0:
		across = -across
	return (across + Vector3.DOWN * 0.15).normalized()


func _shoot(fm: FlightModel, lead: Vector3, dist: float, dt: float) -> void:
	_rest_left -= dt
	var off := (-fm.basis.z).angle_to(lead - fm.pos)
	var close_enough: bool = dist < skill.range
	if close_enough and off < maxf(0.012, 7.0 / dist) and _rest_left <= 0.0 and _burst_left <= 0.0:
		_burst_left = skill.burst
	if _burst_left > 0.0:
		_burst_left -= dt
		trigger = close_enough and off < 0.06
		if _burst_left <= 0.0:
			_rest_left = skill.rest
