class_name FlightModel
extends RefCounted
## Pure flight physics for one jet: no nodes, no input, no graphics.
## Metres, kilograms, seconds, radians. Forward is -Z, up is +Y, right is +X.

const G := 9.80665
const STEP := 1.0 / 120.0

# --- airframe, an F-16 unless apply() is called ---
var empty_mass := 9200.0          # with pilot, gun ammo and two light missiles
var max_fuel := 3200.0
var wing_area := 27.87
var lift_slope := 3.7             # per radian
var drag_zero := 0.0175
var induced_k := 0.117
var thrust_mil := 76300.0
var thrust_ab := 131000.0
var stall_alpha := deg_to_rad(26.0)
var g_max := 9.0
var g_min := -3.0
var max_roll_rate := deg_to_rad(240.0)
var gear_height := 2.0
var wave_start := 0.88            # Mach where drag starts to climb
var wave_drag := 0.030            # how much drag the sound barrier adds
var ram := 0.2                    # extra afterburner push for each Mach
const SHARP := 0.66                # easy turning: radians per second a 9 G jet can turn, however fast it flies
const AB_DETENT := 0.85           # throttle above this lights the afterburner

# --- Controls, set by the player, a computer pilot or the network ---
var in_pitch := 0.0               # +1 pull
var in_roll := 0.0                # +1 right
var in_yaw := 0.0                 # +1 right
var throttle := 0.0
var airbrake := false
var wheel_brake := false
var gear_down := true
var stall_assist := true
var agility := 0.0                # 0 turns like the real jet. 1 is easy turning: sharp at any speed, for people


# --- Battle damage, set by Damage ---
var thrust_factor := 1.0
var lift_factor := 1.0
var control_factor := 1.0
var extra_drag := 0.0
var fuel_leak := 0.0              # kg per second
var roll_pull := 0.0              # radians per second, + rolls right

# --- State ---
var pos := Vector3.ZERO
var basis := Basis.IDENTITY
var vel := Vector3.ZERO
var omega := Vector3.ZERO         # world space
var fuel := 3200.0
var power := 0.0                  # spooled engine setting, follows throttle
var gear := 1.0                   # 0 up, 1 down
var brake_pos := 0.0
var on_ground := false
var crashed := false
var crash_reason := ""
var touchdown_sink := 0.0         # set for one step when the wheels touch

# --- Readouts ---
var alpha := 0.0
var beta := 0.0
var g_load := 1.0
var mach := 0.0
var speed := 0.0
var buffet := 0.0

## ground.call(pos) -> { "height": float, "landable": bool }
var ground: Callable
var stunt: Stunt                      # an air show move that flies the jet for a moment
var _time := 0.0

# --- The supersonic boost: far more push than a real engine has, at any height, until it gets too hot ---
const BOOST_PUSH := 30.0              # m/s² to spare while speeding up
const BOOST_SECONDS := 30.0           # from cold to too hot
const COOL_SECONDS := 20.0
var dash := 0.0                       # m/s it can reach low down with the boost, 0 for jets without one
var boost_wish := false
var boost := 0.0                      # 0 off, 1 full
var boost_heat := 0.0                 # at 1 it cuts out
var too_hot := false                  # must cool down to a third before it works again


## Become one of the aircraft in JetKind.
func apply(k: Dictionary) -> void:
	empty_mass = k.mass
	max_fuel = k.fuel
	fuel = k.fuel
	wing_area = k.area
	lift_slope = k.slope
	drag_zero = k.drag
	induced_k = k.k
	thrust_mil = k.mil
	thrust_ab = k.ab
	stall_alpha = deg_to_rad(k.stall)
	g_max = k.g
	max_roll_rate = deg_to_rad(k.roll)
	gear_height = k.height
	wave_start = k.wave
	wave_drag = k.get("wave_drag", 0.030)
	ram = k.get("ram", 0.2)
	dash = k.get("dash", 0.0) / 3.6


static func air_density(h: float) -> float:
	return 1.225 * pow(maxf(1.0 - 2.25577e-5 * clampf(h, 0.0, 20000.0), 0.01), 4.2559)


static func sound_speed(h: float) -> float:
	return sqrt(1.4 * 287.05 * (288.15 - 0.0065 * clampf(h, 0.0, 11000.0)))


