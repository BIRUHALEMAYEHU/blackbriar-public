class_name Effects
extends Node3D
## Smoke trails, fire, sparks and explosions, all drawn in one go.

const MAX := 2000
const GAP := 8.0                   # metres between puffs in a trail

var _mesh := MultiMesh.new()
var _material := ShaderMaterial.new()
var _next := 0
var _clock := 0.0
var _trail_from := {}
var debris := Debris.new()             # pieces with weight


func setup(noise: Texture2D, ground: Callable) -> void:
	debris.effects = self
	debris.ground = ground
	add_child(debris)
	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.use_colors = true
	_mesh.use_custom_data = true
	_mesh.mesh = QuadMesh.new()
	_mesh.instance_count = MAX
	for i in MAX:
		_mesh.set_instance_custom_data(i, Color(-1000, 1, 0, 0))
	_material.shader = load("res://shaders/puff.gdshader")
	_material.set_shader_parameter("noise_map", noise)
	var show := MultiMeshInstance3D.new()
	show.multimesh = _mesh
	show.material_override = _material
	show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	show.custom_aabb = AABB(Vector3.ONE * -40000.0, Vector3.ONE * 80000.0)
	add_child(show)


func materials() -> Array:
	return [_material, debris.material]


func step(dt: float) -> void:
	_clock += dt
	debris.step(dt)
	_material.set_shader_parameter("now", _clock)


## On foot smoke is seen from much closer than from a jet.
func come_close(yes: bool) -> void:
	_material.set_shader_parameter("close", float(yes))


func puff(at: Vector3, colour: Color, life: float, from_size: float, to_size: float) -> void:
	_mesh.set_instance_transform(_next, Transform3D(Basis.IDENTITY, at))
	_mesh.set_instance_color(_next, colour)
	_mesh.set_instance_custom_data(_next, Color(_clock + randf() * 0.01, life, from_size, to_size))
	_next = (_next + 1) % MAX


## Evenly spaced smoke behind a moving thing, whatever the frame rate.
func trail(key: Variant, at: Vector3, colour: Color, life: float, from_size: float, to_size: float, spacing := GAP) -> void:
	var last: Vector3 = _trail_from.get(key, at)
	var gap := last.distance_to(at)
	if gap > 300.0:
		_trail_from[key] = at
		return
	if not _trail_from.has(key):
		_trail_from[key] = at
	var steps := int(gap / spacing)
	for i in steps:
		last = last.move_toward(at, spacing)
		puff(last + Vector3(randf(), randf(), randf()) * 0.6, colour, life, from_size, to_size)
	if steps > 0:
		_trail_from[key] = last


func end_trail(key: Variant) -> void:
	_trail_from.erase(key)


func sparks(at: Vector3) -> void:
	puff(at, Color(2.6, 1.7, 0.7, 1.0), 0.12, 0.8, 2.2)
	puff(at, Color(0.35, 0.34, 0.33, 0.6), 0.7, 0.8, 3.5)
	debris.throw(Debris.SPARK, 5, at, Vector3.ZERO, 55.0, 0.10)


func dust(at: Vector3) -> void:
	puff(at + Vector3.UP, Color(0.34, 0.29, 0.22, 0.55), 1.1, 1.0, 5.0)


## A blast on the ground: flash, fireball, thrown earth and a tall dark column.
func ground_burst(at: Vector3, big := 1.0) -> void:
	debris.throw(Debris.EARTH, 20, at + Vector3.UP, Vector3.ZERO, 34.0 * sqrt(big), 0.9 * big, 1.1)
	debris.throw(Debris.EMBER, 7, at + Vector3.UP * 2.0, Vector3.ZERO, 42.0 * sqrt(big), 0.6 * big, 1.0)
	debris.throw(Debris.SPARK, 14, at + Vector3.UP * 2.0, Vector3.ZERO, 80.0, 0.3 * big, 0.8)
	for i in 10:
		var way := Vector3(randfn(0, 1), absf(randfn(0, 1)), randfn(0, 1)) * 5.0 * big
		puff(at + way, Color(3.4, 1.8 + randf() * 0.6, 0.6, 1.0), randf_range(0.35, 0.8), 6.0 * big, 20.0 * big)
	for i in 12:
		var angle := randf() * TAU
		var out := Vector3(cos(angle), 0.12, sin(angle)) * randf_range(4.0, 17.0) * big
		puff(at + out, Color(0.30, 0.26, 0.20, 0.55), randf_range(2.0, 4.5), 5.0 * big, 19.0 * big)
	for i in 12:
		puff(at + Vector3(randfn(0, 2.5), i * 3.4, randfn(0, 2.5)) * big, Color(0.12, 0.11, 0.10, 0.65), randf_range(4.0, 9.0), 6.0 * big, (18.0 + i * 1.6) * big)


func explosion(at: Vector3, drift: Vector3, big := 1.0) -> void:
	debris.throw(Debris.METAL, int(16 * big), at, drift * 0.6, 45.0, 1.1 * big)
	debris.throw(Debris.EMBER, int(9 * big), at, drift * 0.6, 55.0, 0.9 * big)
	debris.throw(Debris.SPARK, int(22 * big), at, drift * 0.5, 110.0, 0.35 * big)
	for i in 14:
		var way := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 4.0 * big
		puff(at + way, Color(3.0, 1.5 + randf() * 0.6, 0.45, 1.0), randf_range(0.5, 1.1), 4.0 * big, 17.0 * big)
	for i in 18:
		var way := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 8.0 * big + drift * randf() * 0.25
		puff(at + way, Color(0.10, 0.095, 0.09, 0.6), randf_range(3.0, 7.0), 7.0 * big, 34.0 * big)
