class_name Battle
extends Node3D
## Runs the fight: jets, bullets, hits, smoke, who can see whom, and the score.

signal message(text: String)
signal jet_lost(jet: Jet, by: Node3D)
signal finished(text: String)
signal trick(said: String, done: bool)       # an air show move, or why it cannot be done
signal news(what: String)              # for the voices: a line in assets/voices/lines.json

const RADAR_RANGE := 25000.0
const RADAR_CONE := 60.0               # degrees either side of the nose
const EYE_RANGE := 4000.0
const RESPAWN := 8.0
const SIDE_JETS := 8                   # jets each side can lose in an air battle
const SPARE_JETS := 3                  # tries you get at a ground attack
const DEFEND_RANGE := 9000.0

var island: Island
var player: PlayerJet
var enemy := Jet.new()                 # the practice opponent
var others: Array[Jet] = []            # everyone in the sky except the player
var online := false
var bullets := Bullets.new()
var effects := Effects.new()
var missiles := Missiles.new()
var called_spot := Vector3.INF         # where Lantern last reported a hidden enemy
var call_text := ""
var call_key := ""                     # the same for the voices, like at_left_high
var _call_wait := 0.0
var level := -1                        # -1 is no enemy, otherwise a BotPilot level
var mode := "free"                     # free, duel, battle, strike, bombers, recon or tasks
var left := {1: 0, 2: 0}               # jets each side still has
var result := ""                       # set when a battle or strike is over
var ground := GroundWar.new()
var raid := BomberRaid.new(self)
var recon := Recon.new(self)           # the spying and escape missions
var tasks := Tasks.new(self)           # the long missions: one job after another
var chutes := Parachutes.new()
var mission := ""                      # which of Missions.LIST, for the kinds that share a mode
var column_town := "Blackbriar"
var _down := {}                        # jet -> seconds since it was lost
var kills := 0
var losses := 0
var contacts: Array = []               # [{ jet, by_radar }] the player can detect now
var hit_flash := 0.0                   # the player just hit something
var _respawn := 0.0
var _look_again := 0.0
var _noise := {}                       # jet -> [roar, gun]
var _pick_foe := 0.0


func setup(p_island: Island, p_player: PlayerJet) -> void:
	island = p_island
	player = p_player
	player.battle = self
	player.office.display.battle = self
	add_child(bullets)
	add_child(effects)
	effects.setup(island.noise_texture, island.ground)
	add_child(missiles)
	missiles.effects = effects
	missiles.ground = island.ground
	missiles.clear_view = clear_view
	missiles.burst.connect(_on_burst)
	missiles.launched.connect(func(m: Missiles.Missile) -> void:
		if m.shooter == player:
			player.audio.shot("launch", 0.9))
	missiles.flare_dropped.connect(func(jet: Jet) -> void:
		if jet == player:
			player.audio.shot("flare", 0.5))
	missiles.dodged.connect(func(jet: Jet, _m: Missiles.Missile) -> void:
		if jet == player:
			message.emit("Missile thrown off!")
			news.emit("dodged")
			tasks.dodged())
	player.trick.connect(func(said: String, done: bool) -> void:
		if done:
			tasks.moved(said)
		else:
			message.emit(said))
	enemy.brain = BotPilot.new()
	enemy.build(island, true, "su27")
	enemy.load_lightly()
	enemy.foe = player
	add_child(enemy)
	_give_noise(enemy)
	for jet: Jet in [player, enemy]:
		jet.went_down.connect(_on_went_down)
		jet.exploded.connect(_on_exploded)
	bullets.struck.connect(_on_struck)
	bullets.land = island.land_height
	bullets.hit_ground.connect(_on_hit_ground)
	add_child(ground)
	ground.setup(self)
	bullets.ground_targets = ground.targets
	add_child(chutes)
	chutes.setup(ground.material, island.land_height)
	ground.destroyed.connect(_on_ground_destroyed)
	ground.blast.connect(func(at: Vector3, _big: float) -> void: _far_boom(at))
	stop()


