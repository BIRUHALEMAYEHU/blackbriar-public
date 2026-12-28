class_name Gun
extends RefCounted
## The jet's six-barrel cannon. A real one carries 511 rounds, gone in about five seconds.
## Computer pilots have that; people get more, see PlayerJet.

const FULL := 511
const RATE := 50.0                    # simulated rounds a second, each counts as two
const SPREAD := 0.0028                # radians

var full := FULL                      # what a reload gives
var ammo := FULL
var endless := false                  # firing uses nothing up
var trigger := false
var firing := false
var _wait := 0.0


func reload() -> void:
	ammo = full
	trigger = false
	firing = false
	_wait = 0.0


func step(dt: float, jet: Node3D, bullets: Bullets) -> void:
	firing = trigger and ammo > 0
	if not firing:
		_wait = 0.0
		return
	var fm: FlightModel = jet.fm
	var muzzle: Vector3 = jet.kind.muzzle
	_wait += dt
	while _wait >= 1.0 / RATE and ammo > 0:
		_wait -= 1.0 / RATE
		if not endless:
			ammo = maxi(ammo - 2, 0)
		# barrel is set so rounds cross the nose line 600 m out
		var aim := -fm.basis.z * 600.0 - fm.basis * Vector3(muzzle.x, muzzle.y, 0.0)
		aim = aim.normalized() + fm.basis.x * randfn(0.0, SPREAD * 0.5) + fm.basis.y * randfn(0.0, SPREAD * 0.5)
		bullets.fire(jet, fm.pos + fm.basis * muzzle, fm.vel + aim.normalized() * Bullets.MUZZLE, _wait)