func mass() -> float:
	return empty_mass + fuel


func afterburner() -> bool:
	return power > AB_DETENT and fuel > 0.0 and thrust_factor > 0.0 and thrust_ab > thrust_mil


## The hardest pull the stick can ask for. A real jet stops at the same G at every speed,
## so its circles grow huge when it is fast. Easy turning lets the limit rise with speed.
func pull_limit() -> float:
	return lerpf(g_max, clampf(SHARP * g_max / 9.0 * speed / G, g_max, g_max * 2.7), agility)


## How much harder the wings bite with easy turning.
func _bite() -> float:
	return 1.0 + 0.6 * agility


## How the flight path is being bent right now, in metres per second squared.
func turn_push() -> Vector3:
	return (basis.y * g_load - Vector3.UP) * G


func can_boost() -> bool:
	return dash > 0.0 and not too_hot and not on_ground and stunt == null and gear < 0.05 and not airbrake and speed > 110.0 and power > 0.97 and afterburner()


## As fast as the boost can take it here. Thin air lets it go faster still.
func boost_top() -> float:
	return dash * (1.0 + 0.2 * (1.0 - air_density(pos.y) / 1.225))


## It carries the drag of flying straight and adds a strong push, both fading out at the top speed.
## The drag of turning is not carried, so hard turns still cost speed.
func _boost_push(qs: float, push: float) -> float:
	if boost <= 0.0:
		return 0.0
	var spare := boost_top() - speed
	var carried := maxf(drag_coefficient(0.0, 0.0, mach) * qs - push, 0.0) * clampf(1.0 + spare / 20.0, 0.0, 1.0)
	return boost * thrust_factor * (carried + mass() * clampf(spare * 0.4, 0.0, BOOST_PUSH))


func _run_boost(dt: float) -> void:
	var going := boost_wish and can_boost()
	boost = move_toward(boost, 1.0 if going else 0.0, dt * (1.6 if going else 2.5))
	boost_heat = clampf(boost_heat + (dt / BOOST_SECONDS if going else -dt / COOL_SECONDS), 0.0, 1.0)
	if boost_heat >= 1.0:
		too_hot = true
	elif boost_heat < 0.34:
		too_hot = false


## Speed the airspeed dial shows: how hard the air pushes, not speed over ground.
func indicated_speed() -> float:
	return speed * sqrt(air_density(pos.y) / 1.225)


func lift_coefficient(a: float) -> float:
	var s := absf(a)
	var peak := lift_slope * stall_alpha
	var cl := lift_slope * s
	if s > stall_alpha:
		cl = lerpf(peak, 0.75, smoothstep(stall_alpha, stall_alpha + deg_to_rad(14.0), s))
		cl *= clampf(cos(s) * 1.25, -1.0, 1.0)
	return cl * signf(a) + 0.2 * gear


func drag_coefficient(a: float, cl: float, m: float) -> float:
	var wave := wave_drag * smoothstep(wave_start, wave_start + 0.27, m) * (1.0 - 0.30 * smoothstep(1.2, 2.0, m))
	var separated := 1.3 * pow(sin(maxf(absf(a) - stall_alpha, 0.0)), 2.0)
	return drag_zero + wave + induced_k * cl * cl + separated + 0.025 * gear + 0.06 * brake_pos


## Engines made for thin air only get their extra push up high.
func _ram() -> float:
	return 0.2 + (ram - 0.2) * (1.0 - air_density(pos.y) / 1.225)


func thrust() -> float:
	if fuel <= 0.0:
		return 0.0
	var lapse := pow(air_density(pos.y) / 1.225, 0.8)
	var dry := thrust_mil * lerpf(0.04, 1.0, clampf(power / AB_DETENT, 0.0, 1.0))
	if power <= AB_DETENT:
		return dry * lapse
	var k := (power - AB_DETENT) / (1.0 - AB_DETENT)
	return lerpf(thrust_mil, thrust_ab, k) * lapse * (1.0 + (_ram() * mach * k if thrust_ab > thrust_mil else 0.0))


