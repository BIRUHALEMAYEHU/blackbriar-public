class_name Fighter
extends RefCounted
## A soldier run by the computer: runs from cover to cover, ducks, leans out, fires short bursts.

enum { MOVE, HIDE, PEEK }
## error: how far shots stray, radians. slow: seconds from seeing you to shooting. brave: share of the time spent up.
const SKILL := [
	{"error": 0.050, "slow": 1.3, "hurt": 9.0, "brave": 0.8},
	{"error": 0.033, "slow": 0.8, "hurt": 13.0, "brave": 1.0},
	{"error": 0.022, "slow": 0.45, "hurt": 18.0, "brave": 1.25},
]
const RUN := 5.4
const WALK := 1.5

var war: FootWar
var team := 2
var called := ""
var pilot := false                     # follows, does not fight
var pos := Vector3.ZERO
var yaw := 0.0
var tilt := 0.0
var health := 100.0
var dead := false
var gone := 0.0                        # seconds since he fell
var skill: Dictionary = SKILL[1]
# how he looks
var number := randf()
var stride := 0.0
var vel := Vector3.ZERO
var heading := 0.0                      # which way he moves compared with where he looks
var kick := 0.0                        # the gun jumping after a shot
var go := 0.0
var down := 0.0
var lowered := 1.0
# what he is doing
var state := HIDE
var goal := Vector3.ZERO               # fight around here
var grip := 16.0                       # and at most this far from it
var pushing := false                   # works his way to the goal, cover by cover
var awake := true                      # has noticed the fight
var beat: Array[Vector3] = []          # places he walks between while he has not
var notice := 0.0
var target: Object
var cover: Arena.Cover
var pressed := 0.0                     # bullets close by keep his head down
var wait := 0.0
var _path := PackedVector3Array()
var _look := randf() * 0.3
var _warm := 0.0                       # seconds the target has been in view
var _seen_at := Vector3.INF
var _shots := 0
var _gap := 0.0
var _walked := 0.0
var _was := Vector3.INF


func eye() -> Vector3:
	return pos + Vector3.UP * lerpf(1.60, 1.02, down)


func chest() -> Vector3:
	return pos + Vector3.UP * lerpf(1.25, 0.78, down)


func tall() -> float:
	return lerpf(1.80, 1.22, down)


func facing() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


func leave_cover() -> void:
	if cover:
		cover.user = null
		cover = null


## Lets go of everyone else, so that nobody is kept in memory after the fight.
func forget() -> void:
	leave_cover()
	target = null


func fall() -> void:
	dead = true
	gone = 0.0
	go = 0.0
	forget()


func get_up() -> void:
	dead = false
	down = 1.0
	_was = Vector3.INF
	health = 100.0
	pressed = 0.0
	state = HIDE
	wait = 0.5
	_path.clear()


func wake() -> void:
	awake = true
	_path.clear()
	state = HIDE
	wait = randf_range(0.2, 1.5)


func step(dt: float) -> void:
	if dead:
		gone += dt
		return
	_think(dt)
	_legs(dt)


## Metres for one stride (two steps) at this speed. The same as in soldier.gdshader.
static func stride_length(quick: float) -> float:
	return lerpf(1.30, 2.80, clampf((quick - 0.28) / 0.72, 0.0, 1.0)) * maxf(smoothstep(0.02, 0.25, quick), 0.2)


## The legs follow what the body really did: speed and direction come from the ground covered.
func _legs(dt: float) -> void:
	kick = maxf(kick - dt * 9.0 * maxf(kick, 0.02), 0.0)
	var moved := pos - _was if _was != Vector3.INF else Vector3.ZERO
	_was = pos
	moved.y = 0.0
	if moved.length() > 1.5 or dt <= 0.0:      # put somewhere else
		moved = Vector3.ZERO
	vel = vel.lerp(moved / maxf(dt, 0.001), 1.0 - exp(-dt * 14.0))
	var speed := vel.length()
	go = clampf(speed / RUN, 0.0, 1.0)
	if speed > 0.15:
		heading = lerp_angle(heading, angle_difference(yaw, atan2(-vel.x, -vel.z)), 1.0 - exp(-dt * 12.0))
	stride = fmod(stride + speed * dt * TAU / stride_length(go), TAU)


func _think(dt: float) -> void:
	pressed = maxf(pressed - dt * 0.7, 0.0)
	if team == 1:
		health = minf(health + dt * 9.0, 100.0)
	if pilot:
		_follow(dt)
		return
	if not awake:
		if team == 2:
			_search(dt)
			_patrol(dt)
		return
	_search(dt)
	match state:
		MOVE:
			_run_on(dt)
		HIDE:
			_hide(dt)
		PEEK:
			_peek(dt)


# --- looking ---

