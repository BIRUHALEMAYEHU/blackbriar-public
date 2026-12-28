class_name Tasks
extends RefCounted
## Long missions: one job after another without a break. If you are shot down, you start again from the job you were at.
## A job: { title, kind, note, ... }. The kinds are the functions that begin with _do_.

var battle: Battle
var on := false
var legs: Array = []
var at := 0                            # which job
var leg: Dictionary = {}
var clock := 0.0                       # seconds in this job
var note := ""
var mark := Vector3.INF                # where to go
var mark_text := ""
var foes: Array[Jet] = []              # who belongs to this job
var count := 0                         # moves made, missiles dodged, bridges passed
var spared := false
var best_way := 1.0
var _wait := 0.0
var _side := {}                        # bridge -> which side of it you were on
var _launcher: GroundTarget


func _init(p_battle: Battle) -> void:
	battle = p_battle


func clear() -> void:
	on = false
	legs = []
	leg = {}
	foes.clear()
	mark = Vector3.INF
	mark_text = ""
	note = ""
	_launcher = null
	spared = false


func begin(list: Array) -> void:
	clear()
	on = true
	legs = list
	at = 0
	_enter(true)


func title() -> String:
	return "%d/%d  %s" % [mini(at + 1, legs.size()), legs.size(), leg.get("title", "")]


## fresh: you were put here just now, so you are placed too. jets: how many enemies, if not all of them.
func _enter(fresh: bool, jets := -1) -> void:
	leg = legs[at]
	clock = 0.0
	count = 0
	_wait = 3.0
	_side.clear()
	note = leg.get("note", "")
	mark = Vector3.INF
	mark_text = ""
	var kept: Array[Jet] = []
	for f in foes:
		if not is_instance_valid(f) or not f in battle.others:
			continue
		if leg.get("keep", false) and not fresh and not f.damage.dead and not f.fm.crashed:
			f.brain = BotPilot.new()           # out of the canyon they fight like anybody
			f.brain.reset(battle.level)
			kept.append(f)
		else:
			battle.remove_jet(f)
	foes = kept
	if fresh:
		_place()
	if leg.has("setup"):
		leg.setup.call()
	if leg.has("say"):
		battle.news.emit(leg.say)
	for i in range(foes.size(), leg.get("jets", 0) if jets < 0 else jets):
		_add_foe(i)
	if leg.get("moves", false):
		note = {"back": "Hold Space and press S", "roll": "Hold Space and press A or D", "dive": "Climb above 1500 m, then hold Space and press W"}[leg.what]


## Back to the start of the job you were at. Those you have shot down stay down.
func again() -> void:
	battle.missiles.clear()
	battle.bullets.clear()
	if leg.kind == "run" and leg.has("canyon") and clock > 5.0:      # go on from about where you were
		var way := best_way
		if leg.canyon[1] != way:
			leg.canyon = [battle.island.canyon_length() - leg.canyon[0], way]
		var spot := battle.island.canyon_spot(battle.player.fm.pos) - way * 700.0
		for b: float in Island.BRIDGES:
			if absf(spot - b) < 600.0:
				spot = b - way * 600.0
		spot = clampf(spot, 1500.0, battle.island.canyon_length() - 1500.0)
		if (spot - leg.canyon[0]) * way > 0.0:
			leg.canyon = [spot, way]
	_enter(true, alive() if leg.kind in ["kill", "chase"] and not foes.is_empty() else -1)


func _next() -> void:
	battle.message.emit(leg.get("cheer", "Well done"))
	battle.player.audio.shot("click", 0.8)
	at += 1
	if at >= legs.size():
		at = legs.size() - 1
		mark = Vector3.INF
		battle._finish("MISSION COMPLETE", legs[-1].get("end", "Mission complete"))
		return
	battle.player.heat.reload()            # enough to fire for the next job
	battle.player.gun.reload()
	battle.player.stores.reload()
	_enter(false)


func _place() -> void:
	var me := battle.player
	var island := battle.island
	if leg.has("canyon"):                  # [metres along, direction]
		var way: float = leg.canyon[1]
		var dir := island.canyon_way(leg.canyon[0]) * way
		me.start_at(island.in_canyon(leg.canyon[0], 170.0), atan2(-dir.x, -dir.z), 240.0)
	elif leg.get("runway", false):
		me.start_on_runway()
	else:
		var p: Vector3 = leg.get("from", Vector3(-5500, 1500, 1000))
		p.y = maxf(p.y, maxf(island.land_height(p.x, p.z), 0.0) + 600.0)
		me.start_at(p, leg.get("heading", -PI * 0.5), 240.0)