func _give_noise(jet: Jet) -> void:
	var pair := []
	for s: Array in [["roar", 90.0], ["gun", 60.0]]:
		var p := AudioStreamPlayer3D.new()
		p.stream = load("res://assets/sounds/%s.res" % s[0])
		p.unit_size = s[1]
		p.max_distance = 5000.0
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		jet.add_child(p)
		pair.append(p)
	_noise[jet] = pair


## Begin a match with other people. Jets are then added one by one.
func start_online(strike := false) -> void:
	stop()
	online = true
	if strike:
		mode = "strike"


func add_jet(jet: Jet) -> void:
	others.append(jet)
	add_child(jet)
	_give_noise(jet)
	jet.exploded.connect(_on_exploded)
	jet.went_down.connect(_on_went_down)
	_share_jets()


func remove_jet(jet: Jet) -> void:
	others.erase(jet)
	_noise.erase(jet)
	_down.erase(jet)
	_share_jets()
	bullets.clear()                    # rounds remember who fired them
	missiles.forget(jet)
	ground.forget(jet)
	effects.end_trail(jet)
	contacts.clear()
	for j: Jet in [player] + others:
		if j.last_hit_by == jet:
			j.last_hit_by = null
		if j.foe == jet:
			j.foe = null
		if j.heat.seeing == jet:
			j.heat.seeing = null
	jet.queue_free()


func _share_jets() -> void:
	var all: Array = [player]
	all.append_array(others)
	bullets.targets = all
	missiles.jets = all


func stop() -> void:
	online = false
	level = -1
	mode = "free"
	result = ""
	_down.clear()
	mission = ""
	raid.clear()
	recon.clear()
	tasks.clear()
	chutes.clear()
	ground.clear()
	ground.low_safe = 0.0
	player.team = 0
	for jet in others.duplicate():
		if jet != enemy:
			remove_jet(jet)
	others.clear()
	enemy.active = false
	enemy.visible = false
	enemy.fm.crashed = true
	for p: AudioStreamPlayer3D in _noise[enemy]:
		p.stop()
	bullets.clear()
	missiles.clear()
	_share_jets()
	called_spot = Vector3.INF
	call_text = ""
	call_key = ""
	contacts.clear()


## One against one.
func start(new_level: int) -> void:
	if new_level != level or mode != "duel":
		kills = 0
		losses = 0
	stop()
	mode = "duel"
	level = new_level
	bullets.clear()
	missiles.clear()
	player.start_in_air()
	var ahead := -player.fm.basis.z
	_place_enemy(player.fm.pos + ahead * 3500.0 + player.fm.basis.x * 900.0, player.fm.basis.get_euler().y + deg_to_rad(110.0))
	message.emit("Dogfight: " + BotPilot.LEVELS[level].name)


## You and two wingmen against three. Lost jets are replaced until a side runs out.
func start_battle(new_level: int) -> void:
	_begin("battle", new_level)
	left = {1: SIDE_JETS, 2: SIDE_JETS}
	for i in 5:
		_add_bot(1 if i < 2 else 2, ["Falcon", "Magpie", "Viper", "Raven", "Hornet"][i], 1 if i < 2 else new_level, ["f16", "f15", "su27", "mig29", "su27"][i])
	message.emit("Air battle: shoot down all %d enemies" % SIDE_JETS)


## Destroy the marked targets on the enemy side of the island.
func start_strike(new_level: int) -> void:
	_begin("strike", new_level)
	left = {1: SPARE_JETS, 2: 0}
	ground.build_strike(new_level)
	for i in new_level:
		_add_bot(2, ["Viper", "Raven"][i], new_level)
	message.emit("Ground attack: destroy the marked targets")


