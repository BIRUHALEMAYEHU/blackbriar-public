class_name NetMatch
extends Node
## A match between PCs. Every PC flies its own jet and tells the others about it.
## The PC that fires decides what it hits; the PC that is hit works out its own damage.
## The host keeps the list of players and the score, and flies any computer pilots.
## In a ground attack the host also runs everything on the ground.

signal message(text: String)
signal joined                          # we are flying
signal room_opened                     # we are in the waiting room, on the ground
signal room_changed
signal called(who: String, which: int, woman: bool)      # somebody pressed F1 to F4
signal interrupted                     # the line to the host was lost; we are trying to get back
signal left(reason: String)

const PORT := 7777
const VERSION := 9                     # both PCs must have the same
const MAX_PLAYERS := 8
const SEND_EVERY := 1.0 / 30.0
const WIN_AT := 10
const NEXT_ROUND := 12.0
const RESPAWN_MIN := 3.0
const RESPAWN_AUTO := 8.0
const QUIET := 8.0                     # seconds without a word before the line counts as lost
const COME_BACK := 75.0                # how long a guest tries to get back in
const KEEP_PLACE := 90.0               # how long the host keeps the place and score of a lost guest
const MODES := ["Everyone for themselves", "Two teams", "Ground attack together"]
const STRIKE := 2
const JETS_EACH := 3                   # jets every person brings to a ground attack, shared by all
const TEAM_NAMES := ["", "Blue", "Red"]
const BOT_NAMES := ["Viper", "Raven", "Hornet", "Talon"]

var battle: Battle
var world: World
var finder := Finder.new()
var online := Online.new()
var on := false                        # in a match, or joining one
var ready_to_fly := false
var hosting := false                   # asking the engine is wrong once a line is lost: it then says yes
var waiting := false                   # in the waiting room: the host has not started yet
var in_room := false                   # the host has let us in (always true for the host)
var back_left := 0.0                   # seconds left to get back in after losing the line; 0 when all is well
var links := {}                        # id -> [milliseconds there and back, marks from 0 to 4], for guests
var roster := {}                       # id -> { name, team, kills, losses, bot, kind, ready, away }
var mode := 0
var winner := ""                       # who won, or how a ground attack ended
var jets_left := 0                     # in a ground attack
var level := 1                         # how good the enemy is
var my_name := "Pilot"
var endless := false                   # ammo never runs out, for everyone. The host chooses
var dead_time := 0.0
var _jets := {}                        # id -> Jet, all but the player
var _lives := {}                       # id -> how many times it has started, for jets flown here
var _bot_dead := {}
var _send_wait := 0.0
var _clock := 0.0                      # seconds flown on this PC, exactly as the jets moved
var _key := str(randi())               # tells this match apart when it answers from two networks
var _round_wait := 0.0
var _join_wait := 0.0
var _no_answer := ""                    # what to say when joining takes too long
var _bots_wanted := 0
var _use_room := false
var _call_wait := 0.0
var _where := ""                       # what we typed to join, to get back in
var _again := 0.0                      # until the next try to get back in
var _pass := "%08x%08x" % [randi(), randi()]     # proves to the host that we are the one who was lost
var _passes := {}                      # id -> their pass. Only the host has these
var _away := {}                        # id -> seconds since the guest was lost
var _silent := {}                      # id -> seconds since the guest was heard
var _quiet := 0.0                      # seconds since the host was heard
var _ask_wait := 0.0
var _asked := {}                       # number -> when we asked the host for a sign of life
var _asks := 0
var _answers: Array[bool] = []         # was each of the last few answered?
var _ms := 0.0
var _closing: MultiplayerPeer          # says goodbye before it closes
var _closing_wait := 0.0
var _attack := 0                       # counts ground attacks, so late news about an old one is ignored
var _hurt := {}                        # target number -> damage we did, not yet told to the host
var _clock_wait := 0.0