func _add_foe(i: int) -> void:
	var island := battle.island
	var me := battle.player.fm
	var deep: bool = leg.get("in_canyon", false)
	var jet := Jet.new()
	jet.team = 2
	jet.pilot_name = leg.get("names", ["Viper", "Raven", "Hornet", "Jackal", "Cobra"])[i]
	jet.brain = CanyonPilot.new() if deep else BotPilot.new()
	jet.build(island, true, "mig29" if i % 2 == 1 and not leg.get("ace", false) else "su27")
	jet.load_lightly()
	jet.set_meta("skill", battle.level)
	battle.add_jet(jet)
	foes.append(jet)
	var spot: Vector3
	var dir: Vector3
	if deep:
		var pilot := jet.brain as CanyonPilot
		pilot.island = island
		pilot.hunting = leg.get("hunting", false)
		var mine := island.canyon_spot(me.pos)
		if pilot.hunting:                  # toward the end that is farther away, with them behind you
			pilot.way = best_way
		else:
			pilot.way = leg.canyon[1]
		pilot.row = [-35.0, 35.0, 0.0][i % 3]
		var gap := 1100.0 + i * 260.0
		var metres := clampf(mine + pilot.way * (-gap if pilot.hunting else gap), 200.0, island.canyon_length() - 200.0)
		spot = island.in_canyon(metres, 170.0 + i * 25.0, pilot.row)
		dir = island.canyon_way(metres) * pilot.way
		jet.fm.agility = 1.0
	else:
		var away: Vector3 = leg.get("foes_from", Vector3.INF)
		if away == Vector3.INF:
			var f := Vector3(me.vel.x, 0, me.vel.z).normalized()
			away = me.pos + f * 5500.0
		spot = away + Vector3(randf_range(-500, 500), 0, i * 420.0 - 400.0)
		spot.x = clampf(spot.x, -17000.0, 17000.0)
		spot.z = clampf(spot.z, -17000.0, 17000.0)
		spot.y = maxf(maxf(island.land_height(spot.x, spot.z), 0.0) + 1400.0, spot.y)
		dir = (me.pos - spot).normalized()
	jet.fm.spawn(spot, atan2(-dir.x, -dir.z), 240.0)
	jet.brain.reset(battle.level)
	jet.reset()
	jet.active = true
	if leg.get("ace", false):
		jet.brain.ace = true
		jet.kind = jet.kind.duplicate()
		jet.kind.tough = [0.30, 0.22, 0.17][battle.level]
		jet.heat.max_flares = 90
		jet.heat.reload()


func alive() -> int:
	var n := 0
	for f in foes:
		n += int(not f.damage.dead and not f.fm.crashed)
	return n


func step(dt: float) -> void:
	if not on or battle.result != "" or leg.is_empty():
		return
	var me := battle.player
	if me.damage.dead or me.fm.crashed:
		return
	clock += dt
	if call("_do_" + String(leg.kind), dt, me):
		_next()


# --- the kinds of jobs. Each returns true when it is done ---

func _do_fly(_dt: float, me: PlayerJet) -> bool:
	mark = leg.spot
	mark_text = leg.get("name", "")
	var gap := Vector2(mark.x - me.fm.pos.x, mark.z - me.fm.pos.z).length()
	return gap < leg.get("near", 900.0) and not me.fm.on_ground


func _do_climb(_dt: float, me: PlayerJet) -> bool:
	return me.fm.pos.y > leg.height


func _do_kill(_dt: float, _me: PlayerJet) -> bool:
	note = "%d left" % alive()
	return alive() == 0


## They must not get out of the canyon.
func _do_chase(_dt: float, me: PlayerJet) -> bool:
	var far := 0.0
	for f in foes:
		if f.damage.dead or f.fm.crashed:
			continue
		if f.brain.out:
			battle.message.emit("One got away. Once more, from the start of the canyon")
			again()
			return false
		far = maxf(far, f.brain.metres)
	var left := (battle.island.canyon_length() - far) / 1000.0 if leg.canyon[1] > 0.0 else far / 1000.0
	note = "%d left. The canyon ends in %.0f km" % [alive(), left]
	_high_warning(me)
	return alive() == 0