func start_mission(id: String, new_level: int) -> void:
	match id:
		"battle":
			start_battle(new_level)
		"strike":
			start_strike(new_level)
		"scramble":
			start_scramble(new_level)
		"escort":
			start_escort(new_level)
		"lowlevel":
			start_lowlevel(new_level)
		"tanks":
			start_tanks(new_level)
		"spy":
			start_spy(new_level)
		"escape":
			start_escape(new_level)
		"school", "canyon", "operation", "wolf":
			start_tasks(id, new_level)
		"duel":
			start(new_level)
		_:
			stop()
			player.start_on_runway()


## A mission of several jobs, see Tasks. You can be shot down a few times and go on from the job you were at.
func start_tasks(id: String, new_level: int) -> void:
	_begin("tasks", new_level, id)
	left = {1: SPARE_JETS + (3 if id in ["operation", "wolf"] else 1), 2: 99}
	tasks.begin(tasks.call(id))


## Out of jets in a long mission: go on from the job you were at, not from the beginning.
func can_go_on() -> bool:
	return tasks.on and result == "DEFEAT" and tasks.at > 0


func start_job_again() -> void:
	result = ""
	left[1] = SPARE_JETS + 1
	place_player()


## Bombers are coming for the runway you are standing on.
func start_scramble(new_level: int) -> void:
	_begin("bombers", new_level, "scramble")
	player.start_on_runway()
	left = {1: SPARE_JETS + 1, 2: 1 + new_level}
	raid.start(false, 3 + new_level, Vector3(16500, 0, 500), Island.RUNWAY)
	_add_bot(1, "Falcon", 1, "f15")
	for i in 1 + new_level:
		_add_bot(2, ["Viper", "Raven", "Hornet"][i], new_level)
	message.emit("Scramble! Bombers are on their way")


## Our bombers need to reach the depot at Kessen.
func start_escort(new_level: int) -> void:
	_begin("bombers", new_level, "escort")
	left = {1: SPARE_JETS + 1, 2: 4 + new_level * 2}
	var spot := ground.flat_place(ground._town("Kessen"), 1600.0, 90.0)
	var depot := ground.add("depot", spot, 0.4, true)
	for i in 4:
		ground.add("fuel", spot + Vector2(45.0 + (i % 2) * 26.0, (i / 2) * 26.0 - 13.0), 0.0, true)
	raid.start(true, 3, Vector3(-15500, 0, 1500), depot.position)
	place_player()
	_add_bot(1, "Falcon", 1, "f16")
	for i in 2 + mini(new_level, 1):
		_add_bot(2, ["Viper", "Raven", "Hornet"][i], new_level)
	message.emit("Escort the bombers to Kessen")


## Sneak in below the radar.
func start_lowlevel(new_level: int) -> void:
	_begin("strike", new_level, "lowlevel")
	left = {1: SPARE_JETS, 2: 0}
	ground.build_lowlevel(new_level)
	place_player()
	message.emit("Under the radar: stay low")


func start_tanks(new_level: int) -> void:
	_begin("strike", new_level, "tanks")
	left = {1: SPARE_JETS, 2: 0}
	ground.build_column(new_level)
	place_player()
	for i in new_level:
		_add_bot(2, ["Viper", "Raven"][i], new_level)
	message.emit("Stop the tanks before they reach the town")


## Photograph four places, then get the pictures home.
func start_spy(new_level: int) -> void:
	_begin("recon", new_level, "spy")
	left = {1: 2, 2: 2 + new_level * 2}
	recon.start_spying(new_level)
	place_player()
	if new_level > 0:
		_add_bot(2, "Viper", new_level)
	message.emit("Photograph the four marked places")


## When the last picture is taken, fighters come up to stop you.
func add_hunters() -> void:
	for i in 1 + level:
		_add_bot(2, ["Raven", "Hornet", "Jackal"][i], level)


## One jet, little fuel, and everyone after you.
func start_escape(new_level: int) -> void:
	_begin("recon", new_level, "escape")
	left = {1: 1, 2: 99}
	recon.start_escape(new_level)
	place_player()
	player.fm.fuel = player.fm.max_fuel * 0.28
	for i in 2 + new_level:
		_add_bot(2, ["Viper", "Raven", "Hornet", "Jackal"][i], new_level)
	message.emit("Get home alive")


