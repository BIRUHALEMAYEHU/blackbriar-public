extends Node
## Two real copies of the game on one PC fight each other over the network.
## Run both at once:  godot --headless --path . -- --net host   and   ... -- --net join
## Over the internet, with the room service running (see README):  -- --net online-host --rooms ws://127.0.0.1:8787
##   and the same with online-join. Add relay at the end to block every direct way.
## The waiting room, and coming back after losing the line:  ... -- --net room-host   and   ... -- --net room-join
##   (or web-room-host and web-room-join to meet with a code, or silent-room-... to lose the line without any sign)
## Ground attack together:  ... -- --net strike-host   and   ... -- --net strike-join

var game: Node3D
var role := ""
var failed := 0
var net: NetMatch
var battle: Battle
var me: PlayerJet
var worst := 0.0                       # biggest surprise in another jet's position
var _sum := 0.0
var _n := 0
var _watch := false
var _told := {}                        # what the other copy says, by name


func _ready() -> void:
	Engine.max_fps = 50
	name = "NetCheck"                      # the same in both copies, so they can compare notes
	net = game.net
	battle = game.battle
	me = game.jet
	net.my_name = "Host" if role.ends_with("host") else "Guest"
	me.input_locked = true
	seed(5 if role.ends_with("host") else 6)
	net.message.connect(func(t: String) -> void: print("      (%s) %s" % [role, t]))
	net.left.connect(func(t: String) -> void: print("      (%s) out of the match: %s" % [role, t]))
	net.online.only_relay = OS.get_cmdline_user_args().has("relay")
	if role in ["host", "online-host"]:
		_host()
	elif role.ends_with("room-host"):
		_room_host()
	elif role.ends_with("room-join"):
		_room_guest()
	elif role == "strike-host":
		_strike_host()
	elif role == "strike-join":
		_strike_guest()
	else:
		_guest()


func _process(_dt: float) -> void:
	if _watch:
		for jet in battle.others:
			if jet.remote:
				worst = maxf(worst, (jet as RemoteJet).correction)
				_sum += (jet as RemoteJet).correction
				_n += 1


func _check(label: String, ok: bool, more := "") -> void:
	print("%s  %s: %s  %s  [%.0f s]" % ["PASS" if ok else "FAIL", role, label, more, Time.get_ticks_msec() / 1000.0])
	if not ok:
		failed += 1


func _until(test: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000.0)
	while Time.get_ticks_msec() < end:
		if test.call():
			return true
		await get_tree().process_frame
	return false


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _other() -> Jet:
	for jet in battle.others:
		if jet.id > 0:
			return jet
	return null


func _bot() -> Jet:
	for jet in battle.others:
		if jet.id < 0:
			return jet
	return null


## Fly by hand for a while.
func _fly(seconds: float, pitch: float, roll: float) -> void:
	me.fm.in_pitch = pitch
	me.fm.in_roll = roll
	await _wait(seconds)
	me.fm.in_pitch = 0.0
	me.fm.in_roll = 0.0


func _put(at: Vector3, heading: float) -> void:
	me.fm.spawn(at, heading, 230.0)
	me.reset()
	net._lives[me.id] += 1


func _finish() -> void:
	print("ALL PASSED" if failed == 0 else "%d FAILED" % failed)
	get_tree().quit(1 if failed else 0)


