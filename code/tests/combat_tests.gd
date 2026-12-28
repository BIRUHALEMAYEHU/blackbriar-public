extends SceneTree
## Run everything: godot --headless --path . -s tests/combat_tests.gd
## Or one part, so parts can run at the same time: add  -- guns   (or bots, missiles)

const PARTS := {
	"guns": ["rounds_meet_target", "gun_hits", "parts", "damage_effects", "aim_help", "bot_kills_easy_target", "bot_beats_turning_target"],
	"bots": ["bots_fight", "bot_comes_back"],
	"missiles": ["missiles_hit", "missiles_range", "bot_over_mountains"],
}

const DT := 1.0 / 60.0
var failed := 0
var island: Island
var hits := 0


func check(label: String, value: float, low: float, high: float) -> void:
	var ok := value >= low and value <= high
	if not ok:
		failed += 1
	print("%s  %s: %.2f (expected %.2f to %.2f)" % ["PASS" if ok else "FAIL", label, value, low, high])


func _init() -> void:
	island = Island.new()
	var wanted := OS.get_cmdline_user_args()
	for part in PARTS:
		if not wanted.is_empty() and not wanted.has(part):
			continue
		for test: String in PARTS[part]:
			seed(12)                       # each test stands alone, so parts can run side by side
			var began := Time.get_ticks_msec()
			call(test)
			print("      %s took %.1f s" % [test, (Time.get_ticks_msec() - began) / 1000.0])
	print("ALL PASSED" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed else 0)


func jet(at: Vector3, heading: float, v := 230.0, level := -1) -> Jet:
	var j := Jet.new()
	j.fm.ground = island.ground
	j.fm.spawn(at, heading, v)
	j.reset()
	if level >= 0:
		j.brain = BotPilot.new()
		j.brain.reset(level)
	return j


func guns(jets: Array) -> Bullets:
	var b := Bullets.new()
	b.targets = jets
	hits = 0
	b.struck.connect(func(target: Jet, shooter: Jet, _spot: Vector3, part: String) -> void:
		hits += 1
		target.take_hit(part, shooter))
	return b


func rounds_meet_target() -> void:
	var from := Vector3(0, 3000, 0)
	var my_vel := Vector3(0, 0, -240)
	var foe := Vector3(250, 3080, -700)
	var foe_vel := Vector3(-180, 20, -120)
	var aim := (Bullets.lead_point(from, my_vel, foe, foe_vel) - from).normalized()
	var v := my_vel + aim * Bullets.MUZZLE
	var p := from
	var best := 1e9
	for i in 2000:
		v -= v * (v.length() * Bullets.DRAG * 0.001)
		v.y -= FlightModel.G * 0.001
		p += v * 0.001
		foe += foe_vel * 0.001
		best = minf(best, p.distance_to(foe))
	check("aim mark leads a crossing jet, miss in m", best, 0, 6)


func gun_hits() -> void:
	var me := jet(Vector3(-6000, 3000, 400), 0.0)
	var foe := jet(Vector3(-6000, 3000, 0), 0.0)
	var b := guns([me, foe])
	for i in 180:
		var s := AimPilot.steer(me.fm, Bullets.lead_point(me.fm.pos, me.fm.vel, foe.fm.pos, foe.fm.vel) - me.fm.pos)
		me.fm.in_pitch = s.x
		me.fm.in_roll = s.y
		me.gun.trigger = i > 140
		if i == 140:
			check("nose settles on the aim mark, degrees off", rad_to_deg((-me.fm.basis.z).angle_to(Bullets.lead_point(me.fm.pos, me.fm.vel, foe.fm.pos, foe.fm.vel) - me.fm.pos)), 0, 0.25)
		me.advance(DT, b)
		foe.advance(DT, b)
		b.step(DT)
	check("hits from a steady burst at 400 m", hits, 4, 40)
	check("ammo used in 0.65 s", Gun.FULL - me.gun.ammo, 50, 80)
	me.gun.trigger = true
	for i in 420:
		me.advance(DT, b)
		b.step(DT)
	check("ammo runs out", me.gun.ammo, 0, 0)
	b.free()
	me.free()
	foe.free()


