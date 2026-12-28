class_name Parachutes
extends Node3D
## Pilots who get out of a dying jet and float down.

const FALL := 6.5                      # metres a second under an open parachute
const OPENS := 1.6                     # seconds after leaving the jet
const GONE := 100.0
const WATCH := 7.0                     # seconds you see yourself float before you are down there
static var _canopy: ArrayMesh
static var _pilot: ArrayMesh


class Chute:
	var node := Node3D.new()
	var dome := MeshInstance3D.new()
	var vel := Vector3.ZERO
	var age := 0.0
	var landed := -1.0                 # seconds since touching down
	var jet: Jet


var list: Array[Chute] = []
var mine: Chute                        # the player's own, while it is worth watching
var ground: Callable
var _paint: Material


func setup(paint: Material, land: Callable) -> void:
	_paint = paint
	ground = land
	if _canopy == null:
		_build()


static func _build() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(0.55, 0.55, 0.52)
	var orange := Color(0.60, 0.17, 0.02)
	var spot := func(ring: int, k: int) -> Vector3:
		var up := PI * 0.5 * ring / 5.0
		return Vector3(cos(TAU * k / 16.0) * cos(up) * 3.6, 6.0 + sin(up) * 2.3, sin(TAU * k / 16.0) * cos(up) * 3.6)
	for ring in 5:
		for k in 16:
			var a: Vector3 = spot.call(ring, k)
			var b: Vector3 = spot.call(ring, k + 1)
			var c: Vector3 = spot.call(ring + 1, k)
			var d: Vector3 = spot.call(ring + 1, k + 1)
			for turned in 2:           # seen from above and from inside
				for p: Vector3 in ([a, c, b, b, c, d] if turned == 0 else [a, b, c, b, d, c]):
					st.set_color(white if (k / 2) % 2 == 0 else orange)
					var n := (p - Vector3(0, 5.0, 0)).normalized()
					st.set_normal(n if turned == 0 else -n)
					st.add_vertex(p)
	for k in 8:
		var top: Vector3 = spot.call(0, k * 2)
		var low := Vector3(signf(top.x) * 0.18, 1.5, 0)
		var c := CylinderMesh.new()
		c.top_radius = 0.02
		c.bottom_radius = 0.02
		c.height = top.distance_to(low)
		c.radial_segments = 3
		c.rings = 1
		GroundTarget._paint(st, c, Transform3D(Basis(Quaternion(Vector3.UP, (top - low).normalized())), (top + low) * 0.5), white * 0.8)
	_canopy = st.commit()
	var man := SurfaceTool.new()
	man.begin(Mesh.PRIMITIVE_TRIANGLES)
	var suit := Color(0.09, 0.10, 0.05)
	for part: Array in [[Vector3(0.40, 0.62, 0.28), Vector3(0, 1.15, 0), suit], [Vector3(0.28, 0.30, 0.30), Vector3(0, 1.62, 0), white], [Vector3(0.24, 0.12, 0.05), Vector3(0, 1.62, -0.15), Color(0.02, 0.02, 0.02)],
			[Vector3(0.16, 0.86, 0.18), Vector3(-0.11, 0.43, 0), suit], [Vector3(0.16, 0.86, 0.18), Vector3(0.11, 0.43, 0), suit], [Vector3(0.11, 0.60, 0.12), Vector3(-0.26, 1.55, 0), suit], [Vector3(0.11, 0.60, 0.12), Vector3(0.26, 1.55, 0), suit]]:
		GroundTarget._box(man, part[0], part[1], part[2])
	_pilot = man.commit()


static func canopy() -> ArrayMesh:
	if _canopy == null:
		_build()
	return _canopy


func clear() -> void:
	for c in list:
		c.node.queue_free()
	list.clear()
	mine = null


## Out they go, if there is time: not after an explosion, and not when already on the ground.
func leave(jet: Jet, own: bool) -> bool:
	var fm := jet.fm
	if fm.crashed or fm.on_ground or fm.pos.y - _land(fm.pos) < (25.0 if own else 60.0):
		return false
	if not own and jet.damage.cause in ["Fuel tank exploded", "Cockpit destroyed"]:      # you are always just quick enough
		return false
	var c := Chute.new()
	c.jet = jet
	c.node.position = fm.pos + fm.basis.y * 2.5
	c.vel = fm.vel * 0.7 + fm.basis.y * 22.0
	for m: MeshInstance3D in [c.dome, MeshInstance3D.new()]:
		m.mesh = _canopy if m == c.dome else _pilot
		m.material_override = _paint
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.node.add_child(m)
	c.dome.scale = Vector3.ONE * 0.01
	c.dome.visible = false
	add_child(c.node)
	list.append(c)
	if own:
		mine = c
	return true


func _land(p: Vector3) -> float:
	return maxf(float(ground.call(p.x, p.z)), 0.0)


func step(dt: float) -> void:
	for i in range(list.size() - 1, -1, -1):
		var c := list[i]
		c.age += dt
		if c.landed >= 0.0:
			c.landed += dt
			c.dome.scale = c.dome.scale.lerp(Vector3(1.0, 0.10, 1.0), 1.0 - exp(-dt * 1.5))     # the silk sinks to the ground
			c.dome.position = c.dome.position.lerp(Vector3(6.0, -0.3, 0), 1.0 - exp(-dt * 1.2))
		else:
			_drift(c, dt)
		if c.age > GONE:
			if mine == c:
				mine = null
			c.node.queue_free()
			list.remove_at(i)


func _drift(c: Chute, dt: float) -> void:
	var open := smoothstep(OPENS, OPENS + 1.4, c.age)
	var want := Vector3(3.0, -FALL, 1.5)             # a light wind
	c.vel += Vector3.DOWN * FlightModel.G * dt * (1.0 - open)
	c.vel = c.vel.lerp(want, 1.0 - exp(-dt * lerpf(0.35, 1.8, open)))
	c.node.position += c.vel * dt
	c.node.rotation = Vector3(sin(c.age * 1.1) * 0.14, c.age * 0.12, cos(c.age * 0.9) * 0.12) * open
	c.dome.visible = open > 0.0
	c.dome.scale = Vector3(lerpf(0.15, 1.0, open), lerpf(0.6, 1.0, open), lerpf(0.15, 1.0, open))
	var y := _land(c.node.position)
	if c.node.position.y <= y:
		c.node.position.y = y
		c.node.rotation = Vector3(0, c.node.rotation.y, 0)
		c.landed = 0.0