func _host() -> void:
	if role == "online-host":
		_check("asks for a room", net.host(0, 1, 0, true) == "")
		_check("gets a code and starts a match", await _until(func() -> bool: return net.ready_to_fly, 15), net.online.code)
	else:
		_check("starts a match", net.host(0, 1, 0) == "")
	_bot().brain = null                    # a quiet target: it flies straight
	_check("sees the guest arrive", await _until(func() -> bool: return _other() != null and _other().active, 40))
	if _other() == null:
		_finish()
		return
	var room: String = net.online.code
	if role == "online-host":
		net.online._socket.close()         # lose the internet service for a moment. The fight must not notice
	# 1: hard manoeuvres for the guest to watch
	_put(Vector3(0, 3000, 0), 0.0)
	_bot().fm.spawn(Vector3(600, 3000, 0), 0.0, 230.0)
	_bot().reset()
	net._lives[-1] += 1
	await _wait(0.5)
	_watch = true
	await _fly(1.0, 0.0, 1.0)
	await _fly(2.0, 0.9, 0.1)
	await _fly(1.0, -0.4, -1.0)
	await _fly(2.0, 1.0, 0.0)
	_watch = false
	_check("guest's jet moves smoothly here", worst < 4.0, "surprise: worst %.2f m, usual %.2f m" % [worst, _sum / maxi(_n, 1)])
	# 2: fly straight and be shot
	_put(Vector3(0, 3000, 0), 0.0)
	_check("is hit by the guest's gun", await _until(func() -> bool: return me.last_hit_by == _other() and me.damage.health.values().min() < 1.0, 15))
	_check("is shot down", await _until(func() -> bool: return me.damage.dead, 15), me.damage.cause)
	_check("guest gets the kill", await _until(func() -> bool: return net.roster[_other().id].kills == 1 and net.roster[1].losses == 1, 3))
	net.dead_time += 4.0                   # shorter waits keep this test under a minute
	_check("respawns by itself", await _until(func() -> bool: return not me.damage.dead and not me.fm.crashed, 12))
	# 3: be hit by a missile. The computer pilot is moved out of the way first
	_bot().fm.spawn(Vector3(9000, 3000, 0), PI, 230.0)
	_bot().reset()
	net._lives[-1] += 1
	_put(Vector3(0, 3000, 0), 0.0)
	_check("is warned about the missile", await _until(func() -> bool: return me.threat != null, 15))
	_check("is hit by the missile", await _until(func() -> bool: return me.damage.health.values().min() < 1.0, 15))
	me.damage.repair()
	# 4: flares fool a missile
	_put(Vector3(0, 3000, 0), 0.0)
	me.heat.flares = 400
	if await _until(func() -> bool: return me.threat != null, 15):
		me.fm.throttle = 0.0
		var end := Time.get_ticks_msec() + 6000
		while me.threat and Time.get_ticks_msec() < end:
			me.heat.drop(me, battle.missiles)
			await get_tree().process_frame
	_check("flares were dropped", me.heat.flares < 400)
	# an air show move at the last moment does too, though the guest's PC flies the missile
	_put(Vector3(0, 3000, 0), 0.0)
	me.damage.repair()
	if await _until(func() -> bool: return me.threat != null, 25):
		await _until(func() -> bool: return me.threat == null or Missiles.hits_in(me.threat, me) < 1.0, 15)
		_check("rolls away", me.do_trick(Vector2(1, 0)))
		await _until(func() -> bool: return me.threat == null, 10)
		await _wait(1.5)
	_check("the missile it rolled away from missed", me.damage.health.values().min() == 1.0)
	# 5: guest shoots down the computer pilot flown here
	_check("guest shoots down the computer pilot", await _until(func() -> bool: return net.roster[-1].losses >= 1, 25))
	if net._bot_dead.has(-1):
		net._bot_dead[-1] += 4.0
	_check("computer pilot comes back", await _until(func() -> bool: return not _bot().damage.dead, 12))
	if role == "online-host":              # the guest needs it again to return
		_check("got the same room back", net.online._socket != null and net.online._socket.get_ready_state() == WebSocketPeer.STATE_OPEN and net.online.code == room)
	_check("sees the guest leave", await _until(func() -> bool: return _other() == null and net.roster.size() == 2, 15))
	_check("sees the guest return", await _until(func() -> bool: return _other() != null and _other().active, 15))
	await _wait(1.0)
	net.leave("done")
	_check("back on the runway after leaving", me.fm.on_ground and battle.others.is_empty())
	_finish()


