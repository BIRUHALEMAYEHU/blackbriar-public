class_name FootDown
extends FootMission
## Shot down behind enemy lines: hang under the parachute, land, and stay alive until the helicopter comes.

const HANG := 80.0                     # metres above the ground where it begins
const WAIT := [80.0, 95.0, 110.0]      # seconds until the helicopter is called in
const COMING := 15.0
var _pad := Vector3.ZERO
var _wave := 0.0
var _sides := 0
var _gunner := Fighter.new()
var _shot := 0.0
var _wreck: JetModel
var _burn := 0.0
var _smoke := 0.0


func build() -> void:
	var near := _dry(war.down_at)
	open_ground(near, 2500.0, 48, 150)
	var a := war.arena
	for p: Array in [[-9, 8, 2], [11, 10, 0], [-24, 14, 2], [26, 16, 1], [2, 22, 2], [-15, 28, 1], [17, 30, 2], [-34, 34, 2], [36, 36, 0], [-4, 40, 0], [9, 46, 2], [-20, 50, 2], [25, 54, 2],
			[-8, 62, 2], [6, 68, 1], [-30, 70, 0], [34, 74, 2], [16, 80, 0], [-14, 84, 2], [2, 92, 2], [-36, 98, 2], [27, 100, 1], [-6, 108, 0], [12, 116, 2]]:
		scrap(p[0], p[1], p[2])
	a.hut(-27, 58, 0.5)
	a.sandbags(6, 34, 0.3)
	a.sandbags(-10, 52, -0.2)
	_pad = a.spot(12, 60)                   # kept free for the helicopter
	_wreck = JetModel.new(war.island.noise_texture, war.battle.player.kind_id)
	_wreck.place_wreck(a.spot(-14, 74), a.turn + 0.7)
	a.add_child(_wreck)
	a.solid(Transform3D(Basis(Vector3.UP, a.turn + 0.7), a.spot(-14, 74)), Vector3(2.4, 2.6, 11.0), 1, true)
	war.strikes = 1
	_gunner.war = war
	_gunner.team = 1
	_gunner.called = "Door gunner"


## The wind carries you to land.
func _dry(p: Vector2) -> Vector2:
	var island := war.island
	for ring in 40:
		for k in 16:
			var q := p + Vector2.from_angle(TAU * k / 16.0) * ring * 500.0
			if absf(q.x) < 19000.0 and absf(q.y) < 19000.0 and island.land_height(q.x, q.y) > 12.0:
				return q
	return Vector2(4000, -6500)


func begin(again: bool) -> void:
	var a := war.arena
	start_way = a.turn
	if stage == 0:
		title = "You are coming down"
		note = "W A S D steer the parachute"
		marks = []
		start = war.place(0, 12) + Vector3.UP * HANG
		war.player.hanging = true
		for i in 3 + war.level:
			var f := war.enemy(war.place(randf_range(-36, 36), randf_range(120, 150)), a.spot(randf_range(-10, 10), 34), 14.0, true)
			f.wait = randf_range(4.0, 9.0)
		war.radio.emit("Falcon", "I see your parachute! Stay alive down there. Help is two minutes out!")
	elif stage == 1:
		title = "Hold out until the helicopter comes"
		marks = []
		_wave = 16.0
		if again:
			start = war.place(0, 14)
			war.copter.leave()
			_send(3 + war.level)
	else:
		title = "Get to the green smoke"
		marks = [{"pos": _pad, "text": "Helicopter"}]
		if again:
			start = war.place(0, 14)
		war.copter.come(_pad)
		_send(2 + war.level)
		war.radio.emit("Owl", "This is Owl. Fifteen seconds out. Get to the green smoke!")


func _send(count: int) -> void:
	_sides += 1
	var side := -1.0 if _sides % 2 else 1.0
	for i in count:
		var from := war.place(side * randf_range(30, 44), randf_range(70, 150)) if _sides % 3 else war.place(randf_range(-30, 30), randf_range(140, 168))
		var f := war.enemy(from, war.player.pos, 13.0, true)
		f.wait = randf_range(0.0, 4.0)


func lead(dt: float) -> void:
	_burn -= dt
	_smoke -= dt
	if _burn < 0.0:
		_burn = 0.10
		var at := _wreck.global_position + Vector3(randf_range(-1, 1), 1.4, randf_range(-1, 1))
		war.battle.effects.puff(at, Color(2.8, 1.3, 0.35, 0.9), 0.5, 0.8, 2.2)
		if _smoke < 0.0:
			_smoke = 0.3
			war.battle.effects.puff(at + Vector3.UP * 1.5, Color(0.12, 0.115, 0.11, 0.45), 9.0, 2.0, 17.0)
		if stage == 2:
			war.battle.effects.puff(_pad + Vector3(randf_range(-0.5, 0.5), 0.3, randf_range(-0.5, 0.5)), Color(0.10, 0.62, 0.18, 0.40), 5.0, 0.6, 8.0)
	if war.copter.coming and war.copter.time > 8.5:
		_cover_you(dt)


## Somebody in the helicopter's door keeps their heads down.
func _cover_you(dt: float) -> void:
	_shot -= dt
	if _shot > 0.0:
		return
	_shot = 0.13 if randf() < 0.85 else 0.9
	var from := war.copter.position + Vector3.UP * 1.9
	_gunner.pos = from - Vector3.UP * 1.6
	var foe := war.nearest_of(2, from)
	if foe == null or foe.pos.distance_to(from) > 95.0:
		return
	var way := (foe.chest() - from).normalized()
	from += way * 3.4
	way = (way + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.022).normalized()
	war.shoot(_gunner, from, way, 26.0, from)
	war.sound("rifle", from, 3.0, 0.75)
	war.muzzle_flash(from)


func run(dt: float) -> void:
	var player := war.player
	for f in war.fighters:
		if f.team == 2:
			f.goal = player.pos
	if stage == 0:
		if not player.hanging:
			next("You are down. They are coming!")
	elif stage == 1:
		var left: float = WAIT[war.level] - clock
		note = "Helicopter in %d:%02d" % [maxi(int(left), 0) / 60, maxi(int(left), 0) % 60]
		_wave -= dt
		if _wave < 0.0 and war.enemies() < 9 + war.level * 2:
			_wave = [27.0, 22.0, 18.0][war.level]
			_send(3 + war.level)
			if not told.has("more"):
				told.more = true
				war.radio.emit("Falcon", "More of them, coming out of the trees!")
		if left <= 0.0:
			next("The helicopter is coming in")
	elif war.copter.time < COMING:
		note = "Helicopter in %d" % ceili(COMING - war.copter.time)
	else:
		note = "Get in!"
		if player.pos.distance_to(_pad) < 6.5:
			war.finish(true, "Owl has you. You are safe.")
