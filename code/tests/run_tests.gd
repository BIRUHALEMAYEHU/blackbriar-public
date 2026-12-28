extends SceneTree
## Run: godot --headless --path . -s tests/run_tests.gd

const FM := preload("res://scripts/flight/flight_model.gd")
const Pilot := preload("res://scripts/flight/aim_pilot.gd")
var failed := 0


func check(label: String, value: float, low: float, high: float) -> void:
	var ok := value >= low and value <= high
	if not ok:
		failed += 1
	print("%s  %s: %.2f (expected %.2f to %.2f)" % ["PASS" if ok else "FAIL", label, value, low, high])


func jet(alt: float, v: float) -> FM:
	var f := FM.new()
	f.spawn(Vector3(0, alt, 0), 0.0, v)
	return f


func fly(f: FM, seconds: float, aim := Vector3.ZERO) -> void:
	for i in int(seconds / FM.STEP):
		if aim != Vector3.ZERO:
			var s := Pilot.steer(f, aim)
			f.in_pitch = s.x
			f.in_roll = s.y
			f.in_yaw = s.z
		f.step(FM.STEP)


func _init() -> void:
	level_flight()
	top_speed()
	turning()
	stalls()
	fuel_use()
	runway()
	crashes()
	aiming()
	tracking()
	handling()
	easy_turning()
	kinds()
	print("ALL PASSED" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed else 0)


func level_flight() -> void:
	var f := jet(2000, 220)
	fly(f, 10)
	check("hands-off height change over 10 s, m", f.pos.y - 2000.0, -60, 60)
	check("hands-off G", f.g_load, 0.9, 1.1)


func top_speed() -> void:
	for c in [[100.0, 380.0, 1.10, 1.45], [11000.0, 480.0, 1.7, 2.2]]:
		var f := jet(c[0], c[1])
		f.throttle = 1.0
		for i in 150:
			fly(f, 1.0)
			f.pos.y = c[0]
			f.vel.y = 0.0
			f.fuel = 1600.0
		check("top Mach at %d m" % int(c[0]), f.mach, c[2], c[3])


func turning() -> void:
	var f := jet(1000, 250)
	f.basis = Basis(Vector3.BACK, deg_to_rad(-83.0))
	f.throttle = 1.0
	f.in_pitch = 1.0
	fly(f, 2.0)
	check("full pull at 250 m/s, G", f.g_load, 8.0, 9.4)
	check("turn rate at 9G, deg/s", rad_to_deg(f.omega.length()), 17, 26)
	var slow := jet(1000, 110)
	slow.in_pitch = 1.0
	var most := 0.0
	for i in 120:
		slow.step(FM.STEP)
		most = maxf(most, slow.g_load)
	check("full pull at 110 m/s, G", most, 2.0, 4.5)
	var r := jet(2000, 230)
	r.in_roll = 1.0
	fly(r, 0.8)
	check("roll rate, deg/s", rad_to_deg(r.omega.length()), 180, 250)
	var right := jet(2000, 230)
	right.in_roll = 1.0
	fly(right, 0.2)
	check("right stick drops the right wing", -right.basis.x.y, 0.1, 1.0)


func stalls() -> void:
	for assist in [true, false]:
		var f := jet(4000, 95)
		f.stall_assist = assist
		f.throttle = 0.3
		f.in_pitch = 1.0
		var most := 0.0
		for i in 1200:
			f.step(FM.STEP)
			if i > 60:
				most = maxf(most, rad_to_deg(f.alpha))
		if assist:
			check("assist on, highest angle of attack", most, 15, 27)
		else:
			check("assist off, highest angle of attack", most, 30, 180)
			f.in_pitch = -0.4
			f.throttle = 1.0
			fly(f, 12)
			check("recovers from stall, angle of attack", rad_to_deg(absf(f.alpha)), 0, 20)


func fuel_use() -> void:
	var f := jet(500, 280)
	f.throttle = 1.0
	fly(f, 5)
	var before := f.fuel
	fly(f, 10)
	check("afterburner fuel, kg/s", (before - f.fuel) / 10.0, 5, 11)


func flat(_p: Vector3) -> Dictionary:
	return {"height": 40.0, "landable": true}


func rough(_p: Vector3) -> Dictionary:
	return {"height": 40.0, "landable": false}