## Sit behind a jet with the nose on it, as a perfect pilot would.
func _chase(target: Callable, gap: float, shoot: bool, done: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000.0)
	while Time.get_ticks_msec() < end:
		if done.call():
			me.gun.trigger = false
			return true
		var foe: Jet = target.call()
		if foe and foe.active and not foe.fm.crashed and not foe.damage.dead:
			me.fm.spawn(foe.fm.pos + foe.fm.basis.z * gap, foe.fm.basis.get_euler().y, foe.fm.speed)
			var lead := Bullets.lead_point(me.fm.pos, me.fm.vel, foe.fm.pos, foe.fm.vel)
			me.fm.basis = Basis.looking_at((lead if shoot else foe.fm.pos) - me.fm.pos)
			me.gun.trigger = shoot
			me.gun.ammo = Gun.FULL
		else:
			me.gun.trigger = false
		await get_tree().process_frame
	me.gun.trigger = false
	return false


func _guest() -> void:
	await _wait(1.0)
	net.finder.look()
	_check("finds the match by itself", await _until(func() -> bool: return net.finder.found.size() > 0, 30), str(net.finder.found))
	if net.finder.found.is_empty():
		_finish()
		return
	_check("lists it once", net.finder.found.size() == 1)
	var address: String = net.finder.found.values()[0].address
	if role == "online-join":
		address = net.finder.found.values()[0].code.to_lower().replace("-", " ")
		_check("the list shows the code", address != "", address)
		var why := [""]
		var hear := func(reason: String) -> void: why[0] = reason
		net.left.connect(hear)
		_check("tries a wrong code", net.join("BEAR-0000") == "")
		_check("is told that the code is wrong", await _until(func() -> bool: return why[0] != "", 8) and why[0] == Online.WHY["no-room"], why[0])
		net.left.disconnect(hear)
	var flares_seen := [0]
	battle.missiles.flare_dropped.connect(func(j: Jet) -> void:
		if j == _other():
			flares_seen[0] += 1)
	_check("joins", net.join(address) == "" and await _until(func() -> bool: return net.ready_to_fly and _other() and _other().active and _bot() and _bot().active, 25))
	_check("knows both names", _other().pilot_name == "Host" and _bot().pilot_name == "Viper")
	_put(Vector3(3000, 3000, 0), 0.0)
	await _wait(1.0)
	_watch = true
	await _wait(5.0)
	_watch = false
	_check("host's jet moves smoothly here", worst < 4.0, "surprise: worst %.2f m, usual %.2f m" % [worst, _sum / maxi(_n, 1)])
	await _wait(2.5)
	var seen_down := func() -> bool: return net.roster[me.id].kills == 1
	_check("shoots down the host with the gun", await _chase(_other, 250.0, true, seen_down, 25))
	_check("sees the host go down", await _until(func() -> bool: return _other().damage.dead, 2))
	_check("host comes back", await _until(func() -> bool: return _other().active and not _other().damage.dead and not _other().fm.crashed, 14))
	await _wait(0.6)
	for i in 3:
		me.heat.reload()
		await _wait(0.3)
		_check("missile locks on", await _chase(_other, 900.0 if i == 0 else 1500.0, false, func() -> bool: return me.heat.locked() and me.heat.seeing == _other(), 6))
		_check("missile fires", me.heat.fire(me, battle.missiles))
		_check("missile finishes", await _until(func() -> bool: return battle.missiles.flying.is_empty(), 30), str(battle.missiles.flying.map(func(m: Missiles.Missile) -> String: return "%s missile, %.1f s old, %d m/s" % ["their" if m.remote else "my", m.age, m.vel.length()])))
		await _wait(0.3 if i == 0 else 1.2)
	_check("saw the host's flares", flares_seen[0] > 0, str(flares_seen[0]))
	_check("shoots down the computer pilot", await _chase(_bot, 250.0, true, func() -> bool: return net.roster[-1].losses >= 1, 20))
	_check("sees the computer pilot go down", await _until(func() -> bool: return _bot().damage.dead, 2))
	_check("computer pilot comes back here too", await _until(func() -> bool: return not _bot().damage.dead and not _bot().fm.crashed, 12))
	await _wait(0.5)
	net.leave("leaving")
	_check("sky is empty after leaving", battle.others.is_empty() and not net.on)
	await _wait(1.5)
	net.join(address)
	_check("joins again", await _until(func() -> bool: return net.ready_to_fly and _other() and _other().active, 20))
	_check("is told when the host leaves", await _until(func() -> bool: return not net.on, 15))
	_finish()