## Fly to the far end with whoever is behind you, below the rim.
func _do_run(dt: float, me: PlayerJet) -> bool:
	var island := battle.island
	var spot := island.canyon_spot(me.fm.pos)
	var left := island.canyon_length() - spot if best_way > 0.0 else spot
	var ahead := clampf(spot + best_way * 1500.0, 0.0, island.canyon_length())
	mark = island.in_canyon(ahead, 150.0)
	mark_text = "Way out" if left < 1600.0 else ""
	note = "%.1f km to the way out" % (left / 1000.0)
	_high_warning(me)
	_wait -= dt
	return left < 700.0


func _high_warning(me: PlayerJet) -> void:
	if battle.ground.seen:
		note = "RADAR SEES YOU: go below %d m over the river" % battle.ground.hidden_below(me)


func _do_trick(_dt: float, _me: PlayerJet) -> bool:
	return count >= leg.get("times", 1)


func _do_fast(_dt: float, me: PlayerJet) -> bool:
	var fm := me.fm
	note = "Too hot. Let it cool, then hold Shift again" if fm.too_hot else "Keep holding Shift!  %d of %d km/h" % [roundi(fm.speed * 3.6), roundi(FAST)] if fm.boost > 0.0 else "Hold Shift. At full throttle keep holding it: the boost starts"
	return fm.speed * 3.6 >= FAST


## Called when you begin an air show move.
func moved(what: String) -> void:
	if leg.get("moves", false) and (leg.what == "roll" and what == "BARREL ROLL" or leg.what == "dive" and what == "DIVE LOOP" or leg.what == "back" and not what in ["BARREL ROLL", "DIVE LOOP"]):
		count += 1


func dodged() -> void:
	if leg.get("kind", "") == "dodge":
		count += 1


## Harmless missiles come from behind, one at a time.
func _do_dodge(dt: float, me: PlayerJet) -> bool:
	note = "Roll away when it says NOW:  %d of %d" % [count, leg.times]
	if me.threat == null:
		_wait -= dt
	if _wait < 0.0:
		_wait = 4.0
		var from := me.fm.pos + me.fm.basis.z * 1900.0 + Vector3.UP * 250.0
		from.y = maxf(from.y, battle.island.land_height(from.x, from.z) + 150.0)
		if _launcher == null:
			_launcher = battle.ground.add("truck", Vector2(-9000, 9000))
		battle.missiles.launch_from(_launcher, me, from, (me.fm.pos - from).normalized() * 420.0)
		battle.missiles.flying[-1].practice = true
		battle.missiles.flying[-1].age = Missiles.BURN * 0.5
	return count >= leg.times


## Under the roads across the canyon, between their feet.
func _do_bridges(_dt: float, me: PlayerJet) -> bool:
	var island := battle.island
	var near := INF
	for i in Island.BRIDGES.size():
		var place: Transform3D = island.bridges[i * 3][0]
		var q := place.affine_inverse() * me.fm.pos
		if _side.get(i) == null:
			_side[i] = signf(q.z)
		elif _side[i] != 2.0:
			if signf(q.z) != _side[i] and absf(q.z) < 200.0:
				if q.y < 0.0 and absf(q.x) < 200.0:
					count += 1
					_side[i] = 2.0
					battle.message.emit("Under the bridge!")
				else:
					_side[i] = signf(q.z)
					battle.message.emit("Go under it, not over it")
			elif absf(q.z) >= 200.0:
				_side[i] = signf(q.z)
		if _side[i] != 2.0 and me.fm.pos.distance_to(place.origin) < near:
			near = me.fm.pos.distance_to(place.origin)
			mark = place * Vector3(0, -70, 0)
			mark_text = "Bridge"
	note = "%d of %d" % [count, leg.times]
	return count >= leg.times