func runway() -> void:
	var f := FM.new()
	f.ground = flat
	f.spawn(Vector3(0, 42, 0), 0.0, 0.0, true)
	fly(f, 5)
	check("parked at idle, m moved", absf(f.pos.z), 0, 30)
	f.spawn(Vector3(0, 42, 0), 0.0, 0.0, true)
	f.throttle = 1.0
	var t := 0.0
	while f.on_ground and t < 60.0:
		f.in_pitch = 0.7 if f.speed > 75.0 else 0.0
		f.step(FM.STEP)
		t += FM.STEP
	check("take-off run, m", -f.pos.z, 350, 1300)
	check("take-off speed, m/s", f.speed, 70, 105)
	f.in_pitch = 0.1
	fly(f, 5)
	check("climbing after take-off, m", f.pos.y - 42.0, 5, 600)

	f.spawn(Vector3(0, 60, 0), 0.0, 78.0)
	f.gear_down = true
	f.gear = 1.0
	f.basis = Basis(Vector3.RIGHT, deg_to_rad(9.0))
	f.vel = Vector3(0, -3, -78)
	f.throttle = 0.3
	f.power = 0.3
	fly(f, 12)
	check("landed safely", float(f.on_ground and not f.crashed), 1, 1)
	f.throttle = 0.0
	f.in_pitch = 0.0
	f.wheel_brake = true
	fly(f, 40)
	check("stops with brakes, m/s", f.speed, 0, 0.5)


func crashes() -> void:
	for c in [[flat, -20.0, 1.0, "hard landing"], [flat, -2.0, 0.0, "wheels up"], [rough, -2.0, 1.0, "rough ground"]]:
		var f := FM.new()
		f.ground = c[0]
		f.spawn(Vector3(0, 44, 0), 0.0, 80.0)
		f.gear_down = c[2] > 0.5
		f.gear = c[2]
		f.vel = Vector3(0, c[1], -80)
		f.in_pitch = -0.3
		fly(f, 5)
		check("crashes on " + c[3], float(f.crashed), 1, 1)


func tracking() -> void:
	# follow an aim point sweeping sideways at 8 degrees a second, as when chasing a turning jet
	var f := jet(3000, 240)
	f.throttle = 0.95
	var aim := Vector3.FORWARD
	var rate := Vector3.ZERO
	var worst := 0.0
	for i in int(10.0 / FM.STEP):
		var before := aim
		aim = aim.rotated(Vector3.UP, deg_to_rad(8.0) * FM.STEP)
		rate = Pilot.swing(before, aim, rate, FM.STEP, 0.2)
		var s := Pilot.steer(f, aim, rate)
		f.in_pitch = s.x
		f.in_roll = s.y
		f.in_yaw = s.z
		f.step(FM.STEP)
		if i > 5.0 / FM.STEP:
			worst = maxf(worst, rad_to_deg((-f.basis.z).angle_to(aim)))
	check("nose keeps up with a sweeping target, degrees behind", worst, 0, 1.0)


func settle_time(v: float, turn: float, up := 0.0) -> Array:
	var f := jet(2500, v)
	f.throttle = 0.7
	var aim := Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(turn)).rotated(Vector3.RIGHT, deg_to_rad(up))
	var t := 0.0
	var good := 0.0
	var rolled := 0.0
	while t < 15.0 and good < 0.4:
		fly(f, FM.STEP, aim)
		t += FM.STEP
		rolled = maxf(rolled, rad_to_deg(acos(clampf(f.basis.y.y, -1.0, 1.0))))
		good = good + FM.STEP if rad_to_deg((-f.basis.z).angle_to(aim)) < 1.5 else 0.0
	return [t - 0.4, rolled]


func handling() -> void:
	check("20 degree correction settles, s", settle_time(230, 20)[0], 0.5, 2.0)
	check("90 degree turn settles, s", settle_time(230, 90)[0], 3.0, 6.3)
	var down := settle_time(230, 0, -12)
	check("aiming slightly down keeps the jet upright, degrees tilted", down[1], 0, 40)
	check("aiming slightly down settles, s", down[0], 0.3, 3.5)