# --- the waiting room, and coming back ---

## Pull the plug: nobody says goodbye.
func _cut() -> void:
	var peer := net.multiplayer.multiplayer_peer
	if role.begins_with("silent"):         # nothing is closed, but no word gets through any more
		net._ask_wait = 99.0
	elif peer is WebRTCMultiplayerPeer:
		peer.get_peer(1).connection.close()
	else:
		(peer as ENetMultiplayerPeer).get_peer(1).reset()


func _guests() -> Array:
	return net.roster.keys().filter(func(id: int) -> bool: return id > 1)


func _room_host() -> void:
	var calls := []
	net.called.connect(func(who: String, which: int, woman: bool) -> void: calls.append([who, which, woman]))
	_check("opens a room", net.host(0, 1, 0, not role.begins_with("room"), true) == "" and await _until(func() -> bool: return net.waiting, 15))
	_check("nobody flies yet", not net.ready_to_fly and battle.others.is_empty() and me.fm.on_ground and game.menu.visible)
	_check("sees the guest in the room", await _until(func() -> bool: return _guests().size() == 1, 40))
	if _guests().is_empty():
		_finish()
		return
	_check("guest is not ready", net.not_ready() == 1)
	await _heard("in")
	net.change_plan(1, 2, 2)
	_check("two teams of two", net.team_score(1) == 0 and net.roster.values().filter(func(r: Dictionary) -> bool: return r.team == 1).size() == 2 and net.roster.size() == 4)
	_check("guest changes jet and team, and is ready", await _until(func() -> bool: return net.not_ready() == 0 and net.roster[_guests()[0]].team == 1 and net.roster[_guests()[0]].kind == "f22", 8))
	_check("knows how good the guest's line is", await _until(func() -> bool: return net.links.has(_guests()[0]) and net.links[_guests()[0]][0] > 0, 5), str(net.links))
	net.start_match()
	_check("flies with the guest", await _until(func() -> bool: return net.ready_to_fly and _other() != null and _other().active, 6))
	_check("menu closed", not game.menu.visible)
	for jet: Jet in battle.others:
		jet.brain = null
	var first: int = _guests()[0]
	net.roster[first].kills = 3
	net._share_roster()
	net.call_out(1, false)
	_check("hears the guest call for help", await _until(func() -> bool: return ["Guest", 0, true] in calls, 8) and await _until(func() -> bool: return game.voices.log.any(func(f: String) -> bool: return f.begins_with("woman_call_1")), 9), str(calls))
	_note.rpc("cut", true)
	_check("notices the lost line", await _until(func() -> bool: return net.roster.has(first) and net.roster[first].away or not net.roster.has(first), 14))
	_check("the guest comes back", await _until(func() -> bool: return _guests().size() == 1 and _guests()[0] != first and not net.roster[_guests()[0]].away, 45), str(net.roster.keys()))
	var back: Dictionary = net.roster[_guests()[0]]
	_check("same score, team and jet", back.kills == 3 and back.team == 1 and back.kind == "f22" and back.name == "Guest", str(back))
	_check("flies here again", await _until(func() -> bool: return _other() != null and _other().active, 6))
	await _heard("flying again")
	net.back_to_room()
	_check("back on the ground", net.waiting and battle.others.is_empty() and me.fm.on_ground and game.menu.visible)
	await _heard("room again")
	net.change_plan(NetMatch.STRIKE, 1, 1)
	await _wait(0.5)
	net.start_match()
	_check("a ground attack from the same room", battle.ground.objectives_left() > 8 and net.jets_left == 6)
	_note.rpc("targets", battle.ground.targets.size())
	await _heard("saw targets")
	net.leave("done")
	await _wait(1.0)
	_finish()