func spawn(p: Vector3, heading: float, v: float, start_on_ground := false) -> void:
	stunt = null
	boost_wish = false
	boost = 0.0
	boost_heat = 0.0
	too_hot = false
	pos = p
	basis = Basis(Vector3.UP, heading)
	vel = -basis.z * v
	omega = Vector3.ZERO
	fuel = max_fuel
	thrust_factor = 1.0
	lift_factor = 1.0
	control_factor = 1.0
	extra_drag = 0.0
	fuel_leak = 0.0
	roll_pull = 0.0
	crashed = false
	crash_reason = ""
	on_ground = start_on_ground
	gear_down = start_on_ground
	gear = 1.0 if start_on_ground else 0.0
	throttle = 0.0 if start_on_ground else 0.75
	power = throttle
	brake_pos = 0.0
	airbrake = false
	speed = v
	g_load = 1.0
	in_pitch = 0.0
	in_roll = 0.0
	in_yaw = 0.0


func step(dt: float) -> void:
	touchdown_sink = 0.0
	if crashed:
		return
	_time += dt
	power = move_toward(power, throttle, dt * (0.30 if throttle > power else 0.45))
	gear = move_toward(gear, 1.0 if gear_down else 0.0, dt / 3.0)
	brake_pos = move_toward(brake_pos, 1.0 if airbrake else 0.0, dt * 2.0)

	speed = vel.length()
	var v := maxf(speed, 1.0)
	var dir := vel / v if speed > 1.0 else -basis.z
	var local := basis.transposed() * dir
	alpha = atan2(-local.y, -local.z)
	beta = asin(clampf(local.x, -1.0, 1.0))
	mach = speed / sound_speed(pos.y)
	_run_boost(dt)
	if stunt:
		stunt.fly(self, dt)
		fuel = maxf(fuel - (_fuel_flow(thrust() * thrust_factor) + fuel_leak) * dt, 0.0)
		pos += vel * dt
		if stunt.done:
			stunt = null
		_check_ground()
		return
	var q := 0.5 * air_density(pos.y) * speed * speed
	var qs := q * wing_area
	var m := mass()

	var cl := lift_coefficient(alpha) * lift_factor
	var cd := drag_coefficient(alpha, cl, mach) + extra_drag
	var lift_dir := basis.x.cross(dir).normalized()
	var push := thrust() * thrust_factor
	var extra := _boost_push(qs, push)
	var force := lift_dir * cl * _bite() * qs - dir * cd * qs - basis.x * beta * qs - basis.z * (push + extra)
	var acc := force / m
	g_load = acc.dot(basis.y)
	if on_ground:
		g_load = 1.0 + maxf(g_load - G, 0.0) / G
	else:
		g_load /= G
	acc.y -= G

	buffet = smoothstep(deg_to_rad(15.0), stall_alpha, absf(alpha)) * clampf(q / 4000.0, 0.0, 1.0)
	fuel = maxf(fuel - (_fuel_flow(push) + fuel_leak) * dt, 0.0)

	if on_ground:
		_roll_on_ground(dt, acc, q)
	else:
		_rotate_in_air(dt, acc, dir, q, qs, m)
		vel += acc * dt
		pos += vel * dt
	_check_ground()


func _fuel_flow(push: float) -> float:
	if fuel <= 0.0:
		return 0.0
	var k := clampf((power - AB_DETENT) / (1.0 - AB_DETENT), 0.0, 1.0) if thrust_ab > thrust_mil else 0.0
	return 0.08 + push * lerpf(2.07e-5, 5.5e-5, k) * (1.0 + boost)