## Seconds to turn around, and how far it swings past, starting fast.
func turn_around(v: float, agility: float, degrees := 170.0) -> Array:
	var f := jet(1500, v)
	f.agility = agility
	f.throttle = 0.9
	f.power = 0.9
	var aim := Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(degrees))
	var t := 0.0
	while t < 25.0 and (-f.basis.z).angle_to(aim) > deg_to_rad(8.0):
		fly(f, FM.STEP, aim)
		t += FM.STEP
	var past := 0.0
	var most := 0.0
	for i in 360:
		fly(f, FM.STEP, aim)
		if i > 60:
			past = maxf(past, rad_to_deg((-f.basis.z).angle_to(aim)))
	return [t, past, f.speed]


func easy_turning() -> void:
	for v: float in [150.0, 220.0, 300.0, 380.0, 450.0]:
		var real := turn_around(v, 0.0)
		var easy := turn_around(v, 1.0)
		print("      at %d km/h: real %.1f s, easy %.1f s, speed left %d km/h" % [v * 3.6, real[0], easy[0], easy[2] * 3.6])
		check("easy turning at %d km/h, seconds to turn back" % (v * 3.6), easy[0], 2.0, 9.5 if v < 200.0 else 8.2)
		check("and it steadies, degrees off", easy[1], 0, 4.0)
		check("small correction at %d km/h, s" % (v * 3.6), turn_around(v, 1.0, 15.0)[0], 0.1, 1.2)


func aiming() -> void:
	var targets := {
		"right": Vector3(1, 0, 0), "left": Vector3(-1, 0, 0), "up": Vector3(0, 0.6, -1),
		"down": Vector3(0, -0.5, -1), "behind": Vector3(0.1, 0, 1), "slightly right": Vector3(0.1, 0, -1),
	}
	for name in targets:
		var f := jet(4000, 240)
		f.throttle = 0.95
		var aim: Vector3 = targets[name].normalized()
		fly(f, 14, aim)
		check("aim %s, degrees off" % name, rad_to_deg((-f.basis.z).angle_to(aim)), 0, 3)
		var wobble := 0.0
		for i in 240:
			fly(f, FM.STEP, aim)
			wobble = maxf(wobble, rad_to_deg((-f.basis.z).angle_to(aim)))
		check("aim %s, stays steady" % name, wobble, 0, 3)


## Every aircraft flies, turns and lands on its wheels in its own way.
func kinds() -> void:
	var expect := {        # top Mach low down, turn rate at its best, stall speed-ish pull at 110 m/s
		"f15": [1.05, 1.55, 15.0, 27.0], "su27": [1.05, 1.55, 16.0, 30.0], "a10": [0.45, 0.72, 12.0, 28.0], "bomber": [0.55, 0.90, 3.0, 12.0],
		"f22": [1.1, 1.8, 16.0, 30.0], "f14": [1.0, 2.1, 12.0, 28.0], "f35": [1.0, 1.5, 15.0, 29.0], "b2": [0.60, 0.92, 5.0, 16.0], "sr71": [0.95, 1.9, 4.0, 12.0],
	}
	for id: String in expect:
		var e: Array = expect[id]
		var k := JetKind.find(id)
		var f := jet(100, 200)
		f.apply(k)
		f.throttle = 1.0
		for i in 120:
			fly(f, 1.0)
			f.pos.y = 100.0
			f.vel.y = 0.0
			f.fuel = k.fuel * 0.5
		check("%s top Mach low down" % id, f.mach, e[0], e[1])
		if id == "sr71":
			var high := jet(20000, 700)
			high.apply(k)
			high.throttle = 1.0
			for i in 200:
				fly(high, 1.0)
				high.pos.y = 20000.0
				high.vel.y = 0.0
				high.fuel = k.fuel * 0.5
			check("sr71 top Mach very high up", high.mach, 2.8, 3.5)
		var t := jet(1000, 130.0 if id in ["a10", "bomber", "b2"] else 230.0)
		t.apply(k)
		t.basis = Basis(Vector3.BACK, deg_to_rad(-75.0))
		t.throttle = 1.0
		t.in_pitch = 1.0
		fly(t, 2.0)
		check("%s turn rate, deg/s" % id, rad_to_deg(t.omega.length()), e[2], e[3])
		var calm := jet(2000, 170)
		calm.apply(k)
		fly(calm, 10)
		check("%s hands-off height change, m" % id, calm.pos.y - 2000.0, -90, 90)