func _room_guest() -> void:
	await _wait(1.0)
	net.finder.look()
	_check("finds the room", await _until(func() -> bool: return net.finder.found.size() > 0, 30) and net.finder.found.values()[0].waiting)
	if net.finder.found.is_empty():
		_finish()
		return
	var it: Dictionary = net.finder.found.values()[0]
	_check("goes in", net.join(it.code if it.code != "" else it.address) == "" and await _until(func() -> bool: return net.waiting, 25))
	_check("waits on the ground", not net.ready_to_fly and me.fm.on_ground and game.menu.visible and not game.menu.can_close())
	_note.rpc("in", true)
	_check("sees the new plan", await _until(func() -> bool: return net.mode == 1 and net.roster.size() == 4, 6))
	me.choose("f22")
	net.choose("f22", 1, false)
	_check("changes team", await _until(func() -> bool: return net.me().team == 1, 5))
	net.choose("f22", 0, true)
	_check("flies when the host starts", await _until(func() -> bool: return net.ready_to_fly and _other() != null and _other().active, 15))
	_check("on the chosen team", me.team == 1 and me.is_friend(_other()))
	var calls := []
	net.called.connect(func(who: String, which: int, woman: bool) -> void: calls.append([who, which, woman]))
	net.call_out(0, true)
	_check("hears the host call", await _until(func() -> bool: return ["Host", 1, false] in calls, 8), str(calls))
	await _heard("cut")
	_cut()
	_check("notices the lost line", await _until(func() -> bool: return net.back_left > 0.0, 14))
	_check("waits on the ground meanwhile", net.on and me.fm.on_ground and game.menu.visible)
	_told.clear()
	_check("gets back in by itself", await _until(func() -> bool: return net.ready_to_fly and _other() != null and _other().active, 50))
	_check("has the same score", net.me().kills == 3 and net.me().team == 1)
	_note.rpc("flying again", true)
	_check("goes back to the room with the host", await _until(func() -> bool: return net.waiting and battle.others.is_empty() and game.menu.visible, 8))
	_note.rpc("room again", true)
	await _heard("targets")
	_check("same ground attack", await _until(func() -> bool: return net.ready_to_fly and battle.ground.targets.size() == _told.targets, 5), str(battle.ground.targets.size()))
	var why := [""]
	net.left.connect(func(reason: String) -> void: why[0] = reason)
	_note.rpc("saw targets", true)
	_check("is told at once that the host ended it", await _until(func() -> bool: return not net.on, 3) and why[0] == "The host ended the match", why[0])
	_finish()


# --- a ground attack together ---

@rpc("any_peer", "reliable")
func _note(what: String, value: Variant) -> void:
	_told[what] = value


func _heard(what: String, limit := 12.0) -> bool:
	return await _until(func() -> bool: return _told.has(what), limit)


func _dead_list() -> Array:
	var list := []
	for t in battle.ground.targets:
		if t.dead:
			list.append(t.number)
	return list


func _first(kind: String, parked := true) -> GroundTarget:
	for t in battle.ground.targets:
		if t.kind == kind and not t.dead and t.road.is_empty() == parked:
			return t
	return null


## Hold the jet still in the air, looking at something, until done.
func _hover(at: Callable, look: Callable, done: Callable, limit: float, shoot := false) -> bool:
	var ok := await _until(func() -> bool:
		me.fm.spawn(at.call(), 0.0, 230.0)
		me.fm.basis = Basis.looking_at((look.call() - me.fm.pos).normalized())
		me.gun.trigger = shoot
		return done.call(), limit)
	me.gun.trigger = false
	return ok


func _far_away() -> void:
	_put(Vector3(-14000, 6000, 14000), 0.0)