func _begin(what: String, new_level: int, which := "") -> void:
	stop()
	mode = what
	mission = which if which != "" else what
	level = new_level
	kills = 0
	losses = 0
	player.team = 1
	place_player()


func place_player() -> void:
	_down.erase(player)
	chutes.mine = null
	if tasks.on:
		tasks.again()
		return
	if mission == "lowlevel":
		var y := maxf(island.land_height(-9500, 9500), 0.0)
		player.start_at(Vector3(-9500, y + 180.0, 9500), -PI * 0.5)
	elif mission == "tanks" and not ground.targets.is_empty():
		var lead := ground.targets[0].position
		player.start_at(Vector3(lead.x - 5500.0, lead.y + 1100.0, lead.z + 2500.0), -PI * 0.5 - 0.42)
	elif mission == "escort":
		var with := Vector3(-14500, BomberPilot.HEIGHT + 150.0, 1900)
		for b in raid.bombers:
			if not b.damage.dead:
				with = b.fm.pos + Vector3(-500, 200, 350)
		player.start_at(with, -PI * 0.5)
	elif mission == "spy":
		var high: float = player.kind.get("high", 0.0)
		player.start_at(Vector3(-13500, high if high > 0.0 else 1500.0, 1500), -PI * 0.5, player.kind.get("fast", 230.0))
	elif mission == "escape":
		var y := maxf(island.land_height(14500, -12000), 0.0)
		player.start_at(Vector3(14500, y + 500.0, -12000), 0.98)
	elif mission == "scramble":
		player.start_at(Vector3(-9500, 1500, 2500), -PI * 0.5)
	elif mode == "strike":
		player.start_at(Vector3(-2500, 1500, 1500), -PI * 0.5)
	else:
		player.start_at(_side_spot(1), -PI * 0.5)


## Your side starts in the west, the enemy in the east.
func _side_spot(team: int) -> Vector3:
	var p := Vector3(-5500 if team == 1 else 2500, 0, randf_range(-1500.0, 1500.0))
	p.y = island.land_height(p.x, p.z) + randf_range(1500.0, 2100.0)
	return p


func _add_bot(team: int, called: String, skill: int, which := "su27") -> Jet:
	var jet := Jet.new()
	jet.team = team
	jet.pilot_name = called
	jet.brain = BotPilot.new()
	jet.build(island, team != player.team, which)
	jet.load_lightly()
	jet.set_meta("skill", skill)
	add_jet(jet)
	_place_bot(jet)
	return jet


func _place_bot(jet: Jet) -> void:
	_down.erase(jet)
	var spot := _side_spot(jet.team)
	if mode == "strike":
		spot = Vector3(8500, 2000, randf_range(-1500, 3500))
		spot.y = island.land_height(spot.x, spot.z) + 1300.0
	if mode == "bombers":
		spot = _near_bombers(jet)
	if mode == "recon":
		spot = _near_player(others.find(jet))
	jet.fm.spawn(spot, -PI * 0.5 if jet.team == 1 else PI * 0.5, 230.0)
	jet.brain.reset(jet.get_meta("skill"))
	jet.reset()
	jet.active = true


## Hunters turn up behind you, except every second one, which waits on your way home.
func _near_player(n: int) -> Vector3:
	var me := player.fm.pos
	var home := Vector3(Island.RUNWAY.x - me.x, 0, Island.RUNWAY.z - me.z)
	var way := home.normalized()
	var spot := me - way * randf_range(3500.0, 4500.0)
	if n % 2 == 1:
		spot = me + way * minf(home.length() * 0.6, 9000.0)
	if mission == "spy" and not recon.going_home():
		spot = Vector3(8000, 0, 2000)            # on patrol over the enemy side
	spot += way.cross(Vector3.UP) * randf_range(-1500.0, 1500.0)
	spot.x = clampf(spot.x, -17000.0, 17000.0)
	spot.z = clampf(spot.z, -17000.0, 17000.0)
	spot.y = maxf(island.land_height(spot.x, spot.z), 0.0) + 1500.0
	return spot