func _ready() -> void:
	add_child(finder)
	add_child(online)
	online.opened.connect(_on_line)
	online.failed.connect(func(why: String) -> void: _fail.call_deferred(why))
	online.closed_to_new.connect(func() -> void: message.emit("The internet line was lost for too long: the room code no longer works"))
	finder.describe = func() -> Dictionary: return {"name": my_name, "players": people(), "mode": MODES[mode], "version": VERSION, "key": _key, "code": online.code, "waiting": waiting}
	multiplayer.peer_disconnected.connect(_on_peer_left)
	multiplayer.connected_to_server.connect(func() -> void: _hello.rpc_id(1, VERSION, my_name, battle.player.kind_id, _pass))
	multiplayer.connection_failed.connect(func() -> void: _fail.call_deferred("Could not reach that match"))
	multiplayer.server_disconnected.connect(func() -> void: _lost_line.call_deferred())
	battle.missiles.launched.connect(_on_launched)
	battle.missiles.lost.connect(_on_lost)
	battle.missiles.ended.connect(_on_ended)
	battle.missiles.dodged.connect(func(jet: Jet, m: Missiles.Missile) -> void:
		if ready_to_fly and m.remote and jet == battle.player:
			_dodge.rpc(m.shooter.id, m.serial))
	battle.missiles.flare_dropped.connect(func(jet: Jet) -> void:
		if ready_to_fly and not jet.remote:
			_flares.rpc(jet.id))
	battle.player.went_down.connect(_on_down)
	var ground := battle.ground
	ground.hurt_there.connect(func(t: GroundTarget, amount: float, _by: Node3D) -> void:
		_hurt[t.number] = float(_hurt.get(t.number, 0.0)) + amount)
	ground.destroyed.connect(_on_ground_destroyed)
	ground.gun_started.connect(func(t: GroundTarget) -> void:
		if ready_to_fly and hosting:
			_gun.rpc(t.number, t.foe.id))
	ground.dropped.connect(func(f: GroundWar.Falling) -> void:
		if ready_to_fly:
			_drop.rpc(f.by.id, f.target.number if f.target else -1, f.guided, f.pos, f.vel))


## Everyone but the computer pilots, also those whose place is kept.
func people() -> int:
	var n := 0
	for id: int in roster:
		if not roster[id].bot:
			n += 1
	return n


static func clean_name(s: String) -> String:
	s = s.strip_edges().strip_escapes().left(14)
	return s if s != "" else "Pilot"


# --- starting and leaving ---

## internet: get a room code first, so that friends anywhere can join. The match starts when the code is there.
## room: meet in the waiting room first, until start_match().
func host(new_mode: int, bots: int, bot_level := 1, internet := false, room := false) -> String:
	leave()
	_use_room = room
	mode = new_mode
	level = bot_level
	_bots_wanted = bots
	if internet:
		return _wait_for(online.open_room(), 15.0, Online.NO_SERVICE)
	_finish_closing()                      # it may still hold the port
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		return "Could not start. Is another match already running on this PC?"
	_start_hosting(peer)
	return ""


func _wait_for(problem: String, seconds: float, no_answer: String) -> String:
	on = problem == ""
	_join_wait = seconds
	_no_answer = no_answer
	return problem


## The internet service has answered.
func _on_line(peer: MultiplayerPeer) -> void:
	if peer.get_unique_id() == 1:
		_start_hosting(peer)
	else:
		multiplayer.multiplayer_peer = peer
		_join_wait = Online.PATIENCE + 5.0