func _strike_host() -> void:
	_check("starts a ground attack", net.host(NetMatch.STRIKE, 1, 1) == "")
	var ground := battle.ground
	_bot().brain = null
	_bot().fm.spawn(Vector3(14000, 5000, 14000), 0.0, 230.0)
	_far_away()
	_check("sees the guest arrive", await _until(func() -> bool: return _other() != null and _other().active, 40))
	_check("guest is on our side, the computer pilot is not", me.is_friend(_other()) and not me.is_friend(_bot()))
	_check("six jets between two people", net.jets_left == 6)
	await _heard("ready", 20)
	_note.rpc("targets", ground.targets.size())
	var seen_drop := [0, 0]
	ground.blast.connect(func(_p: Vector3, _b: float) -> void: seen_drop[1] += 1)
	var drops := func() -> bool:
		for f in ground.falling:
			if f.by == _other():
				seen_drop[0] = maxi(seen_drop[0], 2 if f.guided else 1)
		return false
	get_tree().process_frame.connect(drops)
	_check("guest's gun destroyed a truck", await _until(func() -> bool: return _dead_list().size() == 1, 15), str(_dead_list()))
	await _heard("bombed", 15)
	_check("saw the guest's bomb fall", seen_drop[0] >= 1)
	await _heard("guided", 20)
	_check("saw the guest's guided missile", seen_drop[0] == 2)
	_check("guest gets the credit", net.roster[_other().id].kills >= 3, str(net.roster[_other().id].kills))
	_note.rpc("dead", _dead_list())
	# drop one ourselves for the guest to see
	ground.drop(me, me.fm.pos)
	await _heard("shot at", 20)
	for t in ground.targets:               # no need to wait for them to reload
		if t.kind == "sam":
			t.rest = 0.0
	await _heard("sam seen", 25)
	_check("guest going down costs a jet", await _until(func() -> bool: return net.jets_left == 5, 8), str(net.jets_left))
	await _heard("back", 14)
	_check("sees the guest leave and return", await _until(func() -> bool: return _told.has("again") and _other() != null and _other().active, 15))
	_note.rpc("dead again", _dead_list())
	_note.rpc("along", _first("tank", false).along)
	await _heard("checked", 8)
	for t in ground.targets:
		if t.objective:
			ground.hurt(t, 500.0, me)
	_check("mission complete", await _until(func() -> bool: return battle.result == "MISSION COMPLETE", 3))
	net._round_wait = 1.5
	_check("a new attack begins", await _until(func() -> bool: return battle.result == "" and ground.objectives_left() > 8 and _dead_list().is_empty(), 5))
	_check("with new jets", net.jets_left == 6)
	await _heard("new round", 6)
	# lose the last jets
	net.jets_left = 2
	net._share_roster()
	me.take_blast(0.0, _bot())
	me.damage.hit(Damage.FUEL, 5.0)
	_note.rpc("die", true)
	_check("mission failed when the jets run out", await _until(func() -> bool: return battle.result == "MISSION FAILED", 10), str(net.jets_left))
	await _heard("saw failure", 6)
	net.leave("done")
	_check("ground is cleared after leaving", ground.targets.is_empty() and battle.mode == "free")
	_finish()


