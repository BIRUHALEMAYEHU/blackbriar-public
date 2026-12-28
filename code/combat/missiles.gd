class_name Missiles
extends Node3D
## Heat-seeking missiles and the flares that fool them.
## A missile burns for three seconds, then coasts and slows, so long shots can be outrun.

signal burst(at: Vector3, target: Jet, shooter: Node3D, miss: float)
signal launched(m: Missile)
signal lost(m: Missile)                # fooled by a flare, or the target got out of its view
signal ended(m: Missile)
signal flare_dropped(jet: Jet)
signal dodged(jet: Jet, m: Missile)    # thrown off by an air show move

const BURN := 3.0
const PUSH := 215.0                   # m/s² while burning
const DRAG := 0.000105
const MAX_G := 32.0
const LIFE := 16.0
const ARM_TIME := 0.5
const FUZE := 8.0                     # explodes this close, in metres
const SEEKER_CONE := 50.0             # degrees off its nose before it loses you
const LOCK_CONE := 18.0
const LOCK_RANGE := 3300.0            # against a normal engine seen from behind
const MAX_LOCK := 6000.0
const FLARE_LIFE := 3.5
const DODGE := 1.25                   # seconds before the hit that an air show move still throws it off
const TOO_LATE := 0.12


class Missile:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var target: Jet                    # null once fooled or lost
	var flare: Flare
	var shooter: Node3D                # a Jet or a GroundTarget
	var judged := {}                   # flares it has already looked at
	var closest := 1e9
	var hunted: Jet                    # who it was first fired at
	var serial := 0
	var remote := false                # flown on another PC, only shown here
	var told_lost := false
	var practice := false              # a harmless one, for the flying school


class Flare:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0


var flying: Array[Missile] = []
var flares: Array[Flare] = []
var jets: Array = []
var effects: Effects
var ground: Callable
var clear_view: Callable
var to_sun := Vector3.ZERO
var _serial := 0
var _mesh := MultiMesh.new()


func _ready() -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.03
	body.bottom_radius = 0.075
	body.height = 2.9
	body.radial_segments = 8
	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.mesh = body
	_mesh.instance_count = 64
	_mesh.visible_instance_count = 0
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.75, 0.75, 0.75)
	var show := MultiMeshInstance3D.new()
	show.multimesh = _mesh
	show.material_override = paint
	show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	show.custom_aabb = AABB(Vector3.ONE * -40000.0, Vector3.ONE * 80000.0)
	add_child(show)


func clear() -> void:
	for m in flying:
		if effects:
			effects.end_trail(m)
	flying.clear()
	flares.clear()
	for jet: Jet in jets:
		jet.threat = null


# --- heat ---

## How hot a jet looks from somewhere. About 1 from behind at full normal power.
static func heat(fm: FlightModel, from: Vector3) -> float:
	var glow := lerpf(0.35, 1.0, clampf(fm.power / FlightModel.AB_DETENT, 0.0, 1.0))
	if fm.afterburner():
		glow += 2.0 * clampf((fm.power - FlightModel.AB_DETENT) / (1.0 - FlightModel.AB_DETENT), 0.0, 1.0)
	glow += 1.5 * fm.boost
	if fm.thrust_factor <= 0.0:
		glow = 0.15
	var behind := (from - fm.pos).normalized().dot(fm.basis.z)
	return glow * lerpf(0.35, 1.0, behind * 0.5 + 0.5)


func can_lock(me: FlightModel, other: FlightModel, cone := LOCK_CONE) -> bool:
	var to := other.pos - me.pos
	var dist := to.length()
	if (-me.basis.z).angle_to(to) > deg_to_rad(cone):
		return false
	if dist > minf(LOCK_RANGE * sqrt(heat(other, me.pos)), MAX_LOCK):
		return false
	if to_sun != Vector3.ZERO and to.angle_to(to_sun) < deg_to_rad(4.0):
		return false                   # the sun is the hottest thing in the sky
	return not clear_view.is_valid() or clear_view.call(me.pos, other.pos)


# --- launching ---

func launch(shooter: Jet, target: Jet, from: Vector3) -> void:
	launch_from(shooter, target, from, shooter.fm.vel - shooter.fm.basis.z * 25.0)


func launch_from(shooter: Node3D, target: Jet, from: Vector3, velocity: Vector3) -> void:
	var m := Missile.new()
	m.pos = from
	m.vel = velocity
	m.target = target
	m.hunted = target
	m.shooter = shooter
	_serial += 1
	m.serial = _serial
	flying.append(m)
	launched.emit(m)