func _search(dt: float) -> void:
	_look -= dt
	if target and target.dead:
		target = null
	if _look > 0.0:
		if target:
			_warm += dt
		return
	_look = randf_range(0.25, 0.4)
	var near: Array = []
	for foe: Object in war.foes_of(team):
		if foe.dead or foe == war.pilot:
			continue
		var gap: float = foe.pos.distance_to(pos)
		if gap < 170.0:
			near.append([gap - (12.0 if foe == target else 0.0), foe])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var before := target
	target = null
	for k in mini(near.size(), 3):
		var foe: Object = near[k][1]
		if not awake and not _would_notice(foe, near[k][0]):
			continue
		if war.arena.clear(eye(), foe.chest()) or war.arena.clear(eye(), foe.eye()):
			if not awake:
				war.bark(self, "hear", 14.0, 0.5)
				notice += _look * clampf(26.0 / maxf(near[k][0], 4.0), 0.35, 4.0)
				yaw = lerp_angle(yaw, atan2(pos.x - foe.pos.x, pos.z - foe.pos.z), 0.3)
				if notice >= 1.0:
					war.alarm(self)
				return
			target = foe
			_seen_at = foe.pos
			war.tell_side(team, foe.pos)
			break
	if not awake:
		notice = maxf(notice - 0.10, 0.0)
	if target != before:
		_warm = 0.0
		if target and before == null:
			war.bark(self, "contact", 11.0, 0.6)


## Before the alarm: is it close enough and in front of him? Crouching makes you hard to see.
func _would_notice(foe: Object, gap: float) -> bool:
	var reach := 20.0 if foe.down > 0.5 else 40.0
	if foe is Trooper and foe.sprinting:
		reach = 60.0
	var to: Vector3 = (foe.pos - pos).normalized()
	return gap < reach and (to.dot(facing()) > 0.35 or gap < 4.0)


# --- moving ---

func walk_to(p: Vector3) -> void:
	_path = war.arena.route(pos, p)
	_walked = 0.0
	state = MOVE


## Follows the path. True when it has arrived.
func advance(dt: float, speed: float) -> bool:
	_walked += dt
	if _path.is_empty() or _walked > 25.0:
		_path.clear()
		return true
	var to := _path[0] - pos
	to.y = 0.0
	var far := to.length()
	var pace := minf(speed, vel.length() + 9.0 * dt + 0.4) * dt      # gathers speed, does not start at a run
	if far <= pace:
		pos = _path[0]
		_path.remove_at(0)
	else:
		pos += to / far * pace
	pos.y = war.arena.land(pos.x, pos.z)
	if far > 0.05:
		turn_to(atan2(-to.x, -to.z), dt * 9.0)
	return _path.is_empty()


## Keeps near a place, for those who only follow.
func trail(spot: Vector3, close: float, speed: float, dt: float) -> void:
	wait -= dt
	if wait <= 0.0:
		wait = 0.6
		if pos.distance_to(spot) > close + 1.0:
			_path = war.arena.route(pos, spot)
			_walked = 0.0
	if pos.distance_to(spot) < close:
		_path.clear()
	advance(dt, speed)


func turn_to(want: float, share: float) -> void:
	yaw = lerp_angle(yaw, want, clampf(share, 0.0, 1.0))


func _face(p: Vector3, dt: float) -> void:
	var to := p - eye()
	turn_to(atan2(-to.x, -to.z), dt * 8.0)
	tilt = lerpf(tilt, atan2(to.y, Vector2(to.x, to.z).length()), clampf(dt * 8.0, 0.0, 1.0))


func _shift(to: Vector3, by: float) -> void:
	if pos.distance_to(to) > 0.05:
		var next := pos.move_toward(to, by)
		pos = Vector3(next.x, war.arena.land(next.x, next.z), next.z)


func _run_on(dt: float) -> void:
	lowered = move_toward(lowered, 1.0, dt * 4.0)
	down = move_toward(down, 0.25 if pressed > 0.5 else 0.0, dt * 4.0)
	tilt = move_toward(tilt, 0.0, dt * 2.0)
	if advance(dt, RUN):
		state = HIDE
		wait = randf_range(0.4, 1.3)
	elif target and pos.distance_to(target.pos) < 9.0 and _warm > 0.3:
		_path.clear()                      # face to face: fight here
		leave_cover()
		_stand_up()


func _hide(dt: float) -> void:
	lowered = move_toward(lowered, 0.7, dt * 3.0)
	down = move_toward(down, 1.0, dt * 4.5)
	if cover:
		_shift(cover.pos, dt * 3.0)
		turn_to(atan2(-cover.way.x, -cover.way.z), dt * 6.0)
	wait -= dt * (0.45 if pressed > 1.0 else 1.0)
	if wait > 0.0:
		return
	if _should_move() and _take_cover():
		return
	if target == null and _seen_at == Vector3.INF:
		wait = randf_range(0.5, 1.5)
		return
	if team == 2 and war.may_throw(self):
		war.throw_grenade(self, eye(), war.lob(eye(), war.player.pos), 3.4)
		wait = 1.5
		return
	_stand_up()