## Fighters start next to the bombers they guard, or ahead of the ones they hunt.
func _near_bombers(jet: Jet) -> Vector3:
	var spot := Vector3(-8500, 2300, 1500)
	for b in raid.bombers:
		if not b.damage.dead:
			spot = b.fm.pos
			break
	var side := randf_range(-900.0, 900.0)
	if raid.ours == (jet.team == 1):
		return spot + Vector3(-300, 250, side)
	if mission == "scramble":            # our wingman, already flying near the base
		return Vector3(-8000, 2300, 2500 + side)
	var way := (raid.goal - spot).normalized()
	return Vector3(clampf(spot.x + way.x * 9000.0, -16000, 16000), 3000, clampf(spot.z + way.z * 9000.0 + side * 2.0, -16000, 16000))


## Replace lost jets, and decide who won.
func _run_sides(dt: float) -> void:
	for jet: Jet in _down.keys():
		_down[jet] += dt
		if _down[jet] < RESPAWN or jet == player or mode == "tasks" or result != "":
			continue
		var flying := 0
		for other: Jet in missiles.jets:
			if other.team == jet.team and not other.damage.dead and not other in raid.bombers:
				flying += 1
		if left[jet.team] > flying:
			_place_bot(jet)
	if result != "":
		return
	if mission == "tanks" and ground.column_seconds() <= 0.0:
		_finish("DEFEAT", "The tanks have reached %s" % column_town)
	elif mode == "battle" and left[2] <= 0:
		_finish("VICTORY", "All enemies are down")
	elif left[1] <= 0 and not landing():
		_finish("DEFEAT", "Your side has no jets left")
	elif mode == "strike" and ground.objectives_left() == 0:
		_finish("MISSION COMPLETE", "All targets destroyed. Land at base if you like")


func _finish(big: String, small: String) -> void:
	result = big
	message.emit(small)
	finished.emit(small)


## Anything but free flight and the one-on-one dogfight.
func has_sides() -> bool:
	return mode in ["battle", "strike", "bombers", "recon", "tasks"]


## You hang under your parachute, and will have to fight on the ground.
func landing() -> bool:
	return chutes.mine != null and player.damage.dead and not online and level >= 0 and result == ""


## The fight in the air stands still while you are on the ground.
func hold(yes: bool) -> void:
	for jet in others:
		jet.visible = jet.active and not yes
		if yes:
			for p: AudioStreamPlayer3D in _noise[jet]:
				p.stop()
	if yes:
		bullets.clear()
		missiles.clear()
		chutes.clear()
		player.audio.hush()
	ground.visible = not yes


## The helicopter brought you home: that jet does not count as lost.
func picked_up() -> void:
	hold(false)
	if mission == "escape":
		player.start_on_runway()
		_finish("YOU ESCAPED", "The helicopter brought you home")
		return
	if mode == "duel":
		start(level)
		return
	left[1] += 1
	place_player()


## They caught you.
func captured() -> void:
	hold(false)
	if mode == "duel":
		start(level)
	elif left[1] > 0:
		place_player()


## Leave the jet while it still flies.
func bail_out() -> void:
	if not player.damage.dead and not player.fm.crashed and not player.fm.on_ground:
		player.damage._die("You jumped out")


func can_return() -> bool:
	return left[1] > 0 and has_sides() and result == "" and player.damage.dead and _down.get(player, 0.0) > 2.0


func _place_enemy(at: Vector3, heading: float) -> void:
	at.x = clampf(at.x, -15000.0, 15000.0)
	at.z = clampf(at.z, -15000.0, 15000.0)
	at.y = maxf(maxf(at.y, 1200.0), island.land_height(at.x, at.z) + 900.0)
	enemy.fm.spawn(at, heading, 230.0)
	enemy.brain.reset(level)
	enemy.active = true
	enemy.visible = true
	enemy.reset()
	others = [enemy]
	_share_jets()
	_respawn = 0.0