func parts() -> void:
	var places := {Vector3(-3, 0, 1): Damage.WING_L, Vector3(3, 0, 1): Damage.WING_R, Vector3(0, 0, 5): Damage.ENGINE, Vector3(0, 0, 0): Damage.FUEL, Vector3(0, 0.3, -5): Damage.COCKPIT}
	var right := 0
	for p: Vector3 in places:
		right += int(Damage.part_at(p) == places[p] and Bullets.inside_jet(p))
	check("hits land on the right part", right, 5, 5)
	check("a near miss is a miss", float(Bullets.inside_jet(Vector3(3, 2, 0)) or Bullets.inside_jet(Vector3(4, 0, -3))), 0, 0)


func damage_effects() -> void:
	var b := guns([])
	var j := jet(Vector3(-6000, 4000, 0), 0.0)
	j.fm.throttle = 0.8
	j.damage.hit(Damage.WING_L, 0.5)
	j.damage.hit(Damage.FUEL, 0.5)
	var fuel := j.fm.fuel
	for i in 60:
		j.advance(DT, b)
	check("damaged left wing drops, slope of wings", j.fm.basis.x.y, 0.05, 1.0)
	check("holed tank leaks, kg in 1 s", fuel - j.fm.fuel, 5, 12)
	j.damage.hit(Damage.WING_L, 1.0)
	for i in 60 * 9:
		j.advance(DT, b)
	check("jet without a wing is lost", float(j.damage.dead and j.fm.crashed), 1, 1)
	j.free()
	b.free()


func bot_kills_easy_target() -> void:
	for level in 3:
		var bot := jet(Vector3(-6000, 3000, 2500), 0.0, 230.0, level)
		var foe := jet(Vector3(-6000, 3200, 0), 0.4)
		foe.fm.throttle = 0.7
		bot.foe = foe
		var b := guns([bot, foe])
		var t := 0.0
		while not foe.damage.dead and t < 90.0:
			bot.advance(DT, b)
			foe.advance(DT, b)
			b.step(DT)
			t += DT
		check("%s enemy shoots down a straight flyer, s" % BotPilot.LEVELS[level].name, t, 4, 89)
		b.free()
		bot.free()
		foe.free()


## A new player pulling a steady 4G turn should be in real danger from Hard, less from Easy.
func bot_beats_turning_target() -> void:
	for level: int in [0, 1, 2]:
		var total := 0.0
		for k in 3:
			var bot := jet(Vector3(-6000, 3000, 1500), 0.6 * k, 230.0, level)
			var foe := jet(Vector3(-6000, 3000, 0), 1.5 + k)
			bot.foe = foe
			var b := guns([bot, foe])
			var t := 0.0
			while not foe.damage.dead and t < 80.0:
				var bank := deg_to_rad(75.0) - atan2(-foe.fm.basis.x.y, foe.fm.basis.y.y)
				foe.fm.in_roll = clampf(bank * 1.5, -1.0, 1.0)
				foe.fm.in_pitch = 0.42 + clampf(-foe.fm.vel.y * 0.01, -0.2, 0.2)
				foe.fm.throttle = 0.92
				bot.advance(DT, b)
				foe.advance(DT, b)
				b.step(DT)
				t += DT
			total += t
			b.free()
			bot.free()
			foe.free()
		check("%s enemy against a 4G turn, average s" % BotPilot.LEVELS[level].name, total / 3.0, 5, [81.0, 78.0, 60.0][level])


