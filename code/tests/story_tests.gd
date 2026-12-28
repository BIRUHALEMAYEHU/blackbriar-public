extends SceneTree
## Air show moves, the canyon, and the long missions flown by a robot.
## Run: godot --headless --path . -s tests/story_tests.gd -- <part> [part ...]     parts: speed boost runaway moves dodge canyon school chase operation strike revenge wolf

const DT := 1.0 / 60.0
var failed := 0
var battle: Battle
var me: PlayerJet
var island: Island
var robot: BotPilot
var deep: CanyonPilot


func check(label: String, value: float, low: float, high: float) -> void:
	var ok := value >= low and value <= high
	failed += int(not ok)
	print("%s  %s: %.2f (expected %.2f to %.2f)" % ["PASS" if ok else "FAIL", label, value, low, high])


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	island = Island.new()
	for metres: float in Island.BRIDGES:         # the world builds these when it draws them
		var place := Transform3D(Basis.looking_at(island.canyon_way(metres)), island.in_canyon(metres, 185.0))
		island.bridges.append([place, Vector3(360, 5, 9)])
		for side: float in [-1.0, 1.0]:
			island.bridges.append([place * Transform3D(Basis.IDENTITY, Vector3(side * 105.0, -58.0, 0)), Vector3(5.5, 126.0, 11.0)])
	battle = Battle.new()
	me = PlayerJet.new()
	me.setup(island)
	root.add_child(me)
	root.add_child(battle)
	battle.setup(island, me)
	battle.message.connect(func(t: String) -> void: print("      > ", t))
	me.input_locked = true
	for part in OS.get_cmdline_user_args():
		seed(4)
		battle.stop()
		var began := Time.get_ticks_msec()
		call(part)
		print("      %s took %.1f s" % [part, (Time.get_ticks_msec() - began) / 1000.0])
	print("ALL PASSED" if failed == 0 else "%d FAILED" % failed)
	printerr("tests finished")
	OS.kill(OS.get_process_id())


## How fast each jet is, high up where they are made for it.
func speed() -> void:
	for t: Array in [["f16", 11000.0, 2050, 2300], ["f14", 11000.0, 2350, 2650], ["f15", 11000.0, 2500, 2800], ["f22", 11000.0, 2250, 2550], ["su27", 11000.0, 2350, 2700], ["f35", 11000.0, 1750, 2050], ["sr71", 20000.0, 3250, 3800], ["mig29", 11000.0, 2250, 2600], ["mig31", 11000.0, 2700, 3100]]:
		var f := FlightModel.new()
		f.apply(JetKind.find(t[0]))
		f.spawn(Vector3(0, t[1], 0), 0.0, 620.0 if t[0] == "sr71" else 330.0)
		f.throttle = 1.0
		for i in 200 * 40:
			f.step(1.0 / 40.0)
			if i % 40 == 0:
				f.pos.y = t[1]
				f.vel.y = 0.0
				f.fuel = f.max_fuel * 0.6
		check("%s at %d m, km/h" % [t[0], t[1]], f.speed * 3.6, t[2], t[3])


## The supersonic boost near the ground: how soon and how fast, when it gets too hot, and that it cools again.
func boost() -> void:
	for id: String in JetKind.ALL:
		var k := JetKind.find(id)
		var f := FlightModel.new()
		f.apply(k)
		f.agility = 1.0
		f.spawn(Vector3(0, 600, 0), 0.0, 250.0)
		f.throttle = 1.0
		f.boost_wish = true
		var t := 0.0
		var to_2000 := 99.0
		var top := 0.0
		var hot := 0.0
		var again := 0.0
		var burnt := f.fuel
		while t < 75.0:
			f.step(FlightModel.STEP)
			t += FlightModel.STEP
			f.in_pitch = clampf((600.0 - f.pos.y) * 0.004 - f.vel.y * 0.02, -0.3, 0.3)
			top = maxf(top, f.speed * 3.6)
			if f.speed * 3.6 > 2000.0:
				to_2000 = minf(to_2000, t)
			if f.too_hot and hot == 0.0:
				hot = t
				burnt -= f.fuel
			if hot > 0.0 and again == 0.0 and not f.too_hot:
				again = t - hot
		if not k.has("dash"):
			check("%s has no boost, km/h" % id, top, 400, 1300)
			continue
		check("%s low down with the boost, km/h" % id, top, k.dash * 0.96, k.dash * 1.03)
		check("%s, seconds from 900 to 2000 km/h" % id, to_2000, 5, 17)
		check("%s, too hot after seconds" % id, hot, 28, 34)
		check("%s, cool again after seconds" % id, again, 11, 17)
		check("%s, part of the fuel used by then" % id, burnt / k.fuel, 0.01, 0.35)