func advance(dt: float) -> void:
	player.gun_mark = _gun_mark()
	player.war = ground if mode == "strike" or tasks.on and ground.objectives_left() > 0 else null
	player.advance(dt, bullets, missiles)
	if online or has_sides():
		_choose_foes(dt)
	for jet in others:
		if jet.active:
			jet.advance(dt, bullets, missiles)
	if mode == "duel":
		_respawn_enemy(dt)
	elif has_sides():
		if not online:
			_run_sides(dt)
		if mode == "bombers":
			raid.step(dt)
		if tasks.on:
			tasks.step(dt)
		if recon.on:
			recon.step(dt)
		ground.step(dt)
	bullets.step(dt)
	bullets.draw_rounds()
	missiles.step(dt)
	chutes.step(dt)
	effects.step(dt)
	_smoke(player)
	_show_smoke(player)
	for jet in others:
		_smoke(jet)
		_show_smoke(jet)
		_make_noise(jet)
	hit_flash = maxf(hit_flash - dt, 0.0)
	_look_again -= dt
	if _look_again <= 0.0:
		_look_again = 0.2
		_find_contacts()
	_lantern(dt)


## Computer pilots in a match go for whoever is nearest.
func _choose_foes(dt: float) -> void:
	_pick_foe -= dt
	if _pick_foe > 0.0:
		return
	_pick_foe = 1.0
	for jet in others:
		if jet.brain and not jet in raid.bombers:
			jet.foe = nearest_enemy(jet, true)
			if mission == "escort" and jet.team == 2:
				jet.foe = _bomber_to_hunt(jet)
			# defenders of a ground target wait until you come close
			var hiding := mission == "spy" and not recon.going_home()
			if (mode == "strike" or hiding) and jet.foe and jet.fm.pos.distance_to(jet.foe.fm.pos) > DEFEND_RANGE * jet.foe.radar_size():
				jet.foe = null


## Enemy fighters want the bombers, unless someone is close enough to be a danger.
func _bomber_to_hunt(me: Jet) -> Jet:
	var near := nearest_enemy(me)
	if near and not near in raid.bombers and me.fm.pos.distance_to(near.fm.pos) < 1200.0:
		return near
	var best := near
	var least := INF
	for b in raid.bombers:
		if not b.damage.dead and me.fm.pos.distance_to(b.fm.pos) < least:
			least = me.fm.pos.distance_to(b.fm.pos)
			best = b
	return best


## With share set, prefers someone no friend is already chasing.
func nearest_enemy(me: Jet, share := false) -> Jet:
	var best: Jet = null
	var near := INF
	for jet: Jet in missiles.jets:
		if me.is_friend(jet) or not jet.active or jet.damage.dead or jet.fm.crashed:
			continue
		var dist := me.fm.pos.distance_to(jet.fm.pos)
		if share:
			for mate in others:
				if mate != me and mate.brain and mate.foe == jet and me.is_friend(mate):
					dist += 2500.0
		if dist < near:
			near = dist
			best = jet
	return best


## Where to point the gun, for the enemy closest to the nose.
func _gun_mark() -> Vector3:
	var me := player.fm
	var mark := Vector3.INF
	var best := INF
	for c: Dictionary in contacts:
		var foe: Jet = c.jet
		if foe.damage.dead or me.pos.distance_to(foe.fm.pos) > 1300.0:
			continue
		var off := (-me.basis.z).angle_to(foe.fm.pos - me.pos)
		if off < best:
			best = off
			mark = Bullets.lead_point(me.pos, me.vel, foe.fm.pos, foe.fm.vel, foe.fm.turn_push())
	return mark