func bots_fight() -> void:
	var hit_ground := 0
	var ended := 0
	var slow := 0.0
	var steps := 0
	for round_number in 4:
		var one := jet(Vector3(-2000, 1500, 0), 0.3 * round_number, 230.0, 2)
		var two := jet(Vector3(1000, 1500, -2500), 2.0 + round_number, 230.0, 1)
		one.foe = two
		two.foe = one
		var b := guns([one, two])
		var t := 0.0
		while t < 90.0 and not one.damage.dead and not two.damage.dead:
			for j: Jet in [one, two]:
				j.advance(DT, b)
				slow += float(j.fm.indicated_speed() < 90.0)
				steps += 1
				if j.fm.crashed and j.last_hit_by == null:
					hit_ground += 1
			b.step(DT)
			t += DT
		print("      fight %d: %s after %.0f s, last modes %s / %s" % [round_number + 1, "hard won" if two.damage.dead else ("normal won" if one.damage.dead else "no winner"), t, one.brain.mode, two.brain.mode])
		ended += int(one.damage.dead or two.damage.dead)
		b.free()
		one.free()
		two.free()
	check("dogfights that hit the ground undamaged", hit_ground, 0, 0)
	check("dogfights with a winner in 90 s, of 4", ended, 1, 4)
	check("time spent dangerously slow, %", slow * 100.0 / steps, 0, 8)


## After a head-on pass, how long until the enemy is pointing at you again?
func bot_comes_back() -> void:
	for level in 3:
		var total := 0.0
		for k in 3:
			var bot := jet(Vector3(-6000, 3000 + k * 80, -2500), PI, 260.0, level)
			var foe := jet(Vector3(-5900, 3000, 2500), 0.0, 250.0)
			bot.foe = foe
			foe.fm.throttle = 0.8
			var b := guns([])
			var passed := false
			var t := 0.0
			var since := 0.0
			while t < 90.0:
				bot.advance(DT, b)
				foe.advance(DT, b)
				t += DT
				var to := foe.fm.pos - bot.fm.pos
				if not passed and to.dot(foe.fm.vel) > 0.0 and to.length() < 1500.0:
					passed = true
				if passed:
					since += DT
					if (-bot.fm.basis.z).angle_to(to) < deg_to_rad(12.0):
						break
			total += since
			b.free()
			bot.free()
			foe.free()
		check("%s enemy turns back after a pass, s" % BotPilot.LEVELS[level].name, total / 3.0, 3, [17.0, 15.0, 13.0][level])


## A shaky human hand on the mouse, with and without aim help.
func aim_help() -> void:
	var scores := {}
	for help: bool in [false, true]:
		var total := 0
		for k in 4:
			var me := PlayerJet.new()
			me.fm.ground = island.ground
			me.fm.spawn(Vector3(-6000, 3000, 600), 0.0, 240.0)
			me.reset()
			me.aim_help = help
			me.hit_help = 1.0 if help else 0.0
			var foe := jet(Vector3(-6000, 3000, 0), 0.2 * k, 230.0)
			var b := guns([foe])
			var seen := Vector3.FORWARD
			for i in 60 * 6:
				foe.fm.in_roll = clampf((deg_to_rad(60.0) - atan2(-foe.fm.basis.x.y, foe.fm.basis.y.y)) * 1.5, -1.0, 1.0)
				foe.fm.in_pitch = 0.2
				foe.fm.throttle = 0.8
				var mark := Bullets.lead_point(me.fm.pos, me.fm.vel, foe.fm.pos, foe.fm.vel, foe.fm.turn_push())
				seen = seen.slerp((mark - me.fm.pos).normalized(), 0.07).normalized()
				var shake := Vector3(sin(i * 0.05 + k), cos(i * 0.037), 0) * deg_to_rad(1.1)
				me.aim = (seen + me.fm.basis * shake).normalized()
				me.gun_mark = mark
				var before := me._aim_before
				me._aim_rate = AimPilot.swing(before, me.aim, me._aim_rate, DT, 0.2)
				me._aim_before = me.aim
				me.fly_toward(me._helped_aim(DT))
				me.fm.throttle = 0.85
				for s in 2:
					me.fm.step(FlightModel.STEP)
				me.gun.trigger = i > 60 and i % 60 < 30
				me.gun.step(DT, me, b)
				foe.advance(DT, b)
				b.step(DT)
				foe.damage.repair()
			total += hits
			b.free()
			me.audio.free()
			me.free()
			foe.free()
		scores[help] = total
	print("      shaky hand: %d hits without help, %d with" % [scores[false], scores[true]])
	check("aim help multiplies hits", float(scores[true]) / maxf(scores[false], 1.0), 2.0, 100.0)