## A missile that another PC fired.
func show_remote(shooter: Node3D, serial: int, target: Jet, at: Vector3, velocity: Vector3) -> void:
	var m := Missile.new()
	m.pos = at
	m.vel = velocity
	m.target = target
	m.hunted = target
	m.shooter = shooter
	m.serial = serial
	m.remote = true
	flying.append(m)
	launched.emit(m)


func find_remote(shooter: Node3D, serial: int) -> Missile:
	for m in flying:
		if m.remote and m.shooter == shooter and m.serial == serial:
			return m
	return null


## The other PC says this missile no longer has its target.
func lose_remote(m: Missile, to_flare: bool) -> void:
	m.target = null
	var nearest := 2000.0
	if to_flare:
		for f in flares:
			if f.pos.distance_to(m.pos) < nearest:
				nearest = f.pos.distance_to(m.pos)
				m.flare = f


func end_remote(m: Missile) -> void:
	if effects:
		effects.end_trail(m)
	flying.erase(m)


## Forget everything about a jet that has left.
func forget(jet: Jet) -> void:
	for i in range(flying.size() - 1, -1, -1):
		var m := flying[i]
		if m.shooter == jet:
			end_remote(m)
		elif m.target == jet:
			m.target = null


func drop_flares(jet: Jet) -> void:
	for side: float in [-1.0, 1.0]:
		var f := Flare.new()
		f.pos = jet.fm.pos + jet.fm.basis * Vector3(side * 0.8, -0.6, 4.5)
		f.vel = jet.fm.vel + jet.fm.basis * Vector3(side * 22.0, -28.0, 12.0)
		flares.append(f)
	flare_dropped.emit(jet)


# --- flying ---

func step(dt: float) -> void:
	for i in range(flares.size() - 1, -1, -1):
		var f := flares[i]
		f.age += dt
		f.vel -= f.vel * minf(f.vel.length() * 0.006 * dt, 0.5)
		f.vel.y -= FlightModel.G * dt
		f.pos += f.vel * dt
		if f.age > FLARE_LIFE:
			flares.remove_at(i)
		elif effects:
			effects.puff(f.pos, Color(3.2, 2.7, 1.9, 1.0), 0.09, 3.2, 3.6)
			effects.trail(f, f.pos, Color(0.75, 0.75, 0.75, 0.45), 1.8, 0.8, 4.0, 7.0)
	for i in range(flying.size() - 1, -1, -1):
		var m := flying[i]
		var alive := true
		var left := dt
		while alive and left > 0.0:
			alive = _fly(m, minf(left, 1.0 / 120.0))
			left -= 1.0 / 120.0
		if m.target == null and not m.told_lost:
			m.told_lost = true
			lost.emit(m)
		if alive and effects:
			if m.age < BURN:
				effects.puff(m.pos - m.vel.normalized() * 1.8, Color(3.0, 1.9, 0.8, 1.0), 0.06, 1.1, 1.3)
			effects.trail(m, m.pos, Color(0.85, 0.85, 0.86, 0.55 if m.age < BURN else 0.14), 3.6, 0.8, 5.5, 14.0)
		if not alive:
			if effects:
				effects.end_trail(m)
			flying.remove_at(i)
			ended.emit(m)
	_find_threats()
	_draw_missiles()