func _do_destroy(dt: float, me: PlayerJet) -> bool:
	var left := battle.ground.objectives_left()
	if left > 0 and me.stores.guided + me.stores.bombs == 0:      # nothing left to throw: do not leave you stuck
		_wait -= dt
		if _wait < -12.0:
			_wait = 3.0
			me.stores.reload()
			battle.message.emit("New bombs and guided missiles")
			return false
		note = "%d left. New bombs and missiles in %d" % [left, ceili(_wait + 12.0)]
		return false
	note = "%d target%s left.  1, 2, 3: choose a weapon" % [left, "" if left == 1 else "s"]
	return left == 0


## Grey Wolf: badly hit he turns for the sea. You may let him go.
func _do_wolf(_dt: float, me: PlayerJet) -> bool:
	var wolf := foes[0]
	if wolf.damage.dead or wolf.fm.crashed:
		legs[-1].end = "Grey Wolf is down. Blackbriar is safe"
		return true
	var worst := 1.0
	for part: String in Damage.PARTS:
		worst = minf(worst, wolf.damage.health[part])
	if worst < 0.5 and not wolf.brain.leaving:
		wolf.brain.leaving = true
		wolf.damage.on_fire = false
		battle.message.emit("He is badly hit and turns for the sea")
		battle.news.emit("wolf_leaves")
	var gap := me.fm.pos.distance_to(wolf.fm.pos)
	if wolf.brain.leaving:
		note = "Shoot him down, or let him go"
		if gap > 6500.0:
			spared = true
			legs[-1].end = "You let Grey Wolf go. He says that Saint is alive"
			return true
	else:
		note = "The best pilot they have. %.1f km" % (gap / 1000.0)
	return false


func _do_home(_dt: float, me: PlayerJet) -> bool:
	mark = Island.RUNWAY + Vector3.UP * 60.0
	mark_text = "Home"
	return Vector2(me.fm.pos.x - Island.RUNWAY.x, me.fm.pos.z - Island.RUNWAY.z).length() < Recon.HOME


# --- the missions ---

const FAST := 1900.0                   # km/h
const OVER_TOWN := Vector3(-5000, 1300, 2600)

func school() -> Array:
	var list := [
		{"title": "Barrel roll", "kind": "trick", "moves": true, "what": "roll", "times": 2, "from": OVER_TOWN, "heading": -1.2, "say": "school_1", "cheer": "That is a barrel roll"},
		{"title": "The special move of your jet", "kind": "trick", "moves": true, "what": "back", "from": OVER_TOWN, "heading": -1.2, "say": "school_2", "cheer": "Beautiful!"},
		{"title": "Dive loop", "kind": "trick", "moves": true, "what": "dive", "from": OVER_TOWN, "heading": -1.2, "say": "school_3", "cheer": "You turned around in seconds"},
		{"title": "Throw off three missiles", "kind": "dodge", "times": 3, "from": OVER_TOWN + Vector3(0, 500, 0), "heading": -1.2, "say": "school_4", "cheer": "They cannot touch you"},
		{"title": "Fly under two bridges", "kind": "bridges", "times": 2, "canyon": [12000.0, 1.0], "say": "school_5", "cheer": "What a show!", "end": "You are ready for the real thing"},
	]
	if battle.player.fm.dash > 0.0:
		list.push_front({"title": "Break the speed of sound", "kind": "fast", "from": OVER_TOWN + Vector3(0, 700, 0), "heading": -1.2, "say": "school_6", "cheer": "Faster than a bullet from a pistol! Now ease off with Ctrl"})
	return list


func _canyon_guns() -> void:
	var war := battle.ground
	war.clear()
	war.skill = GroundWar.SKILL[battle.level]
	war.low_safe = 330.0
	war.add("radar", war.flat_place(Vector2(6500, -2700), 900.0, 40.0), 0.8)
	for p: Vector2 in [Vector2(9800, -3700), Vector2(4300, -3200), Vector2(8200, 400), Vector2(12000, -1500)].slice(0, 2 + battle.level):
		war.add("sam", war.flat_place(p, 700.0, 25.0))


func _pick_way() -> void:
	if leg.has("picked"):
		return
	leg.picked = true
	var spot := battle.island.canyon_spot(battle.player.fm.pos)
	best_way = 1.0 if spot < battle.island.canyon_length() * 0.5 else -1.0