## Whoever flies away with the boost: missiles from behind, and a computer pilot that follows.
func runaway() -> void:
	var hit := {}
	for fast: bool in [false, true]:
		hit[fast] = 0
		for i in 10:
			battle._begin("tasks", 1, "school")
			battle.left = {1: 99, 2: 0}
			me.choose("f16")
			me.start_at(Vector3(-4000, 2500, 2000), 0.4, 560.0 if fast else 300.0)
			me.fm.throttle = 1.0
			me.fm.power = 1.0
			me.fm.boost_wish = fast
			var target := battle.ground.add("truck", Vector2(-9000, 9000))
			var from := me.fm.pos + me.fm.basis * Vector3(randf_range(-300, 300), 100, 700.0 + i * 180.0)
			battle.missiles.launch_from(target, me, from, me.fm.vel)
			for k in 1100:
				me.fly_toward(Vector3(me.fm.vel.x, 0, me.fm.vel.z).normalized())
				battle.advance(DT)
				if battle.missiles.flying.is_empty() or me.damage.dead:
					break
			for part: String in Damage.PARTS:
				if me.damage.health[part] < 1.0:
					hit[fast] += 1
					break
	print("      hits of 10: normal %d, with the boost %d" % [hit[false], hit[true]])
	check("with the boost missiles hit less often", hit[true], 0, hit[false])
	battle.start(2)
	me.choose("mig31")
	me.start_at(Vector3(-15000, 2500, 0), -PI * 0.5, 300.0)
	var foe := battle.enemy
	foe.fm.spawn(me.fm.pos + Vector3(-3500, 0, 0), -PI * 0.5, 300.0)
	var fastest := 0.0
	me.fm.throttle = 1.0
	me.fm.boost_wish = true
	for k in int(35.0 / DT):
		me.fly_toward(Vector3(1, 0, 0))
		me.heat.reload()
		battle.advance(DT)
		fastest = maxf(fastest, foe.fm.speed * 3.6)
	check("an enemy follows at km/h", fastest, 1800, 2700)
	check("and does not fly into the ground", float(foe.fm.crashed), 0, 0)
	me.fm.boost_wish = false
	me.choose("f16")


func moves() -> void:
	for id: String in ["f16", "su27", "f22", "mig29", "mig31", "a10"]:
		me.choose(id)
		for push: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			for agile: float in [1.0, 0.0]:
				battle.stop()
				me.fm.agility = agile
				me.start_at(Vector3(-4000, 3200, 2000), 0.4, 170.0 if id == "a10" else 230.0)
				me.fm.throttle = 0.9
				var course := me.fm.vel.normalized()
				var from := me.fm.pos
				check("%s starts it" % id, float(me.do_trick(push)), 1, 1)
				var what := me.fm.stunt.what
				var t := 0.0
				var jump := 0.0
				var before := me.fm.basis
				var slowest := me.fm.speed
				while me.fm.stunt and t < 20.0:
					battle.advance(DT)
					t += DT
					jump = maxf(jump, before.get_rotation_quaternion().angle_to(me.fm.basis.get_rotation_quaternion()))
					before = me.fm.basis
					slowest = minf(slowest, me.fm.speed)
				var label := "%s %s%s" % [id, what, "" if agile > 0.5 else " (real turning)"]
				check(label + ", seconds", t, 1.0, 16.0)
				check(label + ", no sudden jump, degrees in one picture", rad_to_deg(jump), 0, 22)
				check(label + ", upright at the end", me.fm.basis.y.y, 0.9, 1.0)
				var back := course.dot(me.fm.vel.normalized())
				check(label + ", course kept or turned around", back, -1.0 if what in ["half_loop", "dive_loop"] else 0.97, -0.97 if what in ["half_loop", "dive_loop"] else 1.0)
				if what in ["cobra", "flip"]:
					check(label + ", brakes to km/h", slowest * 3.6, 250, 480)
				if what in ["half_loop", "dive_loop"]:
					check(label + ", metres up", (me.fm.pos.y - from.y) * (1.0 if what == "half_loop" else -1.0), 250, 2300)
				for i in 120:
					battle.advance(DT)
				check(label + ", flies on calmly, degrees between nose and path", rad_to_deg(absf(me.fm.alpha)), 0, 17)
	me.choose("b2")
	me.start_at(Vector3(-4000, 3200, 2000), 0.4, 200.0)
	check("a B-2 does not dance", float(me.do_trick(Vector2(1, 0))), 0, 0)
	me.choose("f16")
	me.start_at(Vector3(-4000, 350, 2000), 0.4, 230.0)
	check("no dive loop near the ground", float(me.do_trick(Vector2(0, -1))), 0, 0)
	me.set_easy_turns(true)


