class_name Debris
extends Node3D
## Pieces that really fly: metal, earth and burning bits with weight and air drag that bounce on
## the ground, and sparks. Smoke that hangs in the air is Effects' job.

const MAX := 260
enum { METAL, EARTH, EMBER, SPARK }

var effects: Effects
var ground: Callable
var material := ShaderMaterial.new()
var _mesh := MultiMesh.new()
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _turn := PackedVector3Array()
var _life := PackedFloat32Array()
var _size := PackedFloat32Array()
var _kind := PackedInt32Array()
var _next := 0
var _busy := 0.0                       # seconds until everything has died


func _init() -> void:
	for list in [_pos, _vel, _turn, _life, _size, _kind]:
		list.resize(MAX)
	var st := SurfaceTool.new()            # a bent, jagged scrap
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := [Vector3(-0.5, 0.0, -0.4), Vector3(0.45, 0.12, -0.5), Vector3(0.55, -0.1, 0.35), Vector3(-0.3, 0.16, 0.5), Vector3(0.05, -0.28, 0.0)]
	for f: Array in [[0, 1, 2], [0, 2, 3], [0, 4, 1], [1, 4, 2], [2, 4, 3], [3, 4, 0]]:
		for k: int in f:
			st.add_vertex(p[k])
	st.generate_normals()
	_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_mesh.use_colors = true
	_mesh.mesh = st.commit()
	_mesh.instance_count = MAX
	material.shader = load("res://shaders/debris.gdshader")
	for i in MAX:
		_mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	var show := MultiMeshInstance3D.new()
	show.multimesh = _mesh
	show.material_override = material
	show.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	show.custom_aabb = AABB(Vector3.ONE * -40000.0, Vector3.ONE * 80000.0)
	add_child(show)


func throw(kind: int, count: int, at: Vector3, drift: Vector3, push: float, size: float, up := 0.0) -> void:
	for i in count:
		var way := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
		if up > 0.0:
			way = (way + Vector3.UP * up).normalized()
			way.y = absf(way.y)
		var k := _next
		_next = (_next + 1) % MAX
		_pos[k] = at + way * size
		_vel[k] = drift + way * push * randf_range(0.35, 1.0)
		_turn[k] = Vector3(randf(), randf(), randf()) * 12.0
		_life[k] = {METAL: 7.0, EARTH: 4.0, EMBER: 3.5, SPARK: 0.7}[kind] * randf_range(0.5, 1.0)
		_size[k] = size * randf_range(0.4, 1.0)
		_kind[k] = kind
		_busy = maxf(_busy, _life[k])


func step(dt: float) -> void:
	if _busy <= -0.2:
		return
	_busy -= dt
	for k in MAX:
		if _life[k] <= 0.0:
			continue
		_life[k] -= dt
		var kind := _kind[k]
		var v := _vel[k]
		# light things slow down quickly in the air, and warm ones hang longer
		v -= v * minf((0.004 if kind == METAL else 0.016) * v.length() * dt, 0.5)
		v.y -= (5.0 if kind == EMBER else 9.8) * dt
		var p := _pos[k] + v * dt
		if kind != SPARK and p.y < 2200.0:
			var floor_y: float = ground.call(p).height
			if p.y < floor_y:
				if floor_y <= 0.0:              # sank
					_life[k] = 0.0
				p.y = floor_y
				v = Vector3(v.x * 0.45, absf(v.y) * 0.28, v.z * 0.45)
				_turn[k] *= 0.4
		_pos[k] = p
		_vel[k] = v
		if _life[k] <= 0.0:
			_mesh.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ZERO), p))
			continue
		var fade := clampf(_life[k] * 2.0, 0.0, 1.0)
		var b: Basis
		if kind == SPARK:                      # a bright line along its path
			var along := v.normalized()
			b = Basis(Quaternion(Vector3.FORWARD, along) if along.z < 0.999 else Quaternion(Vector3.UP, PI)) * Basis.from_scale(Vector3(_size[k] * 0.22, _size[k] * 0.22, _size[k] + v.length() * 0.025) * fade)
			_mesh.set_instance_color(k, Color(1.0 + 3.0 * fade, 0.5 + 1.6 * fade, 0.3 + 0.4 * fade))
		else:
			b = Basis.from_euler(_turn[k] * _life[k]) * Basis.from_scale(Vector3.ONE * _size[k] * fade)
			match kind:
				METAL:
					_mesh.set_instance_color(k, Color(0.09, 0.095, 0.10))
				EARTH:
					_mesh.set_instance_color(k, Color(0.085, 0.065, 0.045))
				EMBER:
					_mesh.set_instance_color(k, Color(1.1 + 2.0 * fade, 0.25 + 0.7 * fade, 0.08))
					if effects and v.length() > 4.0:
						effects.trail("bit%d" % k, p, Color(0.13, 0.12, 0.115, 0.42), 1.6, _size[k] * 0.8, _size[k] * 4.0, 5.0)
		_mesh.set_instance_transform(k, Transform3D(b, p))
