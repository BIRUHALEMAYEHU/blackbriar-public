class_name Damage
extends RefCounted
## What is broken on one jet, and how that changes the way it flies.

const ENGINE := "engine"
const WING_L := "left wing"
const WING_R := "right wing"
const FUEL := "fuel tank"
const COCKPIT := "cockpit"
const PARTS := [ENGINE, WING_L, WING_R, FUEL, COCKPIT]

var health := {}
var fire_time := 0.0           # seconds the jet has been burning
var on_fire := false
var dead := false
var cause := ""


func _init() -> void:
	repair()


func repair() -> void:
	for p in PARTS:
		health[p] = 1.0
	on_fire = false
	fire_time = 0.0
	dead = false
	cause = ""


## Which part a hit at this spot (in the jet's own space) lands on.
static func part_at(p: Vector3) -> String:
	if p.x < -1.15 and p.z < 3.6:
		return WING_L
	if p.x > 1.15 and p.z < 3.6:
		return WING_R
	if p.z > 2.2:
		return ENGINE
	return COCKPIT if p.z < -3.0 else FUEL


func hit(part: String, amount: float) -> void:
	if dead:
		return
	if part == ENGINE and health[ENGINE] <= 0.0:
		part = FUEL                  # nothing left there to stop the rounds
	var before: float = health[part]
	health[part] = maxf(before - amount, 0.0)
	var now: float = health[part]
	if (part == ENGINE and now < 0.45) or (part == FUEL and now < 0.30):
		on_fire = true
	if now > 0.0 or before <= 0.0:
		return
	match part:
		COCKPIT:
			_die("Cockpit destroyed")
		WING_L, WING_R:
			_die("Lost a wing")
		FUEL:
			_die("Fuel tank exploded")


## A missile warhead. miss is how far away it went off, in metres.
## tough below 1 is a stronger aircraft.
func blast(miss: float, tough := 1.0) -> void:
	var power := clampf(1.25 - miss / 9.0, 0.15, 1.2) * tough
	var order := PARTS.duplicate()
	order.shuffle()
	for i in 3:
		hit(order[i], power * [1.0, 0.7, 0.4][i])


func _die(why: String) -> void:
	dead = true
	cause = why


func wing_gone(side: int) -> bool:
	return health[WING_L if side < 0 else WING_R] <= 0.0


## Smoke amount, 0..1.
func smoke() -> float:
	return clampf(1.0 - minf(health[ENGINE], health[FUEL]), 0.0, 1.0)


func step(fm: FlightModel, dt: float) -> void:
	if on_fire:
		fire_time += dt
		# flying fast can blow a small fire out
		if fire_time > 6.0 and health[ENGINE] > 0.0 and health[FUEL] > 0.3 and fm.indicated_speed() > 240.0:
			on_fire = false
			health[ENGINE] = minf(health[ENGINE], 0.4)
		elif fire_time > 16.0:
			_die("Burned up")
	fm.thrust_factor = 0.0 if health[ENGINE] <= 0.0 else lerpf(0.35, 1.0, health[ENGINE])
	fm.fuel_leak = (1.0 - health[FUEL]) * 14.0
	fm.lift_factor = 1.0 - 0.22 * (2.0 - health[WING_L] - health[WING_R])
	fm.roll_pull = (health[WING_R] - health[WING_L]) * -0.5
	fm.extra_drag = 0.02 * (2.0 - health[WING_L] - health[WING_R])
	fm.control_factor = lerpf(0.5, 1.0, health[COCKPIT])
	if dead:
		fm.control_factor = 0.0
		fm.thrust_factor = 0.0
		fm.roll_pull = -1.6 if wing_gone(-1) else (1.6 if wing_gone(1) else 0.5)
		fm.lift_factor = 0.35
