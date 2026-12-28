class_name Bullets
extends Node3D
## Every cannon round in the air. Rounds fall, slow down and take time to arrive.
## Each one simulated here stands for two real rounds, to keep it light.

signal struck(target: Node3D, shooter: Node3D, spot: Vector3, part: String)
signal hit_ground(target: GroundTarget, shooter: Node3D, spot: Vector3)     # target is null for bare earth

const MUZZLE := 1030.0
const LIFE := 2.0
const DRAG := 0.00033
const MAX := 400
const DAMAGE := 0.20
const PADDING := 0.45             # makes hits slightly generous

var targets: Array = []           # jets that can be hit
var ground_targets: Array[GroundTarget] = []
var land: Callable                # land.call(x, z) -> height. Unset: rounds ignore the ground
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _age := PackedFloat32Array()
var _from: Array = []
var _mesh := MultiMesh.new()
var _where := PackedVector3Array()
var _near := 0.0


func _ready() -> void:
	var streak := BoxMesh.new()
	streak.size = Vector3(0.09, 0.09, 1.0)
	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.mesh = streak
	_mesh.instance_count = MAX
	_mesh.visible_instance_count = 0
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.72, 0.35)
	glow.disable_fog = true
	var show := MultiMeshInstance3D.new()
	show.multimesh = _mesh
	show.material_override = glow
	show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	show.custom_aabb = AABB(Vector3.ONE * -40000.0, Vector3.ONE * 80000.0)
	add_child(show)


func clear() -> void:
	_pos.clear()
	_vel.clear()
	_age.clear()
	_from.clear()


func fire(shooter: Node3D, at: Vector3, velocity: Vector3, early: float) -> void:
	if _pos.size() >= MAX:
		return
	_pos.append(at + velocity * early)
	_vel.append(velocity)
	_age.append(early)
	_from.append(shooter)


## Where to point so rounds meet a moving target. Allows for both jets moving,
## the round slowing down, and its fall.
static func lead_point(from: Vector3, from_vel: Vector3, target: Vector3, target_vel: Vector3, target_turn := Vector3.ZERO) -> Vector3:
	var t := from.distance_to(target) / MUZZLE
	var path := target - from
	for i in 5:
		var speed := (from_vel + path.normalized() * MUZZLE).length()
		var x := DRAG * speed * t
		var kept := log(1.0 + x) / maxf(x, 0.0001)     # share of its speed kept on average
		path = target + target_vel * t + target_turn * 0.5 * t * t + Vector3.UP * 0.5 * FlightModel.G * t * t * kept - from - from_vel * t * kept
		t = path.length() / (MUZZLE * kept)
	return from + path


func step(dt: float) -> void:
	if _pos.is_empty():
		return
	_where.clear()
	for jet: Node3D in targets:
		_where.append(jet.fm.pos if not jet.fm.crashed else Vector3.INF)
	_near = pow(25.0 + 2200.0 * dt, 2.0)        # rounds further than this cannot touch a jet this frame
	var i := 0
	while i < _pos.size():
		var a := _pos[i]
		var v := _vel[i]
		v -= v * (v.length() * DRAG * dt)
		v.y -= FlightModel.G * dt
		var b := a + v * dt
		_age[i] += dt
		# rounds from another PC are only for show: that PC decides what they hit
		if _age[i] > LIFE or (not _from[i].remote and _touches_jet(a, b, dt, _from[i])) or (land.is_valid() and _touches_ground(a, b, _from[i])):
			var last := _pos.size() - 1    # fill the gap with the last round
			_pos[i] = _pos[last]
			_vel[i] = _vel[last]
			_age[i] = _age[last]
			_from[i] = _from[last]
			_pos.resize(last)
			_vel.resize(last)
			_age.resize(last)
			_from.resize(last)
			continue
		_pos[i] = b
		_vel[i] = v
		i += 1


func _touches_ground(a: Vector3, b: Vector3, shooter: Node3D) -> bool:
	if b.y > 3000.0:
		return false
	var y: float = maxf(land.call(b.x, b.z), 0.0)
	if b.y > y + 40.0:
		return false
	if not shooter.remote:
		for t in ground_targets:
			if not t.dead and not shooter.is_friend(t) and Vector2(t.position.x - b.x, t.position.z - b.z).length_squared() < 1600.0 and t.crossed_by(a, b):
				hit_ground.emit(t, shooter, b)
				return true
	if b.y < y:
		hit_ground.emit(null, shooter, Vector3(b.x, y, b.z))
		return true
	return false


func _touches_jet(a: Vector3, b: Vector3, dt: float, shooter: Node3D) -> bool:
	for k in _where.size():
		if _where[k].distance_squared_to(b) > _near:
			continue
		var jet: Node3D = targets[k]
		if jet.fm.crashed or shooter.is_friend(jet):
			continue
		var fm: FlightModel = jet.fm
		var size: Vector3 = jet.kind.size    # the hit shape is an F-16's, stretched
		var reach := 11.0 * size.z
		# work in the target's own space, so its movement is included
		var start := a - (fm.pos - fm.vel * dt)
		var end := b - fm.pos
		var path := end - start
		var length := path.length()
		var near := clampf(-start.dot(path) / maxf(length * length, 0.001), 0.0, 1.0)
		if (start + path * near).length_squared() > pow(10.0 * size.z, 2.0):
			continue
		var into := fm.basis.transposed()
		var from := clampf(near - reach / maxf(length, 0.1), 0.0, 1.0)
		var to := clampf(near + reach / maxf(length, 0.1), 0.0, 1.0)
		var count := int(length * (to - from) / 0.5) + 1
		for s in count + 1:
			var p := into * (start + path * lerpf(from, to, float(s) / count))
			if inside_jet(p / size, PADDING + shooter.hit_help):
				struck.emit(jet, shooter, fm.pos + fm.basis * p, Damage.part_at(p / size))
				return true
	return false


static func inside_jet(p: Vector3, pad := PADDING) -> bool:
	if p.z > -8.4 - pad and p.z < 6.3 + pad:
		var wide := 1.0 if p.z > -3.0 else 0.6
		if absf(p.x) < wide + pad and p.y > -1.1 - pad and p.y < 0.9 + pad:
			return true
	# wing: swept front edge, straight back edge
	var x := absf(p.x)
	if x < 4.75 + pad and absf(p.y) < 0.12 + pad:
		if p.z > -1.75 + maxf(x - 0.85, 0.0) * 0.83 - pad and p.z < 2.6 + pad:
			return true
	return x < 0.12 + pad and p.y > 0.0 and p.y < 3.2 and p.z > 2.0 + p.y * 0.8 and p.z < 6.0


func draw_rounds() -> void:
	var n := 0
	for i in _pos.size():
		if _age[i] < 0.012:
			continue
		var dir := _vel[i].normalized()
		var side := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
		var length := minf(16.0, _age[i] * 900.0)
		_mesh.set_instance_transform(n, Transform3D(Basis(side, dir.cross(side), dir * length), _pos[i]))
		n += 1
	_mesh.visible_instance_count = n


func count() -> int:
	return _pos.size()