func _stand_up() -> void:
	state = PEEK
	wait = randf_range(1.6, 3.2) * float(skill.brave)
	_shots = randi_range(3, 5)
	_gap = float(skill.slow) * randf_range(0.6, 1.2)


func _should_move() -> bool:
	if cover == null:
		return true
	var far := pos.distance_to(goal)
	if far > grip + 3.0 and not pushing:
		return true
	# the danger has come round to an open side
	var from := war.danger_for(self)
	if from != Vector3.INF:
		var to := from - pos
		to.y = 0.0
		if cover.way.dot(to.normalized()) < 0.2:
			return true
	return randf() < (0.45 if pushing and far > grip else 0.10)


func _take_cover() -> bool:
	var danger := war.danger_for(self)
	if danger == Vector3.INF:
		danger = pos + facing() * 60.0
	var around := goal
	var reach := grip
	if pushing and pos.distance_to(goal) > 24.0:      # a bound of twenty-odd metres at a time
		around = pos.move_toward(goal, 24.0)
		reach = 20.0
	var c := war.arena.find_cover(self, pos, around, reach, danger)
	if c == null or c == cover:
		if pos.distance_to(around) > 6.0 and (cover == null or pushing):
			leave_cover()
			walk_to(war.arena.push(around + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4)), 0.5, 1.8))
			return true
		return false
	leave_cover()
	cover = c
	c.user = self
	walk_to(c.pos)
	if pos.distance_to(c.pos) > 9.0:
		war.bark(self, "moving" if team == 1 else "push", 13.0, 0.35)
	return true


func _peek(dt: float) -> void:
	lowered = move_toward(lowered, 0.0, dt * 5.0)
	down = move_toward(down, 0.0, dt * 5.0)
	if cover:
		_shift(cover.peek, dt * 3.4)
	wait -= dt
	if wait <= 0.0 or pressed > 1.6:
		state = HIDE
		wait = randf_range(0.8, 2.2) / float(skill.brave)
		war.bark(self, "reload" if pressed < 0.5 else "fire", 12.0, 0.25)
		return
	if target == null or target.dead:
		if _seen_at != Vector3.INF:
			_face(_seen_at + Vector3.UP * 1.2, dt)
		return
	_face(target.chest(), dt)
	_gap -= dt
	if _gap > 0.0 or lowered > 0.1:
		return
	_gap = 0.10
	_shots -= 1
	if _shots <= 0:
		_shots = randi_range(3, 5)
		_gap = randf_range(0.45, 1.0)
	_shoot()


func _shoot() -> void:
	var from := pos + Vector3.UP * lerpf(1.42, 0.86, down) + facing() * 0.35
	var aim: Vector3 = target.chest()
	if not war.arena.clear(from, aim):
		aim = target.eye()
	var error := float(skill.error) * lerpf(2.6, 1.0, clampf(_warm / 2.2, 0.0, 1.0))
	if target is Trooper:
		error *= 1.0 + target.vel.length() * 0.10
	aim += target.vel * from.distance_to(aim) / FootWar.BULLET * 0.8      # a little ahead of someone who runs
	var way := (aim - from).normalized()
	way = (way + Vector3(randfn(0, 1), randfn(0, 0.7), randfn(0, 1)) * error).normalized()
	war.shoot(self, from, way, float(skill.hurt) if team == 2 else 22.0, from + facing() * 0.5)
	kick = 0.05
	war.muzzle_flash(from + facing() * 0.65 + Vector3.UP * 0.02)
	war.sound("rifle_far" if pos.distance_to(war.player.pos) > 45.0 else "rifle", from, 0.0, randf_range(0.92, 1.05))


# --- not fighting ---

func _patrol(dt: float) -> void:
	down = move_toward(down, 0.0, dt * 3.0)
	lowered = move_toward(lowered, 1.0 if notice < 0.4 else 0.3, dt * 3.0)
	if notice > 0.15 or beat.is_empty():
		return
	if _path.is_empty():
		wait -= dt
		if wait < 0.0:
			wait = randf_range(2.0, 5.0)
			beat.push_back(beat.pop_front())
			_path = war.arena.route(pos, beat[0])
			_walked = -60.0
	else:
		advance(dt, WALK)


func _follow(dt: float) -> void:
	lowered = 1.0
	var still := goal == Vector3.INF
	down = move_toward(down, 0.8 if still or pressed > 0.3 and go < 0.1 else 0.0, dt * 3.0)
	if still:
		return
	trail(goal, 2.5, RUN, dt)