func _start_hosting(peer: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = peer
	roster = {}
	_add_to_roster(1, my_name, false, battle.player.kind_id)
	_add_bots()
	on = true
	hosting = true
	in_room = true
	jets_left = JETS_EACH
	battle.player.set_endless(endless)
	finder.answer()
	if _use_room:
		waiting = true
		_land()
		room_opened.emit()
	else:
		_begin()


func _add_bots() -> void:
	for i in mini(_bots_wanted, BOT_NAMES.size()):
		_add_to_roster(-1 - i, BOT_NAMES[i], true, "su27" if i % 2 == 0 else "mig29")
		roster[-1 - i].level = level


## where: a room code like HAWK-4827, or the address of a PC nearby.
func join(where: String) -> String:
	leave()
	_where = where
	return _dial(where)


func _dial(where: String) -> String:
	var code := Online.tidy(where)
	if code != "":
		return _wait_for(online.enter(code), 15.0, Online.NO_SERVICE)
	var peer := ENetMultiplayerPeer.new()
	if not where.is_valid_ip_address() or peer.create_client(where, PORT) != OK:
		return "Type a room code like HAWK-4827, or an address like 192.168.43.12"
	multiplayer.multiplayer_peer = peer
	return _wait_for("", 8.0, "No answer from that match. Check that both PCs are on the same Wi-Fi, and that Windows Firewall allows the game on the host.")


func leave(reason := "") -> void:
	if not on:
		return
	var said := in_room and back_left <= 0.0 and _say_goodbye()
	on = false
	hosting = false
	waiting = false
	in_room = false
	back_left = 0.0
	winner = ""
	finder.stop()
	_land()
	roster = {}
	links = {}
	_passes.clear()
	_away.clear()
	_silent.clear()
	battle.player.team = 0
	_let_go(said)
	online.close()
	left.emit(reason)


## Out of the sky, but still together.
func _land() -> void:
	ready_to_fly = false
	_jets.clear()
	_bot_dead.clear()
	_hurt.clear()
	battle.stop()
	battle.player.id = 0


## Tell the others that this is on purpose, so that nobody waits for us.
func _say_goodbye() -> bool:
	if multiplayer.get_peers().is_empty():
		return false
	if hosting:
		_host_left.rpc()
	else:
		_guest_left.rpc_id(1)
	return true


## slowly: the last words are still on their way.
func _let_go(slowly := false) -> void:
	_finish_closing()
	var peer := multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if slowly:
		_closing = peer
		_closing_wait = 0.5
	elif peer:
		peer.close()


func _finish_closing() -> void:
	if _closing:
		_closing.close()
	_closing = null


func _process(dt: float) -> void:
	_call_wait -= dt
	if _closing:
		_closing.poll()
		_closing_wait -= dt
		if _closing_wait <= 0.0:
			_finish_closing()


@rpc("authority", "reliable")
func _host_left() -> void:
	leave.call_deferred("The host ended the match")


@rpc("any_peer", "reliable")
func _guest_left() -> void:
	if hosting:
		_forget(multiplayer.get_remote_sender_id(), " left")


# --- the waiting room ---

## The host starts for everyone who is here. Others can still join later.
func start_match() -> void:
	if not waiting or not hosting:
		return
	waiting = false
	_clear_scores()
	jets_left = JETS_EACH * people()
	_begin()
	_share_roster()
	if mode == STRIKE:
		_ground.rpc(_attack, level, 0.0, {}, false)


## The host brings everyone back to the waiting room.
func back_to_room() -> void:
	if not ready_to_fly or not hosting:
		return
	waiting = true
	_clear_scores()
	for id: int in roster:
		roster[id].ready = roster[id].bot or id == 1
	_land()
	_share_roster()
	room_opened.emit()


func _clear_scores() -> void:
	winner = ""
	for id: int in roster:
		roster[id].kills = 0
		roster[id].losses = 0


## The host picks another kind of match while waiting.
func change_plan(new_mode: int, bots: int, bot_level: int) -> void:
	if not waiting or not hosting:
		return
	var again := new_mode != mode
	mode = new_mode
	_bots_wanted = bots
	level = bot_level
	var old := roster
	roster = {}
	for id: int in old:
		if not old[id].bot:
			var team: int = old[id].team
			_add_to_roster(id, old[id].name, false, old[id].kind)
			roster[id].ready = old[id].ready
			roster[id].away = old[id].away
			if not again:
				roster[id].team = team
	_add_bots()
	_share_roster()


## What this player wants while waiting: a jet, a team (in a team match), and whether they are ready.
func choose(kind: String, team: int, ready: bool) -> void:
	if waiting and hosting:
		_take_choice(1, kind, team, true)
	elif waiting:
		_choice.rpc_id(1, kind, team, ready)


@rpc("any_peer", "reliable")
func _choice(kind: String, team: int, ready: bool) -> void:
	if waiting and hosting:
		_take_choice(multiplayer.get_remote_sender_id(), kind, team, ready)


func _take_choice(id: int, kind: String, team: int, ready: bool) -> void:
	if not roster.has(id):
		return
	if kind in JetKind.PLAYABLE:
		roster[id].kind = kind
	if mode == 1 and team in [1, 2]:
		roster[id].team = team
	roster[id].ready = ready
	_share_roster()


## Me in the list, or nothing.
func me() -> Dictionary:
	return roster.get(multiplayer.get_unique_id(), {}) if in_room else {}


func not_ready() -> int:
	var n := 0
	for id: int in roster:
		if not roster[id].ready and not roster[id].away:
			n += 1
	return n


## The code of the room we are in, so that everyone in it can invite others.
func room_code() -> String:
	return online.code if online.code != "" else (Online.tidy(_where) if in_room and not hosting else "")


# --- how good the lines are, and getting back after losing one ---

func _check_line(dt: float) -> void:
	_ask_wait -= dt
	if hosting:
		for id: int in _silent.keys():
			_silent[id] += dt
			if _silent[id] > QUIET + 2.0:
				_lose_guest(id)
		for id: int in _away.keys():
			_away[id] += dt
			if _away[id] > KEEP_PLACE:
				_forget(id, " did not come back")
		if _ask_wait <= 0.0:
			_ask_wait = 1.0
			_links.rpc(links)
		return
	_quiet += dt
	if _quiet > QUIET or multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_lost_line()
		return
	if _ask_wait > 0.0:
		return
	_ask_wait = 1.0
	var now := Time.get_ticks_msec()
	for number: int in _asked.keys():
		if now - int(_asked[number]) > 2000:
			_asked.erase(number)
			_note_answer(false)
	_asks += 1
	_asked[_asks] = now
	_ask.rpc_id(1, _asks, roundi(_ms), _marks())


func _note_answer(came: bool) -> void:
	_answers.append(came)
	if _answers.size() > 10:
		_answers.pop_front()


## 4 is great, 0 is hardly playable. One lost answer in ten costs a mark.
func _marks() -> int:
	if _answers.is_empty():
		return 4
	var marks := 4 if _ms < 100.0 else (3 if _ms < 180.0 else (2 if _ms < 300.0 else 1))
	return maxi(marks - _answers.count(false), 0)


@rpc("any_peer", "unreliable")
func _ask(number: int, ms: int, marks: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if hosting and _silent.has(id):
		_silent[id] = 0.0
		links[id] = [clampi(ms, 0, 9999), clampi(marks, 0, 4)]
		_answer.rpc_id(id, number)


@rpc("authority", "unreliable")
func _answer(number: int) -> void:
	_quiet = 0.0
	if _asked.has(number):
		var ms := float(Time.get_ticks_msec() - int(_asked[number]))
		_ms = ms if _ms == 0.0 else lerpf(_ms, ms, 0.3)
		_asked.erase(number)
		_note_answer(true)


@rpc("authority", "unreliable")
func _links(list: Dictionary) -> void:
	_quiet = 0.0
	links = list


## Is the line to the host having trouble right now?
func shaky() -> bool:
	return in_room and not hosting and _quiet > 3.0


## Our line to the host is gone. Keep trying to get back for a while.
func _lost_line() -> void:
	if not on or hosting:
		return
	if back_left > 0.0:
		_fail("")
		return
	if not in_room:
		leave("Could not reach that match")
		return
	back_left = COME_BACK
	_again = 1.0
	in_room = false
	waiting = false
	_land()
	_let_go()
	online.close()
	interrupted.emit()


## A try to join did not work.
func _fail(why: String) -> void:
	if back_left > 0.0:
		_let_go()
		online.close()
		_again = 4.0
	else:
		leave(why)


func _get_back(dt: float) -> void:
	back_left -= dt
	if back_left <= 0.0:
		leave("The connection was lost, and getting back in did not work. The host may have quit")
		return
	if _again > 0.0:
		_again -= dt
		if _again <= 0.0 and _dial(_where) != "":
			_again = 4.0
		return
	_join_wait -= dt
	if _join_wait <= 0.0:
		_fail("")


func _begin() -> void:
	waiting = false
	battle.start_online(mode == STRIKE)
	battle.player.id = multiplayer.get_unique_id()
	ready_to_fly = true
	if mode == STRIKE and hosting:
		_attack += 1
		battle.ground.build_strike(level)
	_sync_jets()
	spawn_player()
	joined.emit()


func _add_to_roster(id: int, who: String, bot: bool, kind := "su27") -> void:
	var team := 0
	if mode == STRIKE:
		team = 2 if bot else 1
	elif mode == 1:
		var blue := 0
		var red := 0
		for other: int in roster:
			if roster[other].team == 1:
				blue += 1
			else:
				red += 1
		team = 1 if blue <= red else 2
	roster[id] = {"name": who, "team": team, "kills": 0, "losses": 0, "bot": bot, "kind": kind, "ready": bot or id == 1, "away": false}


@rpc("any_peer", "reliable")
func _hello(version: int, who: String, kind := "f16", pass_word := "") -> void:
	if not hosting:
		return
	var id := multiplayer.get_remote_sender_id()
	if roster.has(id):
		return
	if version != VERSION:
		_refuse.rpc_id(id, "The other PC has a different version of the game")
		return
	kind = kind if kind in JetKind.PLAYABLE else "f16"
	var before: Variant = _passes.find_key(pass_word) if pass_word.length() == 16 else null
	if before == null and people() >= MAX_PLAYERS:
		_refuse.rpc_id(id, "That match is full")
		return
	if before != null:                     # back again: same place, same score
		if not _away.has(before):
			_lose_guest(before, true)
		roster[id] = roster[before]
		roster[id].away = false
		roster[id].ready = false
		roster[id].kind = kind
		roster.erase(before)
		_passes.erase(before)
		_away.erase(before)
	else:
		_add_to_roster(id, _free_name(clean_name(who)), false, kind)
		if mode == STRIKE and winner == "":
			jets_left += JETS_EACH
	_passes[id] = pass_word
	_silent[id] = 0.0
	_share_roster()
	if mode == STRIKE and not waiting:
		var gone := {}
		for t in battle.ground.targets:
			if t.dead:
				gone[t.number] = t.along
		_ground.rpc_id(id, _attack, level, battle.ground.clock, gone, false)
	_tell(roster[id].name + (" is back" if before != null else " joined"))


## Two people called Pilot become Pilot and Pilot 2.
func _free_name(who: String) -> String:
	var taken := roster.values().map(func(r: Dictionary) -> String: return r.name)
	var out := who
	var n := 2
	while out in taken:
		out = "%s %d" % [who.left(12), n]
		n += 1
	return out


@rpc("authority", "reliable")
func _refuse(why: String) -> void:
	leave.call_deferred(why)


func _on_peer_left(id: int) -> void:
	if on and hosting:
		_lose_guest(id)


## The line to a guest is gone, without a goodbye. Keep the place for a while.
func _lose_guest(id: int, back_already := false) -> void:
	_silent.erase(id)
	links.erase(id)
	if not roster.has(id) or _away.has(id):
		return
	_away[id] = 0.0
	roster[id].away = true
	if id in multiplayer.get_peers():
		(multiplayer as SceneMultiplayer).disconnect_peer(id)
	if not back_already:
		_share_roster()
		_tell(roster[id].name + " lost the connection. Their place is kept")


## A guest is really gone.
func _forget(id: int, how: String) -> void:
	_silent.erase(id)
	links.erase(id)
	_passes.erase(id)
	_away.erase(id)
	if not roster.has(id):
		return
	var who: String = roster[id].name
	roster.erase(id)
	if mode == STRIKE and not waiting:     # their jets go with them, but never the last one
		jets_left = maxi(jets_left - JETS_EACH, 1)
	_share_roster()
	_tell(who + how)


# --- the list of players ---

func _share_roster() -> void:
	_set_roster.rpc(roster, mode, winner, world.time_index, jets_left, endless, waiting, level)
	if ready_to_fly:
		_show_result()
		_sync_jets()
	room_changed.emit()


@rpc("authority", "reliable")
func _set_roster(list: Dictionary, new_mode: int, won: String, time: int, jets: int, no_limit: bool, in_waiting: bool, new_level: int) -> void:
	roster = list
	mode = new_mode
	level = clampi(new_level, 0, GroundWar.SKILL.size() - 1)
	winner = won
	jets_left = jets
	endless = no_limit
	battle.player.set_endless(endless)
	if world.time_index != time:
		world.set_time(time)
	if not roster.has(multiplayer.get_unique_id()):
		return
	if not in_room:
		in_room = true
		back_left = 0.0
		_quiet = 0.0
		_ms = 0.0
		_asked.clear()
		_answers.clear()
	if in_waiting:
		if not waiting:
			waiting = true
			_land()
			room_opened.emit()
		room_changed.emit()
		return
	if not ready_to_fly:
		_begin()
	else:
		_sync_jets()
	_show_result()
	room_changed.emit()


## A ground attack is won or lost by everyone. This also silences the enemy guns.
func _show_result() -> void:
	battle.result = winner if mode == STRIKE else ""


## Make the jets in the sky match the list.
func _sync_jets() -> void:
	var me := battle.player
	for id: int in _jets.keys():
		if not roster.has(id) or roster[id].away:
			battle.remove_jet(_jets[id])
			_jets.erase(id)
			_bot_dead.erase(id)
	for id: int in roster:
		var who: Dictionary = roster[id]
		if id == me.id:
			me.team = who.team
			me.pilot_name = who.name
	for id: int in roster:
		if id == me.id or _jets.has(id) or roster[id].away:
			continue
		var who: Dictionary = roster[id]
		var mine: bool = who.bot and hosting
		var jet: Jet = Jet.new() if mine else RemoteJet.new()
		jet.id = id
		jet.team = who.team
		jet.pilot_name = who.name
		if mine:
			jet.brain = BotPilot.new()
		jet.build(battle.island, not me.is_friend(jet), who.kind)
		if mine:
			jet.load_lightly()
		_jets[id] = jet
		battle.add_jet(jet)
		if mine:
			jet.went_down.connect(_on_down)
			_spawn(jet)
		else:
			(jet as RemoteJet).hit_here.connect(_on_hit_here)
			(jet as RemoteJet).blast_here.connect(_on_blast_here)


## A jet, or something on the ground that shoots.
func shooter_of(id: int) -> Node3D:
	if id > -1000:
		return jet_of(id)
	return _target(-1000 - id)


func _target(number: int) -> GroundTarget:
	return battle.ground.targets[number] if number >= 0 and number < battle.ground.targets.size() else null


func jet_of(id: int) -> Jet:
	return battle.player if id == battle.player.id else _jets.get(id)


## May this sender speak for this jet?
func _owns(sender: int, id: int) -> bool:
	return sender == id or (id < 0 and sender == 1)


# --- coming back to life ---

func spawn_player() -> void:
	dead_time = 0.0
	_spawn(battle.player)
	message.emit("Destroy the marked targets together" if mode == STRIKE else "Fight! First to %d" % WIN_AT)


## Start high up, facing the middle, as far from enemies as we can manage.
func _spawn(jet: Jet) -> void:
	if mode == STRIKE:
		_spawn_strike(jet)
		return
	var best := Vector3.ZERO
	var best_gap := -1.0
	for i in 8:
		var angle := randf() * TAU
		if jet.team == 1:
			angle = randf_range(-0.6, 0.6)
		elif jet.team == 2:
			angle = PI + randf_range(-0.6, 0.6)
		var spot := Vector3(cos(angle), 0, sin(angle)) * randf_range(3500.0, 4500.0)
		spot.y = maxf(battle.island.land_height(spot.x, spot.z), 0.0) + randf_range(1300.0, 1900.0)
		var gap := 20000.0
		for other: Jet in battle.missiles.jets:
			if other != jet and not jet.is_friend(other) and other.active and not other.fm.crashed:
				gap = minf(gap, spot.distance_to(other.fm.pos))
		if gap > best_gap:
			best_gap = gap
			best = spot
	_start_jet(jet, best, atan2(best.x, best.z))


func _start_jet(jet: Jet, at: Vector3, heading: float) -> void:
	jet.fm.spawn(at, heading, 230.0)
	if jet.brain:
		jet.brain.reset(int(roster[jet.id].get("level", 1)))
	jet.reset()
	_lives[jet.id] = int(_lives.get(jet.id, 0)) + 1


## Friends side by side in the west, enemy fighters near the targets.
func _spawn_strike(jet: Jet) -> void:
	var place := maxi(roster.keys().find(jet.id), 0)
	if jet.team == 1:
		_start_jet(jet, Vector3(-2500, 1500 + place * 40, 1500 + place * 150), -PI * 0.5)
	else:
		var at := Vector3(8500, 2000, randf_range(-1500, 3500))
		at.y = battle.island.land_height(at.x, at.z) + 1300.0
		_start_jet(jet, at, PI * 0.5)


func can_respawn() -> bool:
	return ready_to_fly and battle.player.damage.dead and dead_time > RESPAWN_MIN and has_spare()


## Is there a jet for you? In a ground attack everyone shares a few.
func has_spare() -> bool:
	return mode != STRIKE or (winner == "" and jets_left > _people_flying())


func _people_flying() -> int:
	var n := 0
	for id: int in roster:
		var jet := jet_of(id)
		if not roster[id].bot and jet and not jet.damage.dead and not jet.fm.crashed:
			n += 1
	return n


# --- every frame ---

func step(dt: float) -> void:
	if not on:
		return
	if back_left > 0.0:
		_get_back(dt)
		return
	if in_room:
		_check_line(dt)
	if waiting or back_left > 0.0:
		return
	if not ready_to_fly:
		_join_wait -= dt
		if _join_wait <= 0.0:
			leave(_no_answer)
		return
	if battle.player.damage.dead:
		dead_time += dt
		if dead_time > RESPAWN_AUTO and has_spare():
			spawn_player()
	if hosting:
		_run_match(dt)


## Call after the jets have moved.
func send(dt: float) -> void:
	_clock += dt
	if not ready_to_fly:
		return
	_send_wait -= dt
	if _send_wait <= 0.0:
		_send_wait = maxf(_send_wait + SEND_EVERY, 0.0)
		_send(battle.player)
		for id: int in _jets:
			if not _jets[id].remote:
				_send(_jets[id])
		for number: int in _hurt:
			_ground_hurt.rpc_id(1, _attack, number, _hurt[number])
		_hurt.clear()
	if mode == STRIKE and hosting:
		_clock_wait -= dt
		if _clock_wait <= 0.0:
			_clock_wait = 1.0
			_ground_clock.rpc(battle.ground.clock)


func _send(jet: Jet) -> void:
	_state.rpc(jet.id, RemoteJet.pack(jet, int(_lives.get(jet.id, 0)), int(_clock * 1e6)))


@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func _state(id: int, data: PackedByteArray) -> void:
	var jet: Jet = _jets.get(id)
	if jet and jet.remote and _owns(multiplayer.get_remote_sender_id(), id):
		(jet as RemoteJet).receive(data)


func _run_match(dt: float) -> void:
	for id: int in _bot_dead.keys():
		_bot_dead[id] += dt
		if _bot_dead[id] > RESPAWN_AUTO and mode != STRIKE:      # there, shot down fighters stay down
			_bot_dead.erase(id)
			_spawn(_jets[id])
	if mode == STRIKE and winner == "":
		if battle.ground.objectives_left() == 0:
			_end_attack("MISSION COMPLETE")
		elif jets_left <= 0 and _people_flying() == 0:
			_end_attack("MISSION FAILED")
	if winner != "":
		_round_wait -= dt
		if _round_wait <= 0.0:
			winner = ""
			for id: int in roster:
				roster[id].kills = 0
				roster[id].losses = 0
			if mode == STRIKE:
				_new_attack()
				return
			_share_roster()
			_tell("New round. First to %d" % WIN_AT)


# --- the ground attack ---

func _end_attack(how: String) -> void:
	winner = how
	_round_wait = NEXT_ROUND
	_share_roster()


## Everyone starts again with new jets and new targets.
func _new_attack() -> void:
	_attack += 1
	jets_left = JETS_EACH * people()
	battle.ground.build_strike(level)
	_share_roster()
	_ground.rpc(_attack, level, 0.0, {}, true)
	_bot_dead.clear()
	for id: int in _jets:
		if not _jets[id].remote:
			_spawn(_jets[id])
	spawn_player()


## What stands on the ground. Every PC builds the same places; gone lists what is already destroyed.
@rpc("authority", "reliable")
func _ground(attack: int, new_level: int, now: float, gone: Dictionary, again: bool) -> void:
	if not ready_to_fly:
		return
	_attack = attack
	level = clampi(new_level, 0, GroundWar.SKILL.size() - 1)
	_hurt.clear()
	battle.ground.build_strike(level, true)
	battle.ground.set_clock(now)
	for number: int in gone:
		if _target(number):
			battle.ground.wreck(_target(number), gone[number])
	if again:
		spawn_player()


@rpc("authority", "unreliable_ordered", "call_remote", 2)
func _ground_clock(now: float) -> void:
	if ready_to_fly:
		battle.ground.set_clock(now)


## A guest hit something on the ground.
@rpc("any_peer", "reliable")
func _ground_hurt(attack: int, number: int, amount: float) -> void:
	var t := _target(number)
	if hosting and attack == _attack and t and is_finite(amount) and amount > 0.0:
		battle.ground.hurt(t, amount, jet_of(multiplayer.get_remote_sender_id()))


func _on_ground_destroyed(t: GroundTarget, by: Node3D) -> void:
	if not ready_to_fly or not hosting:
		return
	var who: int = by.id if by else 0
	_ground_gone.rpc(t.number, t.along, who)
	if roster.has(who):
		roster[who].kills += 1
		_share_roster()


@rpc("authority", "reliable")
func _ground_gone(number: int, along: float, by: int) -> void:
	if _target(number):
		battle.ground.destroy_remote(_target(number), along, jet_of(by))


@rpc("authority", "reliable")
func _gun(number: int, at: int) -> void:
	if _target(number) and jet_of(at):
		battle.ground.fire_remote(_target(number), jet_of(at))


@rpc("any_peer", "reliable")
func _drop(from: int, number: int, guided: bool, at: Vector3, velocity: Vector3) -> void:
	var jet := jet_of(from)
	if jet and jet.remote and mode == STRIKE and _owns(multiplayer.get_remote_sender_id(), from) and at.is_finite() and velocity.is_finite():
		battle.ground.show_remote(jet, _target(number), guided, at, velocity)


# --- hits, sent to the PC that flies the jet that was hit ---

func _on_hit_here(jet: RemoteJet, part: String, shooter: Node3D) -> void:
	_hit.rpc_id(maxi(jet.id, 1), jet.id, shooter.id, part)


func _on_blast_here(jet: RemoteJet, miss: float, shooter: Node3D) -> void:
	_blast.rpc_id(maxi(jet.id, 1), jet.id, shooter.id, miss)


@rpc("any_peer", "reliable")
func _hit(id: int, from: int, part: String) -> void:
	var jet := jet_of(id)
	var shooter := shooter_of(from)
	if jet == null or shooter == null or jet.remote or jet.fm.crashed or not part in Damage.PARTS or not _owns(multiplayer.get_remote_sender_id(), from):
		return
	battle.effects.sparks(jet.fm.pos)
	jet.take_hit(part, shooter)


@rpc("any_peer", "reliable")
func _blast(id: int, from: int, miss: float) -> void:
	var jet := jet_of(id)
	var shooter := shooter_of(from)
	if jet == null or shooter == null or jet.remote or jet.fm.crashed or not is_finite(miss) or not _owns(multiplayer.get_remote_sender_id(), from):
		return
	jet.take_blast(maxf(miss, 0.0), shooter)


# --- missiles and flares ---

func _on_launched(m: Missiles.Missile) -> void:
	if ready_to_fly and not m.remote:
		_launch.rpc(m.shooter.id, m.serial, m.hunted.id, m.pos, m.vel)


func _on_lost(m: Missiles.Missile) -> void:
	if ready_to_fly and not m.remote:
		_lose.rpc(m.shooter.id, m.serial, m.flare != null)


func _on_ended(m: Missiles.Missile) -> void:
	if ready_to_fly and not m.remote:
		_end.rpc(m.shooter.id, m.serial, m.pos, m.age < Missiles.LIFE and m.vel.length() > 180.0)


@rpc("any_peer", "reliable")
func _launch(from: int, serial: int, target: int, at: Vector3, velocity: Vector3) -> void:
	var shooter := shooter_of(from)
	if shooter and shooter.remote and _owns(multiplayer.get_remote_sender_id(), from) and at.is_finite() and velocity.is_finite():
		battle.missiles.show_remote(shooter, serial, jet_of(target), at, velocity)


@rpc("any_peer", "reliable")
func _lose(from: int, serial: int, to_flare: bool) -> void:
	var m := _their_missile(from, serial)
	if m:
		battle.missiles.lose_remote(m, to_flare)


## Somebody threw off a missile that was fired here.
@rpc("any_peer", "reliable")
func _dodge(from: int, serial: int) -> void:
	for m in battle.missiles.flying:
		if not m.remote and m.shooter.id == from and m.serial == serial and m.target and m.target.remote and _owns(multiplayer.get_remote_sender_id(), m.target.id):
			m.target = null
			m.flare = null


@rpc("any_peer", "reliable")
func _end(from: int, serial: int, at: Vector3, bang: bool) -> void:
	var m := _their_missile(from, serial)
	if m:
		battle.missiles.end_remote(m)
		if bang and at.is_finite():
			battle._on_burst(at, null, m.shooter, 0.0)


func _their_missile(from: int, serial: int) -> Missiles.Missile:
	var shooter := shooter_of(from)
	if shooter == null or not _owns(multiplayer.get_remote_sender_id(), from):
		return null
	return battle.missiles.find_remote(shooter, serial)


@rpc("any_peer", "reliable")
func _flares(id: int) -> void:
	var jet := jet_of(id)
	if jet and jet.remote and _owns(multiplayer.get_remote_sender_id(), id):
		battle.missiles.drop_flares(jet)


# --- short calls over the radio ---

func call_out(which: int, woman: bool) -> void:
	if ready_to_fly and _call_wait <= 0.0:
		_call_wait = 1.5
		_called.rpc(which, woman)
		called.emit(my_name, which, woman)


## Everyone hears it, except the other team.
@rpc("any_peer", "reliable")
func _called(which: int, woman: bool) -> void:
	var from := jet_of(multiplayer.get_remote_sender_id())
	if ready_to_fly and from and which >= 0 and which < Voices.QUICK.size() and (mode == 0 or battle.player.is_friend(from)):
		called.emit(from.pilot_name, which, woman)


# --- score ---

func _on_down(jet: Jet) -> void:
	if not ready_to_fly:
		return
	if jet == battle.player:
		dead_time = 0.0
	else:
		_bot_dead[jet.id] = 0.0
	var killer: int = jet.last_hit_by.id if jet.last_hit_by else 0
	if hosting:
		_count(jet.id, killer, jet.damage.cause)
	else:
		_down.rpc_id(1, jet.id, killer, jet.damage.cause)


@rpc("any_peer", "reliable")
func _down(id: int, killer: int, cause: String) -> void:
	if ready_to_fly and hosting and _owns(multiplayer.get_remote_sender_id(), id):
		_count(id, killer, cause.left(40))


func _count(id: int, killer: int, cause: String) -> void:
	if not roster.has(id):
		return
	var who: String = roster[id].name
	var by_other := roster.has(killer) and killer != id
	if winner == "":
		roster[id].losses += 1
		if mode == STRIKE and not roster[id].bot:
			jets_left = maxi(jets_left - 1, 0)
		if by_other:
			roster[killer].kills += 1
			if mode != STRIKE and score_of(killer) >= WIN_AT:
				winner = roster[killer].name if mode == 0 else TEAM_NAMES[roster[killer].team] + " team"
				_round_wait = NEXT_ROUND
	_share_roster()
	var gunner := shooter_of(killer) as GroundTarget
	if gunner:
		_tell("%s was shot down by %s" % [who, "a SAM" if gunner.kind == "sam" else "an AA gun"])
		return
	_tell("%s shot down %s" % [roster[killer].name, who] if by_other else "%s went down: %s" % [who, cause.to_lower()])


## Kills that count toward winning: your own, or your whole team's.
func score_of(id: int) -> int:
	if mode != 1:
		return roster[id].kills
	return team_score(roster[id].team)


func team_score(team: int) -> int:
	var sum := 0
	for id: int in roster:
		if roster[id].team == team:
			sum += roster[id].kills
	return sum


func _tell(text: String) -> void:
	_say.rpc(text)
	message.emit(text)


@rpc("authority", "reliable")
func _say(text: String) -> void:
	message.emit(text)