## The radar controller tells you where an enemy is when you have lost it.
func _lantern(dt: float) -> void:
	var foe := nearest_enemy(player)
	if (mode == "strike" or mission == "spy") and foe and foe.fm.pos.distance_to(player.fm.pos) > DEFEND_RANGE:
		foe = null
	if foe == null or player.damage.dead or not contacts.is_empty():
		called_spot = Vector3.INF
		call_text = ""
		call_key = ""
		_call_wait = 1.0
		return
	_call_wait -= dt
	if _call_wait > 0.0:
		return
	_call_wait = 2.5
	called_spot = foe.fm.pos
	var to := called_spot - player.fm.pos
	var local := player.fm.basis.transposed() * to
	var side := rad_to_deg(atan2(local.x, -local.z))
	var where := "ahead"
	if absf(side) > 135.0:
		where = "behind you"
	elif absf(side) > 45.0:
		where = "on your right" if side > 0.0 else "on your left"
	var height := ""
	if absf(to.y) > 300.0:
		height = ", higher" if to.y > 0.0 else ", lower"
	call_key = "at_" + {"ahead": "ahead", "behind you": "behind", "on your right": "right", "on your left": "left"}[where] + {"": "", ", higher": "_high", ", lower": "_low"}[height]
	call_text = "Lantern: enemy %s, %.1f km%s" % [where, to.length() / 1000.0, height]


func _respawn_enemy(dt: float) -> void:
	if not enemy.fm.crashed or player.damage.dead:
		return
	_respawn += dt
	if _respawn > RESPAWN:
		var way := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
		var at := player.fm.pos + way * 6000.0
		_place_enemy(at, atan2(way.x, way.z))
		message.emit("New enemy approaching")
		news.emit("new_enemy")


## Is an enemy close to where the gun points?
func gun_mark_near() -> bool:
	return player.gun_mark != Vector3.INF and (-player.fm.basis.z).angle_to(player.gun_mark - player.fm.pos) < 0.12


func _smoke(jet: Jet) -> void:
	var amount := jet.damage.smoke()
	if not jet.active or jet.fm.crashed or (amount < 0.15 and not jet.damage.on_fire and not jet.damage.dead):
		effects.end_trail(jet)
		return
	var tail := jet.fm.pos + jet.fm.basis * Vector3(0, 0.1, 6.5 * jet.kind.size.z)
	var grey := lerpf(0.55, 0.06, amount)
	effects.trail(jet, tail, Color(grey, grey, grey, 0.40 + amount * 0.45), 2.2 + amount * 1.6, 1.6, 7.0 + amount * 5.0)
	if jet.damage.on_fire or jet.damage.dead:
		effects.puff(tail, Color(2.8, 1.3, 0.35, 0.95), 0.22, 1.6, 3.2)


## White smoke behind an air show move.
func _show_smoke(jet: Jet) -> void:
	if (jet.fm.stunt or jet.fm.boost > 0.6) and jet.active and not jet.fm.crashed:
		effects.trail(jet.fm, jet.fm.pos + jet.fm.basis * Vector3(0, 0, 6.0 * jet.kind.size.z), Color(0.92, 0.93, 0.96, 0.62), 4.5, 1.6, 6.5, 6.0)
	else:
		effects.end_trail(jet.fm)


func _make_noise(jet: Jet) -> void:
	var roar: AudioStreamPlayer3D = _noise[jet][0]
	var shots: AudioStreamPlayer3D = _noise[jet][1]
	if not roar.is_inside_tree():
		return
	var flying := jet.active and not jet.fm.crashed
	if flying != roar.playing:
		roar.playing = flying
	if flying:
		roar.volume_db = linear_to_db(0.4 + jet.fm.power * 0.6)
	if (flying and jet.gun.firing) != shots.playing:
		shots.playing = flying and jet.gun.firing


# --- who can see whom ---

func _find_contacts() -> void:
	contacts.clear()
	if player.fm.crashed:
		return
	for jet in others:
		if not jet.active or jet.fm.crashed or player.is_friend(jet):
			continue
		var how := detect(player.fm, jet.fm)
		if how != "":
			contacts.append({"jet": jet, "by_radar": how == "radar", "dist": player.fm.pos.distance_to(jet.fm.pos)})
	contacts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.dist < b.dist)