## Missiles from behind: how many hit when you roll at the right moment, too early, or not at all.
func dodge() -> void:
	battle._begin("tasks", 1, "school")
	battle.left = {1: 99, 2: 0}
	var target := battle.ground.add("truck", Vector2(-9000, 9000))
	var hit := {}
	for how: String in ["none", "early", "right"]:
		hit[how] = 0
		for i in 12:
			battle.missiles.clear()
			me.start_at(Vector3(-4000, 2500, 2000), 0.4, 240.0)
			me.fm.throttle = 0.8
			var from := me.fm.pos + me.fm.basis * Vector3(randf_range(-500, 500), randf_range(-200, 300), 1900.0)
			battle.missiles.launch_from(target, me, from, (me.fm.pos - from).normalized() * 420.0)
			var m := battle.missiles.flying[0]
			var rolled := false
			for k in 900:
				var left := Missiles.hits_in(m, me)
				if not rolled and (how == "early" and left < 5.0 or how == "right" and left < 1.6):
					rolled = me.do_trick(Vector2(1 if i % 2 else -1, 0))
				battle.advance(DT)
				if battle.missiles.flying.is_empty() or me.damage.dead:
					break
			var hurt := false
			for part: String in Damage.PARTS:
				hurt = hurt or me.damage.health[part] < 1.0
			hit[how] += int(hurt)
	print("      hits of 12: no move %d, too early %d, right moment %d" % [hit.none, hit.early, hit.right])
	check("without a move they hit", hit.none, 9, 12)
	check("too early does not help much", hit.early, 6, 12)
	check("a roll at the right moment saves you", hit.right, 0, 0)


## Computer pilots fly the whole canyon both ways without touching anything.
func canyon() -> void:
	for level in 3:
		battle._begin("tasks", level, "canyon")
		var team: Array[Jet] = []
		for i in 4:
			var jet := Jet.new()
			jet.team = 2
			jet.brain = CanyonPilot.new()
			jet.build(island, true, "su27")
			jet.load_lightly()
			jet.set_meta("skill", level)
			battle.add_jet(jet)
			var pilot := jet.brain as CanyonPilot
			pilot.island = island
			pilot.way = 1.0 if i < 2 else -1.0
			pilot.row = -35.0 if i % 2 else 35.0
			var metres := 700.0 + i * 300.0 if i < 2 else 28300.0 - i * 300.0
			var dir := island.canyon_way(metres) * pilot.way
			jet.fm.agility = 1.0
			jet.fm.spawn(island.in_canyon(metres, 170.0, pilot.row), atan2(-dir.x, -dir.z), 240.0)
			pilot.reset(level)
			jet.reset()
			jet.active = true
			team.append(jet)
		me.start_at(Vector3(-9000, 3000, 9000), 0.0)
		var out := 0
		for k in int(190.0 / DT):
			for jet in team:
				if not jet.fm.crashed and not jet.brain.out:
					jet.foe = null
					jet.advance(DT, battle.bullets, battle.missiles)
			out = 0
			for jet in team:
				out += int(jet.brain.out)
			if out == 4:
				break
		check("level %d: came through the canyon alive, of 4" % level, out, 4, 4)


