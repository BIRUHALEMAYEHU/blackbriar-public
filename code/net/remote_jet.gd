class_name RemoteJet
extends Jet
## A jet flown on another PC. News about it arrives about 30 times a second.
## Between news it keeps moving the way it was going, and small errors are eased away.

signal hit_here(jet: RemoteJet, part: String, shooter: Node3D)      # our side hit it: tell its owner
signal blast_here(jet: RemoteJet, miss: float, shooter: Node3D)

const SILENT := 3.0                    # seconds without news before it disappears
var correction := 0.0                  # metres the last news differed from our guess, for tests
var _heard := false
var _sent := 0                         # sender's clock, microseconds
var _offset := 0                       # our clock minus theirs, at the quickest delivery seen lately
var _best_now := 0
var _best_before := 0
var _best_since := 0
var _age := 0.0                        # seconds since the news was true
var _silence := 0.0
var _life := -1
var _carried := Vector2i.ZERO
var _pos := Vector3.ZERO
var _basis := Basis.IDENTITY
var _off_pos := Vector3.ZERO
var _off_turn := Quaternion.IDENTITY


func _init() -> void:
	remote = true
	active = false
	visible = false
	fm.crashed = true


## Everything another PC needs to show this jet, in about 60 bytes.
## when is the flying clock of the PC that sends it, in microseconds.
static func pack(jet: Jet, life: int, when: int) -> PackedByteArray:
	var fm := jet.fm
	var b := StreamPeerBuffer.new()
	b.put_64(when - int(jet._left_over * 1e6))
	b.put_u8(life % 256)
	var flags := 0
	var bits := [fm.crashed, jet.damage.dead, jet.damage.on_fire, jet.gun.firing, fm.on_ground, fm.gear_down, fm.airbrake, fm.boost > 0.5]
	for i in bits.size():
		if bits[i]:
			flags |= 1 << i
	b.put_u8(flags)
	for v: Vector3 in [fm.pos, fm.vel]:
		b.put_float(v.x)
		b.put_float(v.y)
		b.put_float(v.z)
	var q := fm.basis.get_rotation_quaternion()
	for x: float in [q.x, q.y, q.z, q.w, fm.omega.x, fm.omega.y, fm.omega.z, fm.g_load, fm.power, fm.gear, fm.brake_pos]:
		b.put_half(x)
	for part: String in Damage.PARTS:
		b.put_u8(roundi(jet.damage.health[part] * 255.0))
	b.put_u8(jet.heat.missiles)
	b.put_u8(jet.carried().x)
	b.put_u8(jet.carried().y)
	return b.data_array


