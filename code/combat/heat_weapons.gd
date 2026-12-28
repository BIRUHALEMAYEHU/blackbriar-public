class_name HeatWeapons
extends RefCounted
## One jet's missiles, flares and seeker lock.

const MISSILES := 4                    # what a computer pilot carries. People get more, see PlayerJet
const FLARES := 30                     # dropped two at a time
const LOCK_SECONDS := 0.9

var max_missiles := MISSILES           # what a reload gives
var max_flares := FLARES
var missiles := MISSILES
var flares := FLARES
var endless := false                   # firing uses nothing up
var _shots := 0
var seeing: Jet                        # what the seeker is looking at
var lock := 0.0                        # 1 is locked
var _missile_wait := 0.0
var _flare_wait := 0.0
var _look_wait := 0.0


func reload() -> void:
	missiles = max_missiles
	flares = max_flares
	seeing = null
	lock = 0.0
	_missile_wait = 0.0
	_flare_wait = 0.0


func locked() -> bool:
	return lock >= 1.0 and seeing != null


func step(dt: float, jet: Jet, sky: Missiles) -> void:
	_missile_wait -= dt
	_flare_wait -= dt
	_look_wait -= dt
	if missiles <= 0 or jet.fm.on_ground:
		seeing = null
		lock = 0.0
		return
	if _look_wait <= 0.0:
		_look_wait = 0.1
		_look(jet, sky)
	lock = clampf(lock + dt / LOCK_SECONDS, 0.0, 1.0) if seeing else 0.0


func _look(jet: Jet, sky: Missiles) -> void:
	var best: Jet = null
	var best_angle := 9.0
	for other: Jet in sky.jets:
		if jet.is_friend(other) or other.damage.dead or not other.active:
			continue
		# once locked, the seeker can follow a target further off the nose
		var cone := 35.0 if other == seeing and lock >= 1.0 else Missiles.LOCK_CONE
		if not sky.can_lock(jet.fm, other.fm, cone):
			continue
		var angle := (-jet.fm.basis.z).angle_to(other.fm.pos - jet.fm.pos)
		if angle < best_angle:
			best = other
			best_angle = angle
	if best != seeing:
		lock = 0.0
	seeing = best


func fire(jet: Jet, sky: Missiles) -> bool:
	if not locked() or _missile_wait > 0.0 or missiles <= 0:
		return false
	_missile_wait = 1.0
	if not endless:
		missiles -= 1
	_shots += 1
	var rails: Array = jet.kind.rails
	sky.launch(jet, seeing, jet.fm.pos + jet.fm.basis * rails[(_shots if endless else missiles) % rails.size()])
	return true


func drop(jet: Jet, sky: Missiles) -> bool:
	if _flare_wait > 0.0 or flares <= 0 or jet.fm.on_ground:
		return false
	_flare_wait = 0.25
	if not endless:
		flares -= 2
	sky.drop_flares(jet)
	return true