## Fly-by-wire: the stick asks for G, roll rate and sideslip, and the jet
## rotates as fast as the airflow allows to give it.
func _rotate_in_air(dt: float, acc: Vector3, dir: Vector3, q: float, qs: float, m: float) -> void:
	var grip := clampf(q / 9000.0, 0.03, 1.0)
	var hold_g := basis.y.y                       # keeps the path straight with no stick
	var want_g := lerpf(hold_g, pull_limit(), in_pitch) if in_pitch >= 0.0 else lerpf(hold_g, g_min, -in_pitch)
	var top := stall_alpha - deg_to_rad(2.0) if stall_assist else stall_alpha + deg_to_rad(16.0)
	var want_alpha := (want_g * m * G / maxf(qs * _bite(), 1.0) - 0.2 * gear) / lift_slope
	if not stall_assist and in_pitch > 0.95 and q < 12000.0:
		want_alpha = top                          # full pull with no limiter departs
	want_alpha = clampf(want_alpha, deg_to_rad(-12.0), top)
	var want_beta := -in_yaw * deg_to_rad(6.0)

	# Turn with the flight path, then correct the angles to the airflow.
	var path_rate := vel.cross(acc) / maxf(vel.length_squared(), 400.0)
	var roll_rate := roll_pull * grip + in_roll * max_roll_rate * control_factor * grip * lerpf(1.0, lerpf(0.35, 0.75, agility), clampf(absf(alpha) / stall_alpha, 0.0, 1.0))
	if absf(alpha) > stall_alpha:
		roll_rate += sin(_time * 1.7) * deg_to_rad(55.0) * smoothstep(stall_alpha, stall_alpha * 1.4, absf(alpha))
	var target := path_rate + dir * roll_rate
	target += basis.x * clampf((want_alpha - alpha) * 4.0, -1.2, 1.2) * grip * control_factor
	target += basis.y * clampf((want_beta - beta) * 3.0, -0.6, 0.6) * grip
	omega = omega.lerp(target, 1.0 - exp(-dt * lerpf(1.5, 9.0, grip)))
	var turn := omega.length()
	if turn > 1e-6:
		basis = (Basis(omega / turn, turn * dt) * basis).orthonormalized()


func _roll_on_ground(dt: float, acc: Vector3, q: float) -> void:
	var euler := basis.get_euler()
	var pitch := euler.x
	var heading := euler.y
	var grip := clampf(q / 3500.0, 0.0, 1.0)
	var pitch_rate := (in_pitch * 0.22 if in_pitch > 0.0 else -0.12) * grip
	if grip < 0.5 and in_pitch <= 0.0 or grip < 0.15:
		pitch_rate = -0.15
	pitch = clampf(pitch + pitch_rate * dt, 0.0, deg_to_rad(13.0))
	var steer := in_yaw if absf(in_yaw) > absf(in_roll) else in_roll
	heading -= steer * lerpf(0.5, 0.05, clampf(speed / 60.0, 0.0, 1.0)) * clampf(speed / 4.0, 0.0, 1.0) * dt
	basis = Basis.from_euler(Vector3(pitch, heading, 0.0))
	omega = basis.x * pitch_rate

	var fwd := Vector3(-sin(heading), 0.0, -cos(heading))
	var along := vel.dot(fwd) + acc.dot(fwd) * dt
	var weight_on_wheels := maxf(-acc.y, 0.0)
	var friction := 0.02 + (0.38 if wheel_brake else 0.0)
	along = move_toward(along, 0.0, friction * weight_on_wheels * dt)
	var up := maxf(acc.y, 0.0) * dt
	vel = fwd * maxf(along, 0.0) + Vector3.UP * up
	pos += vel * dt
	if acc.y > 0.0:
		on_ground = false


func _check_ground() -> void:
	if not ground.is_valid():
		return
	var info: Dictionary = ground.call(pos)
	var clearance: float = pos.y - float(info.height)
	if on_ground:
		if not info.landable:
			if speed > 25.0:
				_crash("Ran off the runway")
				return
			vel *= 0.98
		pos.y = float(info.height) + gear_height
		return
	var need := gear_height if gear > 0.95 else 0.9
	if clearance > need:
		return
	var sink := -vel.y
	var euler := basis.get_euler()
	if not info.landable:
		_crash("Hit a building" if info.has("building") else "Hit the water" if float(info.height) <= 0.0 else "Hit the ground")
	elif gear < 0.95:
		_crash("Landed with the wheels up")
	elif sink > 6.0:
		_crash("Landed too hard")
	elif absf(euler.z) > deg_to_rad(14.0) or euler.x < deg_to_rad(-4.0):
		_crash("Bad landing angle")
	else:
		on_ground = true
		touchdown_sink = maxf(sink, 0.1)
		vel.y = 0.0
		pos.y = float(info.height) + gear_height


## End the flight from outside, for example when the jet blows up.
func crash(why: String) -> void:
	if not crashed:
		_crash(why)


func _crash(why: String) -> void:
	stunt = null
	crashed = true
	crash_reason = why
	boost = 0.0
	vel = Vector3.ZERO
	omega = Vector3.ZERO
	power = 0.0