func receive(data: PackedByteArray) -> void:
	if data.size() != 64:
		return
	var b := StreamPeerBuffer.new()
	b.data_array = data
	var sent := b.get_64()
	if _heard and sent <= _sent:
		return                         # arrived late, we already know better
	var life := b.get_u8()
	var flags := b.get_u8()
	var numbers := PackedFloat32Array()
	for i in 6:
		numbers.append(b.get_float())
	for i in 11:
		numbers.append(b.get_half())
	for x in numbers:
		if not is_finite(x):
			return
	var now := Time.get_ticks_usec()
	var late := now - sent
	if not _heard or now - _best_since > 1000000:
		_best_before = _best_now if _heard else late
		_best_now = late
		_best_since = now
	_best_now = mini(_best_now, late)
	_offset = mini(_best_now, _best_before)
	var expected := _guess()
	_age = _age - (sent - _sent) / 1e6 if _heard else 0.0
	var fresh := not _heard or life != _life
	_heard = true
	_sent = sent
	_silence = 0.0
	_life = life

	_pos = Vector3(numbers[0], numbers[1], numbers[2])
	fm.vel = Vector3(numbers[3], numbers[4], numbers[5])
	_basis = Basis(Quaternion(numbers[6], numbers[7], numbers[8], numbers[9]).normalized())
	fm.omega = Vector3(numbers[10], numbers[11], numbers[12])
	fm.g_load = numbers[13]
	fm.power = clampf(numbers[14], 0.0, 1.0)
	fm.throttle = fm.power
	fm.gear = clampf(numbers[15], 0.0, 1.0)
	fm.brake_pos = clampf(numbers[16], 0.0, 1.0)
	fm.speed = fm.vel.length()
	for part: String in Damage.PARTS:
		damage.health[part] = b.get_u8() / 255.0
	heat.missiles = b.get_u8()
	_carried = Vector2i(b.get_u8(), b.get_u8())
	damage.dead = flags & 2 != 0
	damage.on_fire = flags & 4 != 0
	gun.trigger = flags & 8 != 0 and not fresh
	fm.on_ground = flags & 16 != 0
	fm.gear_down = flags & 32 != 0
	fm.airbrake = flags & 64 != 0
	fm.boost = 1.0 if flags & 128 else 0.0

	var crashed := flags & 1 != 0
	if fresh:
		_age = 0.0
		_off_pos = Vector3.ZERO
		_off_turn = Quaternion.IDENTITY
		fm.crashed = crashed
		model.outside.visible = not crashed
	else:
		var guess := _guess()          # at the moment last drawn, so the two can be compared
		_off_pos = fm.pos - guess.origin
		correction = expected.origin.distance_to(guess.origin)
		_off_turn = (fm.basis * guess.basis.inverse()).get_rotation_quaternion()
		if _off_pos.length() > 150.0:
			_off_pos = Vector3.ZERO
			_off_turn = Quaternion.IDENTITY
		if crashed and not fm.crashed:
			fm.crashed = true
			fm.pos = _pos
			model.outside.visible = false
			exploded.emit(self)
	active = true


## Keep a steady clock of our own, but never let it wander from the real one.
func _set_age() -> void:
	var real := (Time.get_ticks_usec() - _offset - _sent) / 1e6
	_age = real if absf(real - _age) > 0.1 else lerpf(_age, real, 0.05)


func _guess() -> Transform3D:
	var t := clampf(_age, -0.2, 0.5)         # news can be newer than the last drawn frame
	var turn := fm.omega.length()
	var b := _basis if turn < 0.0001 else Basis(fm.omega / turn, turn * t) * _basis
	var push := Vector3.ZERO if fm.on_ground else (_basis.y * fm.g_load - Vector3.UP) * FlightModel.G
	return Transform3D(b, _pos + fm.vel * clampf(_age, -0.2, 1.0) + push * 0.5 * t * t)


func advance(dt: float, bullets: Bullets, _sky: Missiles = null) -> void:
	_silence += dt
	active = _heard and _silence < SILENT
	visible = active
	if not active or fm.crashed:
		gun.firing = false
		return
	_age += dt
	_set_age()
	var fade := exp(-dt * 9.0)
	_off_pos *= fade
	_off_turn = Quaternion.IDENTITY.slerp(_off_turn, fade)
	var guess := _guess()
	fm.pos = guess.origin + _off_pos
	fm.basis = (Basis(_off_turn) * guess.basis).orthonormalized()
	transform = Transform3D(fm.basis, fm.pos)
	fm.in_roll = clampf((fm.basis.transposed() * fm.omega).z * -0.25, -1.0, 1.0)
	fm.in_pitch = clampf((fm.g_load - 1.0) / 8.0, -1.0, 1.0)
	gun.ammo = Gun.FULL                # its own PC counts the rounds
	gun.step(dt, self, bullets)
	model.show_wings(not damage.wing_gone(-1), not damage.wing_gone(1))
	model.show_missiles(heat.missiles)
	model.show_stores(_carried.x, _carried.y)
	model.animate(fm, dt)


func carried() -> Vector2i:
	return _carried


func take_hit(part: String, shooter: Node3D) -> void:
	hit_here.emit(self, part, shooter)


func take_blast(miss: float, shooter: Node3D) -> void:
	blast_here.emit(self, miss, shooter)