func missile_shots(count: int, dist: float, behind: bool, reaction: String) -> float:
	var killed := 0
	for i in count:
		var me := jet(Vector3(-6000, 3000, dist), 0.0, 240.0)
		var foe := jet(Vector3(-6000 + i * 10, 3000 + i * 5, 0), 0.0 if behind else PI, 240.0)
		foe.fm.throttle = 0.8
		foe.fm.power = 0.8
		if reaction == "burner":
			foe.fm.throttle = 1.0
			foe.fm.power = 1.0
		var sky := Missiles.new()
		sky.jets = [me, foe]
		var hurt := [false]
		sky.burst.connect(func(_at: Vector3, target: Jet, _s: Jet, _miss: float) -> void: hurt[0] = hurt[0] or target == foe)
		sky.launch(me, foe, me.fm.pos)
		var t := 0.0
		while sky.flying.size() > 0 and t < 20.0:
			if reaction != "":
				if foe.threat and foe.threat.pos.distance_to(foe.fm.pos) < 1500.0:
					if reaction != "burner":
						foe.fm.throttle = 0.4
					if reaction != "turn only":
						foe.heat.drop(foe, sky)
				if foe.threat and foe.threat.pos.distance_to(foe.fm.pos) < 1500.0 and reaction != "flares only":
					foe.fm.in_roll = clampf((deg_to_rad(80.0) - atan2(-foe.fm.basis.x.y, foe.fm.basis.y.y)) * 1.5, -1.0, 1.0)
					foe.fm.in_pitch = 0.8
			foe.heat._flare_wait -= DT
			foe.fm.step(FlightModel.STEP)
			foe.fm.step(FlightModel.STEP)
			sky.step(DT)
			t += DT
		killed += int(hurt[0])
		sky.free()
		me.free()
		foe.free()
	return 100.0 * killed / count


func missiles_hit() -> void:
	check("missile from behind at 1.5 km, no reaction, % hit", missile_shots(12, 1500, true, ""), 90, 100)
	check("missile head-on at 2 km, no reaction, % hit", missile_shots(12, 2000, false, ""), 75, 100)
	check("flares, low power and a hard turn, % hit", missile_shots(40, 1800, true, "flares"), 0, 35)
	check("turning without flares, % hit", missile_shots(20, 1800, true, "turn only"), 50, 100)
	check("flares without turning, % hit", missile_shots(40, 1800, true, "flares only"), 10, 70)
	check("flares but afterburner left on, % hit", missile_shots(40, 1800, true, "burner"), 30, 95)


func missiles_range() -> void:
	check("missile from behind at 7 km cannot catch up, % hit", missile_shots(4, 7000, true, ""), 0, 0)
	var sky := Missiles.new()
	var me := jet(Vector3(0, 3000, 0), 0.0)
	var foe := jet(Vector3(0, 3000, -3000), 0.0)
	foe.fm.power = 0.8
	check("locks a jet from behind at 3 km", float(sky.can_lock(me.fm, foe.fm)), 1, 1)
	foe.fm.power = 0.05
	check("cannot lock an idle engine at 3 km", float(sky.can_lock(me.fm, foe.fm)), 0, 0)
	foe.fm.power = 0.8
	sky.to_sun = Vector3(0, 0.01, -1).normalized()
	check("the sun hides a jet", float(sky.can_lock(me.fm, foe.fm)), 0, 0)
	sky.free()
	me.free()
	foe.free()


func bot_over_mountains() -> void:
	var b := guns([])
	var crashed := 0
	for i in 4:
		var j := jet(Vector3(4000 + i * 1500, 1700, 6000 - i * 3000), i * 1.5, 230.0, 1)
		for k in 60 * 60:
			j.advance(DT, b)
		crashed += int(j.fm.crashed)
		j.free()
	b.free()
	check("patrols that hit a mountain", crashed, 0, 0)