## Returns false when the missile is finished.
func _fly(m: Missile, dt: float) -> bool:
	m.age += dt
	var speed := maxf(m.vel.length(), 1.0)
	var dir := m.vel / speed
	var air := FlightModel.air_density(m.pos.y) / 1.225
	var turn := Vector3.UP * FlightModel.G
	_check_stunt(m)
	if not m.remote:
		_check_flares(m, dir)

	var goal := Vector3.INF
	var goal_vel := Vector3.ZERO
	if m.flare:
		goal = m.flare.pos
		goal_vel = m.flare.vel
		if m.flare.age > FLARE_LIFE:
			m.flare = null
			goal = Vector3.INF
	elif m.target:
		goal = m.target.fm.pos
		goal_vel = m.target.fm.vel
		if m.target.fm.crashed:
			m.target = null
			goal = Vector3.INF
	var to := Vector3.ZERO
	if goal != Vector3.INF:
		to = goal - m.pos
		if m.age > ARM_TIME and dir.angle_to(to) > deg_to_rad(SEEKER_CONE):
			# it went past, or you turned out of its view
			if m.closest < FUZE * 1.5 and m.target and not m.remote:
				return _explode(m, m.closest)
			if not m.remote:
				m.target = null
				m.flare = null
		elif m.age > 0.25:
			# steer against the drift of the target across the seeker
			var rel := goal_vel - m.vel
			var drift := to.cross(rel) / maxf(to.length_squared(), 1.0)
			turn += drift.cross(dir) * 4.0 * maxf(-rel.dot(to.normalized()), 200.0)
	turn -= dir * turn.dot(dir)
	turn = turn.limit_length(MAX_G * FlightModel.G * clampf(speed * speed * air / 250000.0, 0.05, 1.0))
	var acc := turn - Vector3.UP * FlightModel.G
	if m.age < BURN:
		acc += dir * PUSH
	acc -= dir * (speed * speed * DRAG * air + turn.length_squared() * 0.0007)   # hard turns cost speed
	var before := m.pos
	m.vel += acc * dt
	m.pos += m.vel * dt

	if m.remote:
		return m.age < LIFE + 1.0         # the PC that fired it says when it ends
	if m.target and m.age > ARM_TIME:
		var start := before - (m.target.fm.pos - m.target.fm.vel * dt)
		var path := (m.pos - m.target.fm.pos) - start
		var near := clampf(-start.dot(path) / maxf(path.length_squared(), 0.001), 0.0, 1.0)
		var miss := (start + path * near).length()
		if miss < FUZE and miss >= m.closest:
			return _explode(m, m.closest)
		m.closest = minf(m.closest, miss)
		if miss < 2.0:
			return _explode(m, miss)
	if ground.is_valid() and m.pos.y < float(ground.call(m.pos).height):
		burst.emit(m.pos, null, m.shooter, 1e9)
		return false
	return m.age < LIFE and not (m.age > BURN and m.vel.length() < 180.0)


func _explode(m: Missile, miss: float) -> bool:
	burst.emit(m.pos, null if m.practice else m.target, m.shooter, miss)
	return false


## Seconds until it hits, as they fly now.
static func hits_in(m: Missile, jet: Jet) -> float:
	var to := jet.fm.pos - m.pos
	var closing := (m.vel - jet.fm.vel).dot(to.normalized())
	return to.length() / closing if closing > 20.0 else 99.0


## A roll, cobra or loop at the last moment is too much for the seeker.
func _check_stunt(m: Missile) -> void:
	if m.target == null or m.target.fm.stunt == null or m.judged.has(m.target.fm.stunt) or not m.target.fm.stunt.dodging():
		return
	var left := hits_in(m, m.target)
	if left > DODGE or left < TOO_LATE:
		return
	var jet := m.target
	m.judged[jet.fm.stunt] = true
	if not m.remote:                       # the PC that fired it decides, and is told
		m.target = null
		m.flare = null
	dodged.emit(jet, m)


## Each flare gets one chance to steal a missile. Cooler jets hide behind flares better.
func _check_flares(m: Missile, dir: Vector3) -> void:
	if m.target == null or m.flare:
		return
	for f in flares:
		if f.age < 0.12 or m.judged.has(f):
			continue
		var to := f.pos - m.pos
		if to.length() > 3500.0 or dir.angle_to(to) > deg_to_rad(25.0):
			continue
		m.judged[f] = true
		# turning across its path swings you away from the flares, so it mixes you up more easily
		var crossing := 1.0 - absf(m.target.fm.vel.normalized().dot(dir))
		var chance := 0.05 * (1.0 + minf(crossing * 5.0, 2.0)) / maxf(heat(m.target.fm, m.pos), 0.1)
		if randf() < clampf(chance, 0.02, 0.6):
			m.flare = f
			m.target = null
			return


func _find_threats() -> void:
	for jet: Jet in jets:
		jet.threat = null
		var nearest := 6000.0
		for m in flying:
			if m.target == jet:
				var dist := m.pos.distance_to(jet.fm.pos)
				if dist < nearest:
					nearest = dist
					jet.threat = m


func _draw_missiles() -> void:
	var n := mini(flying.size(), _mesh.instance_count)
	for i in n:
		var d := flying[i].vel.normalized()
		var side := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
		_mesh.set_instance_transform(i, Transform3D(Basis(side, d, side.cross(d)), flying[i].pos))
	_mesh.visible_instance_count = n