## "" when hidden, otherwise "eyes" or "radar". Mountains block both.
func detect(me: FlightModel, other: FlightModel) -> String:
	var to := other.pos - me.pos
	var dist := to.length()
	var off_nose := rad_to_deg((-me.basis.z).angle_to(to))
	var by_eye := dist < EYE_RANGE and off_nose < 150.0        # cannot see straight behind
	var by_radar := dist < RADAR_RANGE and off_nose < RADAR_CONE
	if not (by_eye or by_radar) or not clear_view(me.pos, other.pos):
		return ""
	return "eyes" if by_eye else "radar"


func clear_view(a: Vector3, b: Vector3) -> bool:
	var steps := clampi(int(a.distance_to(b) / 150.0), 1, 80)
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		if p.y < 2200.0 and p.y < island.land_height(p.x, p.z):
			return false
	return true


# --- events ---

func _on_hit_ground(target: GroundTarget, shooter: Node3D, spot: Vector3) -> void:
	if target:
		effects.sparks(spot)
		ground.hurt(target, shooter.kind.punch if shooter is Jet else 1.0, shooter)
		if shooter == player:
			hit_flash = 0.12
	elif randf() < 0.6:
		effects.dust(spot)


func _on_ground_destroyed(target: GroundTarget, by: Node3D) -> void:
	if by == player:
		kills += 1
		hit_flash = 0.4
	var still := ground.objectives_left()
	message.emit("%s destroyed%s" % [target.label(), ".  %d to go" % still if target.objective and still > 0 else ""])


## Sound takes three seconds to cover a kilometre.
func _far_boom(at: Vector3) -> void:
	var dist := player.fm.pos.distance_to(at)
	var loud := clampf(500.0 / maxf(dist, 1.0), 0.05, 1.0)
	if dist < 340.0 or not is_inside_tree():
		player.audio.shot("boom", 1.0)
	elif dist < 6000.0:
		get_tree().create_timer(dist / 340.0).timeout.connect(func() -> void: player.audio.shot("boom", loud))


func _on_struck(target: Jet, shooter: Node3D, spot: Vector3, part: String) -> void:
	effects.sparks(spot)
	target.take_hit(part, shooter)
	if shooter == player:
		hit_flash = 0.15


func _on_burst(at: Vector3, target: Jet, shooter: Node3D, miss: float) -> void:
	effects.explosion(at, Vector3.ZERO, 0.45)
	if target:
		target.take_blast(miss, shooter)
		if shooter == player:
			hit_flash = 0.4
	var dist := player.fm.pos.distance_to(at)
	if target != player and dist < 5000.0:
		player.audio.shot("boom", clampf(350.0 / maxf(dist, 1.0), 0.05, 0.8))


func _on_went_down(jet: Jet) -> void:
	if jet == player or not jet.kind.rails.is_empty():
		chutes.leave(jet, jet == player)
	if not _down.has(jet):
		jet_lost.emit(jet, jet.last_hit_by)
	if online or level < 0:
		return
	if mode != "duel":
		if _down.has(jet):
			return
		if not jet in raid.bombers:
			_down[jet] = 0.0
			if mode != "tasks" or jet == player:
				left[jet.team] -= 1
		if jet == player:
			losses += 1
		elif jet.last_hit_by == player:
			kills += 1
		var by := jet.last_hit_by as Jet
		var who := "You" if jet == player else jet.pilot_name
		if by:
			message.emit("%s shot down %s" % ["You" if by == player else by.pilot_name, "you" if jet == player else who])
		else:
			message.emit("%s went down: %s" % [who, jet.damage.cause.to_lower()])
		return
	if jet == enemy:
		kills += 1
		message.emit("Enemy down: %s" % jet.damage.cause.to_lower())
	elif jet == player:
		losses += 1


func _on_exploded(jet: Jet) -> void:
	effects.explosion(jet.fm.pos, Vector3.ZERO)
	_far_boom(jet.fm.pos)