# --- a robot flies the long missions ---

func _robot(level := 2) -> void:
	robot = BotPilot.new()
	robot.reset(level)
	deep = CanyonPilot.new()
	deep.island = island
	deep.reset(level)


func _nearest(only_seen := false) -> Jet:
	var best: Jet = null
	for f in battle.tasks.foes:
		if f.damage.dead or f.fm.crashed or only_seen and f.fm.pos.distance_to(me.fm.pos) > 4000.0:
			continue
		if best == null or f.fm.pos.distance_to(me.fm.pos) < best.fm.pos.distance_to(me.fm.pos):
			best = f
	return best


func _toward(p: Vector3, height: float) -> void:
	var to := Vector3(p.x - me.fm.pos.x, 0, p.z - me.fm.pos.z).normalized()
	var want := (to + Vector3.UP * clampf((height - me.fm.pos.y) / 900.0, -0.35, 0.35)).normalized()
	var ground := maxf(island.land_height(me.fm.pos.x + me.fm.vel.x * 4.0, me.fm.pos.z + me.fm.vel.z * 4.0), 0.0)
	if me.fm.pos.y < ground + 220.0:
		want = (to + Vector3.UP * 0.7).normalized()
	me.fly_toward(want)
	me.fm.throttle = 0.85


func _fly() -> void:
	var tasks := battle.tasks
	var leg := tasks.leg
	me.gun.trigger = false
	me.fm.boost_wish = false
	me._trick_wait -= DT               # the keys do this, and they are locked here
	if me.threat and Missiles.hits_in(me.threat, me) < 1.6 and me.fm.stunt == null and not me.fm.on_ground:
		me.do_trick(Vector2(1, 0))
	if me.fm.stunt:
		return
	var foe := _nearest()
	match leg.kind:
		"chase", "run":
			deep.metres = -1.0 if deep.metres < 0.0 else deep.metres
			deep.way = leg.canyon[1] if leg.kind == "chase" else tasks.best_way
			var dir := island.canyon_way(island.canyon_spot(me.fm.pos)) * deep.way
			if me.fm.vel.normalized().dot(dir) < -0.3 and me.fm.pos.y < 400.0:
				me.do_trick(Vector2(0, 1))
				return
			deep.hunting = leg.kind == "chase"
			deep.out = false
			deep.locked = me.heat.locked()
			deep.fly(me.fm, foe.fm if foe and deep.hunting else null, island.ground, DT)
			if leg.kind == "run":
				me.fm.throttle = clampf((315.0 - me.fm.speed) * 0.05 + 0.7, 0.1, 1.0)
			me.gun.trigger = deep.trigger
			if deep.want_missile and me.heat.fire(me, battle.missiles):
				deep.missile_away()
		"kill", "wolf":
			robot.threat = me.threat
			robot.locked = me.heat.locked()
			robot.fly(me.fm, foe.fm if foe else null, island.ground, DT)
			me.gun.trigger = robot.trigger
			if robot.want_missile and me.heat.fire(me, battle.missiles):
				robot.missile_away()
		"trick":
			if leg.what == "dive" and me.fm.pos.y < 1900.0:
				_toward(me.fm.pos + me.fm.vel, 2500.0)
			elif me._trick_wait <= 0.0 and tasks.clock > 1.5:
				me.do_trick({"roll": Vector2(1, 0), "back": Vector2(0, 1), "dive": Vector2(0, -1)}[leg.what])
			else:
				_toward(me.fm.pos + me.fm.vel, 1900.0)
		"fast":
			me.fly_toward(Vector3(me.fm.vel.x, clampf((1800.0 - me.fm.pos.y) * 0.05, -30.0, 30.0), me.fm.vel.z).normalized())
			me.fm.throttle = 1.0
			me.fm.boost_wish = true
		"dodge":
			_toward(Vector3(-2000, 0, 2000).rotated(Vector3.UP, tasks.clock * 0.02), 2000.0)
		"bridges":
			var k := island.canyon_spot(me.fm.pos)
			if island.in_canyon(k, me.fm.pos.y).distance_to(me.fm.pos) > 250.0 or me.fm.pos.y > 420.0:
				var entry := island.in_canyon(clampf(k + 1300.0, 0.0, 28000.0), 380.0)      # drop in along the river
				_toward(Vector3(entry.x, 0, entry.z), 1300.0 if Vector2(entry.x - me.fm.pos.x, entry.z - me.fm.pos.z).length() > 1600.0 else 380.0)
				me.fm.throttle = 0.6
			else:
				deep.metres = k
				deep.way = 1.0
				deep.hunting = false
				deep.fly(me.fm, null, island.ground, DT)
		"destroy":
			var best: GroundTarget = null
			for t in battle.ground.targets:
				if t.objective and not t.dead and (best == null or t.position.distance_to(me.fm.pos) < best.position.distance_to(me.fm.pos)):
					best = t
			if best:
				me.weapon = PlayerJet.GUIDED
				var gap := best.position.distance_to(me.fm.pos)
				_leaving = gap < 2000.0 or _leaving and gap < 6500.0      # far enough out to aim again
				if _leaving:
					_toward(me.fm.pos + me.fm.vel, 2200.0)
				else:
					me.fly_toward((best.position - me.fm.pos).normalized() if best.position.distance_to(me.fm.pos) < 5000.0 and me.fm.pos.y > 1200.0 else (best.position + Vector3.UP * 2200.0 - me.fm.pos).normalized())
					me.fm.throttle = 0.7
					if me.stores.locked():
						me.stores.fire_guided(me, battle.ground)
		"climb":
			me.fm.throttle = 1.0
			me.fly_toward(Vector3(0, 0.02 if me.fm.speed < 85.0 else 0.3, -1).normalized())
			if not me.fm.on_ground and me.fm.pos.y > 80.0:
				me.fm.gear_down = false
		_:
			_toward(tasks.mark, 1300.0)
	me.aim = -me.fm.basis.z