func _strike_guest() -> void:
	await _wait(1.0)
	net.finder.look()
	_check("finds the match", await _until(func() -> bool: return net.finder.found.size() > 0, 30), str(net.finder.found.values().map(func(m: Dictionary) -> String: return m.mode)))
	if net.finder.found.is_empty():
		_finish()
		return
	var address: String = net.finder.found.values()[0].address
	var ground := battle.ground
	_check("joins", net.join(address) == "" and await _until(func() -> bool: return net.ready_to_fly and _other() and _other().active and ground.targets.size() > 0, 12))
	_check("carries plenty", me.heat.missiles == 12 and me.stores.guided == 8 and me.stores.bombs == 12 and me.gun.ammo == 1500)
	_note.rpc("ready", true)
	await _heard("targets")
	_check("has the same targets", _told.get("targets") == ground.targets.size(), str(ground.targets.size()))
	var truck := _first("truck")
	_check("destroys a truck with the gun", await _hover(func() -> Vector3: return truck.position + Vector3(150, 200, 300), func() -> Vector3: return Bullets.lead_point(me.fm.pos, me.fm.vel, truck.middle(), Vector3.ZERO), func() -> bool: return truck.dead, 12, true))
	var fuel := _first("fuel")
	me.fm.spawn(fuel.position + Vector3(0, 250, 0), 0.0, 1.0)
	me.fm.basis = Basis.IDENTITY
	me.fm.vel = Vector3.DOWN * 150.0
	ground.drop(me, me.fm.pos)
	_far_away()
	_check("destroys a fuel tank with a bomb", await _until(func() -> bool: return fuel.dead, 12))
	_note.rpc("bombed", true)
	var radar := _first("radar")
	me.weapon = PlayerJet.GUIDED
	me.stores.reload()
	var spot := func() -> Vector3: return radar.position + Vector3(0, 1000, 1700)
	_check("locks on to the radar", await _hover(spot, func() -> Vector3: return radar.middle(), func() -> bool: return me.stores.locked() and me.stores.seeing == radar, 5))
	_check("fires a guided missile", me.stores.fire_guided(me, ground))
	_far_away()
	_check("destroys the radar with it", await _until(func() -> bool: return radar.dead, 18))
	await _wait(0.3)
	_note.rpc("guided", true)
	var host_drop := func() -> bool: return ground.falling.any(func(f: GroundWar.Falling) -> bool: return f.by == _other())
	_check("sees the host's bomb fall", await _until(host_drop, 6))
	await _heard("dead")
	_check("same wrecks on both PCs", _told.get("dead") == _dead_list(), "%s %s" % [_told.get("dead"), _dead_list()])
	# let a gun shoot at us
	var gun := _first("aa")
	var tracers := [0]
	_check("is hit by a gun", await _hover(func() -> Vector3: return gun.position + Vector3(0, 500, 700), func() -> Vector3: return gun.position + Vector3(0, 500, -900), func() -> bool:
		tracers[0] = maxi(tracers[0], battle.bullets.count())
		me.damage.repair()
		return me.last_hit_by is GroundTarget, 18))
	_check("sees its tracers", tracers[0] > 3, str(tracers[0]))
	_note.rpc("shot at", true)
	_put(Vector3(0, 5000, 0), 0.0)
	var sam := _first("sam")
	_check("a launcher fires at us, with a warning", await _hover(func() -> Vector3: return sam.position + Vector3(0, 2500, 3000), func() -> Vector3: return sam.position + Vector3(0, 2500, -3000), func() -> bool:
		me.damage.repair()
		return me.threat != null and me.threat.shooter is GroundTarget, 24))
	_note.rpc("sam seen", true)
	me.damage.hit(Damage.FUEL, 5.0)
	_check("goes down", await _until(func() -> bool: return me.damage.dead and net.jets_left == 5, 5))
	_check("gets another jet", await _until(func() -> bool: return not me.damage.dead and me.heat.missiles == 12, 11))
	_note.rpc("back", true)
	await _wait(0.3)
	net.leave("leaving")
	_check("ground is empty after leaving", ground.targets.is_empty())
	await _wait(1.0)
	_told.clear()
	net.join(address)
	_check("joins again", await _until(func() -> bool: return net.ready_to_fly and _other() and _other().active and ground.targets.size() > 0, 10))
	_far_away()
	await _wait(1.3)
	_note.rpc("again", true)
	await _heard("along")
	_check("late joiner sees the same wrecks", _told.get("dead again") == _dead_list(), "%s %s" % [_told.get("dead again"), _dead_list()])
	var gap: float = absf(_first("tank", false).along - float(_told.get("along", 0.0)))
	_check("convoy is in the same place", gap < 6.0, "%.1f m apart" % gap)
	_note.rpc("checked", true)
	_check("is told the mission is complete", await _until(func() -> bool: return battle.result == "MISSION COMPLETE", 5))
	_check("starts the new attack from the start line", await _until(func() -> bool: return battle.result == "" and ground.objectives_left() > 8 and me.fm.pos.x < -1000.0 and me.fm.pos.x > -4000.0, 6))
	_note.rpc("new round", true)
	await _heard("die")
	me.damage.hit(Damage.FUEL, 5.0)
	_check("is told the mission failed", await _until(func() -> bool: return battle.result == "MISSION FAILED", 10))
	_check("and no jet is left", not net.can_respawn())
	_note.rpc("saw failure", true)
	_check("is told when the host leaves", await _until(func() -> bool: return not net.on, 8))
	_finish()