func canyon() -> Array:
	return [
		{"title": "Stop them before the canyon ends", "kind": "chase", "canyon": [600.0, 1.0], "in_canyon": true, "jets": 3, "setup": _canyon_guns, "cheer": "All three are down"},
		{"title": "More of them behind you. Get out!", "kind": "run", "canyon": [12000.0, 1.0], "in_canyon": true, "hunting": true, "jets": 2 + mini(battle.level, 1), "setup": _pick_way, "say": "canyon_run", "cheer": "You are out of the canyon"},
		{"title": "Now turn around and fight", "kind": "kill", "canyon": [28000.0, 1.0], "jets": 2, "keep": true, "setup": func() -> void: battle.ground.clear(), "say": "canyon_fight", "cheer": "The sky is yours", "end": "Nobody follows you home"},
	]


func operation() -> Array:
	return [
		{"title": "Take off and climb to 800 m", "kind": "climb", "height": 800.0, "runway": true, "note": "Hold Shift, wait for 290 km/h, move the mouse up", "cheer": "Airborne"},
		{"title": "Clear the sky over Blackbriar", "kind": "kill", "jets": 3, "foes_from": Vector3(1500, 1600, -1500), "from": Vector3(-6500, 1500, 1500), "say": "op_fight", "setup": _friends, "cheer": "The way is free"},
		{"title": "Fly to the canyon", "kind": "fly", "spot": battle.island.in_canyon(13400.0, 200.0), "near": 700.0, "name": "Canyon", "from": Vector3(-3500, 1300, -1500), "heading": -1.3, "setup": _op_targets, "say": "op_canyon", "cheer": "Follow the river"},
		{"title": "Sneak through the canyon", "kind": "run", "canyon": [13200.0, -1.0], "setup": func() -> void: best_way = -1.0, "say": "op_low", "cheer": "They never saw you"},
		{"title": "Destroy the headquarters", "kind": "destroy", "from": Vector3(13500, 1100, -8500), "heading": 1.6, "say": "op_strike", "cheer": "Nothing is left of it"},
		{"title": "They want revenge", "kind": "kill", "jets": 2 + battle.level, "from": Vector3(11000, 1500, -6500), "heading": 1.3, "say": "op_revenge", "cheer": "That was the last of them"},
		{"title": "Go home", "kind": "home", "from": Vector3(6000, 1600, -5000), "heading": 1.2, "say": "op_home", "end": "The longest day is over. Land if you like"},
	]


func _friends() -> void:
	for i in 2:
		var there := false
		for j in battle.others:
			there = there or j.pilot_name == ["Falcon", "Magpie"][i]
		if not there:
			var jet := battle._add_bot(1, ["Falcon", "Magpie"][i], 1, ["f16", "f15"][i])
			var me := battle.player.fm
			jet.fm.spawn(me.pos + me.basis * Vector3([-160.0, 200.0][i], 60, 120), me.basis.get_euler().y, 235.0)
			jet.reset()


func _op_targets() -> void:
	_canyon_guns()
	var war := battle.ground
	var spot := war.flat_place(Vector2(10300, -8300), 1500.0, 90.0)
	war.add("depot", spot, 0.4, true)
	war.add("depot", spot + Vector2(52, 14), 1.0, true)
	for i in 4:
		war.add("fuel", spot + Vector2(-45.0 - (i % 2) * 26.0, (i / 2) * 26.0 - 13.0), 0.0, true)
	war.add("radar", spot + Vector2(10, 75), 0.3, true)
	for i in 1 + battle.level:
		war.add("aa", spot + Vector2.from_angle(0.7 + i * 2.2) * 180.0)


func wolf() -> Array:
	var town := Vector3(-2100, 1500, -700)
	return [
		{"title": "Hold the sky over Blackbriar", "kind": "kill", "jets": 3, "foes_from": Vector3(3500, 1800, -500), "from": Vector3(-6500, 1500, 1500), "setup": _friends, "cheer": "The first wave is broken"},
		{"title": "The second wave", "kind": "kill", "jets": 4, "foes_from": Vector3(3500, 2000, -3500), "from": town, "setup": _friends, "say": "wolf_wave", "cheer": "They are turning back"},
		{"title": "Grey Wolf has come for you", "kind": "wolf", "jets": 1, "names": ["Grey Wolf"], "ace": true, "foes_from": Vector3(4500, 2200, -1500), "from": town, "say": "wolf_here", "cheer": "It is over", "end": ""},
	]
