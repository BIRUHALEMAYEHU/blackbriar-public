class_name Recon
extends RefCounted
## Two missions about getting home alive: photograph enemy places, or escape from deep inside enemy land.

const NEAR := 3500.0                   # how close an ordinary jet's camera needs to be
const HOLD := 1.6                      # seconds a place must stay in the picture
const HOME := 3500.0                   # this close to the runway counts as home


class Site:
	var name := ""
	var pos := Vector3.ZERO
	var taken := 0.0                   # 1 is a finished picture


var battle: Battle
var sites: Array[Site] = []
var on := false
var spying := false
var looking_at: Site                   # what the camera sees now
var flash := 0.0
var _see := 0.0


func _init(p_battle: Battle) -> void:
	battle = p_battle


func clear() -> void:
	on = false
	sites.clear()
	looking_at = null
	flash = 0.0


func start_spying(level: int) -> void:
	clear()
	on = true
	spying = true
	var war := battle.ground
	war.clear()
	war.skill = GroundWar.SKILL[level]
	war.low_safe = 220.0
	var fuel := war.flat_place(war._town("Kessen"), 1600.0, 90.0)
	war.add("depot", fuel, 0.4)
	for i in 4:
		war.add("fuel", fuel + Vector2(45.0 + (i % 2) * 26.0, (i / 2) * 26.0 - 13.0))
	_site("Fuel depot", fuel)
	var station := war.flat_place(Vector2(6500, 500), 2600.0, 40.0)
	war.add("radar", station, 0.8)
	war.add("depot", station + Vector2(48, 22), 1.2)
	_site("Radar station", station)
	var tanks := war.flat_place(Vector2(9500, 3600), 1800.0, 90.0)
	for i in 10:
		war.add("tank", tanks + Vector2((i % 5) * 11.0 - 22.0, (i / 5) * 16.0 - 8.0), 0.2)
	for i in 4:
		war.add("truck", tanks + Vector2(i * 9.0 - 14.0, 32.0), 1.7)
	_site("Tank park", tanks)
	var secret := war.flat_place(war._town("Tarn"), 1900.0, 60.0)
	war.add("depot", secret, 1.0)
	war.add("depot", secret + Vector2(42, 10), 1.0)
	war.add("sam", secret + Vector2(-60, 30))
	_site("Secret base", secret)
	for i in 1 + level:
		war.add("sam", [station, fuel, tanks][i] + Vector2(-170, 90))
		war.add("aa", [tanks, station, fuel][i] + Vector2(140, -110))


func start_escape(level: int) -> void:
	clear()
	on = true
	spying = false
	var war := battle.ground
	war.clear()
	war.skill = GroundWar.SKILL[level]
	war.low_safe = 220.0
	var station := war.flat_place(Vector2(6500, 500), 2600.0, 40.0)
	war.add("radar", station, 0.8)
	for at: Vector2 in [Vector2(5000, -4500), Vector2(-500, -3500), Vector2(3700, -7000), Vector2(1500, -1500), Vector2(8500, -5500)].slice(0, 3 + level):
		war.add("sam", war.flat_place(at, 900.0, 25.0))
	for at: Vector2 in [Vector2(2500, -4000), Vector2(6500, -6500)].slice(0, 1 + mini(level, 1)):
		war.add("aa", war.flat_place(at, 700.0, 25.0))


func _site(called: String, at: Vector2) -> void:
	var s := Site.new()
	s.name = called
	s.pos = Vector3(at.x, maxf(battle.island.land_height(at.x, at.y), 0.0) + 4.0, at.y)
	sites.append(s)


func left() -> int:
	var n := 0
	for s in sites:
		n += int(s.taken < 1.0)
	return n


func going_home() -> bool:
	return on and left() == 0


## Metres still to fly, over the ground.
func home_gap() -> float:
	var p := battle.player.fm.pos
	return maxf(Vector2(p.x - Island.RUNWAY.x, p.z - Island.RUNWAY.z).length() - HOME, 0.0)


## A fighter's camera looks ahead and down. A spy plane's looks straight down from very far up.
func in_picture(jet: Jet, s: Site) -> bool:
	var to := s.pos - jet.fm.pos
	var reach: float = jet.kind.get("camera", 0.0)
	var down := Vector3.DOWN.angle_to(to)
	if reach > 0.0 and to.length() < reach and down < deg_to_rad(32.0):
		return battle.clear_view(jet.fm.pos, s.pos + Vector3.UP * 8.0)
	if to.length() > NEAR:
		return false
	if (-jet.fm.basis.z).angle_to(to) > deg_to_rad(40.0) and (-jet.fm.basis.y).angle_to(to) > deg_to_rad(50.0):
		return false
	return battle.clear_view(jet.fm.pos, s.pos + Vector3.UP * 8.0)


func step(dt: float) -> void:
	if not on or battle.result != "":
		return
	flash = maxf(flash - dt * 3.0, 0.0)
	var me := battle.player
	if me.damage.dead or me.fm.crashed:
		looking_at = null
		return
	_see -= dt
	if _see <= 0.0:
		_see = 0.1
		looking_at = null
		var near := INF
		for s in sites:
			var gap := s.pos.distance_to(me.fm.pos)
			if s.taken < 1.0 and gap < near and in_picture(me, s):
				near = gap
				looking_at = s
	if looking_at:
		looking_at.taken = minf(looking_at.taken + dt / HOLD, 1.0)
		if looking_at.taken >= 1.0:
			_taken(looking_at)
			looking_at = null
	if going_home() and home_gap() <= 0.0:
		if spying:
			battle._finish("MISSION COMPLETE", "The pictures are safe. Good flying")
		else:
			battle._finish("YOU ESCAPED", "You made it home. Land if you like")


func _taken(s: Site) -> void:
	flash = 1.0
	battle.player.audio.shot("click", 1.0)
	if left() > 0:
		battle.message.emit("Picture taken: %s.  %d to go" % [s.name, left()])
		battle.news.emit("picture")
	else:
		battle.message.emit("All pictures taken. They have seen you: fly home!")
		battle.news.emit("pictures_done")
		battle.add_hunters()
