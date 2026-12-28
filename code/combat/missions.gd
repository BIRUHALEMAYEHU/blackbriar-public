class_name Missions
extends RefCounted
## The missions for playing alone. Those with a story line follow each other by themselves, in this order.
## foot: you are a soldier. time is World.TIMES: 0 morning, 1 midday, 2 dusk. story: said before it, when it follows another.
## jet: the one you are given when it follows another. needs: guns or moves, which not every jet has.

const LIST := [
	{"id": "school", "name": "Flying school: air show moves", "time": 1, "needs": "moves", "story": "Your first day at Blackbriar. Show Lantern what you can do.",
		"about": "Learn the moves that throw off missiles, and fly under two bridges.",
		"brief": ["Hold Space and press A, D, S or W for an air show move.", "S is different for each jet: cobra, backflip or half loop.", "At the right moment a move throws off a missile."]},
	{"id": "scramble", "name": "Scramble: defend the base", "needs": "guns", "time": 0, "story": "No time to celebrate. Bombers are on their way to this base.",
		"about": "Bombers are on their way. Take off and stop them.",
		"brief": ["Bombers are 24 km out and heading for this runway.", "Take off now: hold Shift, then climb to 2600 m.", "If two of them drop their bombs, the base is lost.", "Do not sit behind a bomber. It has a tail gun."]},
	{"id": "battle", "name": "Air battle: 3 against 3", "needs": "guns", "time": 1, "story": "The bombers were only the start. Now they want the whole sky.",
		"about": "Two wingmen fly with you. Each side has 8 jets.",
		"brief": ["Enemy fighters are coming in from the east.", "Falcon and Magpie fly with you.", "Shoot down all 8 enemy jets."]},
	{"id": "canyon", "name": "Canyon chase", "time": 0, "needs": "guns", "story": "The ones who got away hide in the canyon. Go in after them.",
		"about": "Hunt three jets through a 29 km canyon. Then others hunt you.",
		"brief": ["Three enemy jets flee through the canyon. Stop them.", "Stay low between the walls: missile launchers wait above.", "Mind the bridges, and what comes up behind you."]},
	{"id": "foot_down", "foot": true, "name": "On foot: shot down", "time": 2, "story": "On the way home a missile finds you. You are alone behind their lines.",
		"about": "You come down by parachute among the enemy. Stay alive until the helicopter comes.",
		"brief": ["You are alone behind enemy lines.", "Find something to hide behind, and hold out.", "When the helicopter comes, run to the green smoke."]},
	{"id": "foot_hill", "foot": true, "name": "On foot: take the radar post", "time": 0, "story": "Their radar saw you coming. This time, soldiers will take it out.",
		"about": "You are a soldier. Fight up to the enemy radar with four squadmates and blow it up.",
		"brief": ["Rook, Finch, Heron and Wren fight beside you.", "Move from cover to cover. When hurt, hide until you feel better.", "Clear the enemy, then blow up the radar."]},
	{"id": "strike", "name": "Ground attack", "time": 1, "story": "Their radar is dark. Hit them before they can repair it.",
		"about": "Destroy a depot, a radar station and a convoy.",
		"brief": ["Destroy the marked targets: depot, radar and convoy.", "1, 2 and 3 choose air missiles, guided missiles or bombs.", "Weave when guns fire. Drop flares for missiles."]},
	{"id": "foot_town", "foot": true, "name": "On foot: hold the crossroads", "time": 1, "story": "They answer on the ground. Everything depends on one crossroads.",
		"about": "Stop wave after wave in the streets of a town. A tank comes last.",
		"brief": ["The enemy wants this crossroads. Do not let them stand on it.", "They come down the street and through the gardens.", "3 takes the rocket launcher, for the tank."]},
	{"id": "spy", "name": "Surveillance: photograph the enemy", "jet": "sr71", "time": 0, "story": "What are they planning? Take the Blackbird and find out.",
		"about": "Take pictures of four secret places and bring them home. Try the SR-71 or a stealth jet.",
		"brief": ["Photograph the four marked places. Do not shoot.", "Fly close and point the nose at each one until the ring fills.", "The SR-71 takes pictures from very high, straight down.", "Then fly home. They will come after you."]},
	{"id": "escort", "name": "Escort: protect our bombers", "needs": "guns", "time": 1, "story": "The pictures show a huge depot at Kessen. Take our bombers there.",
		"about": "Keep three bombers alive until they reach the target.",
		"brief": ["Three of our bombers will hit the depot at Kessen.", "Enemy fighters will go for the bombers, not for you.", "Get at least one bomber to the target."]},
	{"id": "foot_rescue", "foot": true, "name": "On foot: rescue the pilot", "time": 2, "story": "Magpie did not come home from Kessen. Bring Magpie back.",
		"about": "Sneak into an enemy camp at dusk and bring Magpie home by helicopter.",
		"brief": ["Magpie was shot down and is held in a hut behind the camp.", "Your rifle is silenced. Stay crouched and out of sight.", "If they see you, fight. Then run for the helicopter."]},
	{"id": "lowlevel", "name": "Under the radar", "time": 2, "story": "Magpie saw a second radar station. Go in low, at dusk.",
		"about": "Sneak in low at dusk and blind the enemy.",
		"brief": ["Missile launchers guard the whole valley.", "Stay below 220 m over the ground and they cannot see you.", "Destroy the radar station and every launcher goes blind.", "Then finish the depot."]},
	{"id": "tanks", "name": "Stop the tanks", "jet": "a10", "time": 1, "story": "They have no radar left. Now they send their tanks.",
		"about": "A tank column is driving on Blackbriar. The A-10 is made for this.",
		"brief": ["Enemy tanks are on the road to Blackbriar town.", "Destroy them all before the first one gets there.", "Guns drive with the column. Come in from the side."]},
	{"id": "escape", "name": "Escape from enemy land", "time": 2, "story": "One more flight, deep in enemy land. This time nobody can come for you.",
		"about": "You are deep inside enemy land, low on fuel. Get home alive.",
		"brief": ["You are deep inside enemy land, and they know it.", "Fly home: follow the green marker to the runway.", "Stay below 220 m to hide from missile launchers.", "You have one jet and little fuel. Do not stop to fight."]},
	{"id": "operation", "name": "The longest day", "time": 0, "needs": "guns", "story": "We know where their headquarters is. One long day can end this war.",
		"about": "One long mission: take off, clear the sky, sneak through the canyon, strike, and get home.",
		"brief": ["Seven jobs, one after another, without a break.", "Your guns and missiles are filled up after each job.", "Shot down? You go on from the job you were at."]},
	{"id": "wolf", "name": "Blackbriar: the last battle", "time": 2, "needs": "guns", "story": "Only one of them is left who matters. Grey Wolf is coming.",
		"about": "They come with everything they have, and with Grey Wolf, their best pilot.",
		"brief": ["Two waves are on their way to Blackbriar town.", "Falcon and Magpie fly with you.", "Grey Wolf knows every trick. Use yours."]},
	{"id": "duel", "name": "Dogfight: 1 against 1", "needs": "guns", "time": 1, "about": "One enemy, no help.", "brief": []},
	{"id": "free", "name": "Free flight", "time": 1, "about": "No enemies. Take off, explore and land.", "brief": []},
]


static func find(id: String) -> Dictionary:
	for m: Dictionary in LIST:
		if m.id == id:
			return m
	return LIST[-1]


## The one after this, or empty when it was the last, or not part of the story.
static func after(id: String) -> Dictionary:
	var i := LIST.find(find(id))
	return LIST[i + 1] if find(id).has("story") and LIST[i + 1].has("story") else {}


static func number(id: String) -> int:
	return LIST.find(find(id)) + 1


static func story_length() -> int:
	return LIST.filter(func(m: Dictionary) -> bool: return m.has("story")).size()


## The jet to fly it with: your own, unless it cannot do the job.
static func jet_for(m: Dictionary, own: String, following: bool) -> String:
	if following and m.has("jet"):
		return m.jet
	var kind := JetKind.find(own)
	if m.get("needs", "") == "guns" and kind.missiles == 0 and (following or m.id in ["canyon", "operation", "wolf"]) or m.get("needs", "") == "moves" and kind.get("back", "") == "":
		return "f16"
	return own