var _leaving := false


## Flies the mission, from one job up to another.
func _mission(what: String, level: int, limit: float, from := 0, until := 99) -> void:
	_robot()
	battle.start_mission(what, level)
	me.gun.endless = true
	me.heat.endless = true
	me.stores.endless = true
	if from > 0:
		if what == "operation":
			battle.tasks._op_targets()
		battle.tasks.foes.clear()
		battle.tasks.at = from
		battle.tasks.again()
	var t := 0.0
	var lost := 0
	var was := -1
	var waited := 0.0
	while t < limit and battle.result == "" and battle.tasks.at < until:
		if battle.tasks.at != was:
			was = battle.tasks.at
			print("      %4.0f s  %s" % [t, battle.tasks.title()])
		if me.damage.dead:
			waited += DT
			if waited > 3.0:
				waited = 0.0
				lost += 1
				print("      lost: ", me.damage.cause, " at ", me.fm.pos.round(), " canyon ", roundi(island.canyon_spot(me.fm.pos)))
				battle.left[1] = 4
				battle.place_player()
				_robot()
		else:
			_fly()
		battle.advance(DT)
		t += DT
	print("      %s: %s after %.1f minutes, %d jets lost" % [what, battle.result, t / 60.0, lost])
	check(what + " can be finished", float(battle.result == "MISSION COMPLETE" or battle.tasks.at >= until), 1, 1)
	check(what + ", jets the robot lost", lost, 0, 5)


func school() -> void:
	_mission("school", 1, 420.0)


func chase() -> void:
	_mission("canyon", 1, 700.0)


func operation() -> void:
	_mission("operation", 1, 700.0, 0, 4)


## The rest of the same mission: the headquarters, and then their revenge and the way home.
func strike() -> void:
	_mission("operation", 1, 900.0, 4, 5)


func revenge() -> void:
	_mission("operation", 1, 900.0, 5)


func wolf() -> void:
	_mission("wolf", 1, 900.0)
