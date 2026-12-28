class_name BomberRaid
extends RefCounted
## Bombers crossing the island: theirs against our base, or ours against their depot.

const BOMBS := 12
const TAIL_GUN := 950.0                # metres
const BASE_CAN_TAKE := 2               # bomb loads that finish the base
var battle: Battle
var bombers: Array[Jet] = []
var ours := false
var goal := Vector3.ZERO
var arrived := 0                       # how many dropped their bombs
var _loads := {}                       # bomber -> bombs left
var _wait := {}
var _look := 0.0
var _guns := {}                        # bomber -> seconds in its burst cycle
var _end_wait := -1.0


func _init(p_battle: Battle) -> void:
	battle = p_battle


func clear() -> void:
	bombers.clear()
	_loads.clear()
	_wait.clear()
	_guns.clear()
	arrived = 0
	_end_wait = -1.0


func start(friendly: bool, count: int, from: Vector3, to: Vector3) -> void:
	clear()
	ours = friendly
	goal = to
	var way := Vector3(to.x - from.x, 0, to.z - from.z).normalized()
	for i in count:
		var pilot := BomberPilot.new()
		pilot.goal = to
		pilot.home = from - way * 30000.0
		pilot.row = (i - (count - 1) * 0.5) * 220.0
		var jet := Jet.new()
		jet.brain = pilot
		jet.team = 1 if friendly else 2
		jet.pilot_name = "Bomber %d" % (i + 1)
		jet.build(battle.island, not friendly, "bomber")
		jet.load_lightly()
		battle.add_jet(jet)
		var spot := from + way.cross(Vector3.UP) * pilot.row - way * absf(pilot.row) * 0.8
		spot.y = BomberPilot.HEIGHT
		jet.fm.spawn(spot, atan2(-way.x, -way.z), BomberPilot.SPEED)
		jet.fm.throttle = 0.6
		jet.fm.power = 0.6
		jet.reset()
		jet.active = true
		bombers.append(jet)
		_loads[jet] = BOMBS
		_wait[jet] = 0.0
		_guns[jet] = randf() * 3.0


func left() -> int:
	var n := 0
	for b in bombers:
		if not b.damage.dead and not b.fm.crashed:
			n += 1
	return n


## Bombers that can still do what they came for.
func coming() -> int:
	var n := 0
	for b in bombers:
		if not b.damage.dead and not b.fm.crashed and not b.brain.released:
			n += 1
	return n


## Seconds until the first one is over its target.
func seconds_left() -> int:
	var least := INF
	for b in bombers:
		if not b.damage.dead and not b.brain.released:
			least = minf(least, Vector2(b.fm.pos.x - goal.x, b.fm.pos.z - goal.z).length() / maxf(b.fm.speed, 50.0))
	return 0 if least == INF else maxi(int(least) - 22, 0)       # the bombs leave about 22 s early


func step(dt: float) -> void:
	_look -= dt
	var look := _look <= 0.0
	if look:
		_look = 0.25
	for b in bombers:
		if b.damage.dead or b.fm.crashed:
			continue
		_tail_gun(b, dt)
		if not b.brain.released and look and _over_target(b):
			b.brain.released = true
			arrived += 1
			battle.message.emit("%s: bombs away!" % b.pilot_name if ours else "Bombs are falling on the base!")
			battle.news.emit("away" if ours else "bombs_base")
		if b.brain.released and _loads[b] > 0:
			_wait[b] -= dt
			if _wait[b] <= 0.0:
				_wait[b] = 0.14
				_loads[b] -= 1
				battle.ground.drop(b, b.fm.pos - b.fm.basis.y * 2.0 + b.fm.basis.x * randf_range(-5.0, 5.0))
	_judge(dt)


func _over_target(b: Jet) -> bool:
	if Vector2(b.fm.pos.x - goal.x, b.fm.pos.z - goal.z).length() > 7000.0:
		return false
	var mark := battle.ground.predict(b)
	if mark == Vector3.INF:
		return false
	# let go a little early, so the row of bombs is centred on the target
	var way := Vector3(b.fm.vel.x, 0, b.fm.vel.z).normalized()
	return (goal - mark).dot(way) < 150.0


## The gunner in the tail shoots at whoever sits behind.
func _tail_gun(b: Jet, dt: float) -> void:
	_guns[b] += dt
	var beat := fmod(_guns[b], 3.4)
	if beat > 1.1:
		return
	var from := b.fm.pos + b.fm.basis * Vector3(0, 0.6, 20.9)
	var foe: Jet = null
	var near := TAIL_GUN
	for jet: Jet in battle.missiles.jets:
		if b.is_friend(jet) or not jet.active or jet.damage.dead or jet.fm.crashed:
			continue
		var to := jet.fm.pos - from
		if to.length() < near and b.fm.basis.z.angle_to(to) < deg_to_rad(50.0):
			near = to.length()
			foe = jet
	if foe == null:
		return
	var before := int((beat - dt) / 0.07)
	if int(beat / 0.07) == before:
		return
	var lead := Bullets.lead_point(from, b.fm.vel, foe.fm.pos, foe.fm.vel) - from
	var error: float = [0.026, 0.018, 0.012][clampi(battle.level, 0, 2)]
	var aim := lead.normalized() + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * error
	battle.bullets.fire(b, from, b.fm.vel + aim.normalized() * Bullets.MUZZLE, 0.0)


func _judge(dt: float) -> void:
	if battle.result != "":
		return
	if _end_wait >= 0.0:                 # wait for the bombs to land before saying how it went
		_end_wait -= dt
		if _end_wait < 0.0:
			if ours:
				for t in battle.ground.targets.duplicate():
					battle.ground.hurt(t, 500.0, null)
				battle._finish("MISSION COMPLETE", "The bombers hit the target. Well flown")
			else:
				battle._finish("DEFEAT", "The base was destroyed")
		return
	if ours:
		if arrived > 0 and coming() == 0:
			_end_wait = 25.0
		elif left() == 0:
			battle._finish("DEFEAT", "All our bombers were lost")
	elif arrived >= BASE_CAN_TAKE:
		_end_wait = 25.0
	elif coming() == 0:
		battle._finish("VICTORY", "The base is safe" if arrived == 0 else "The base was hit, but it still stands")
