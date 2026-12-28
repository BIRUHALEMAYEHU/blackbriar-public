# Blackbriar

**A game by Biruh Alemayehu.** A war game with fighter jets and soldiers for Windows, made with Godot 4.8. Fly a 16-mission story, or fight friends over the internet or the same Wi-Fi.

![A chase through the canyon](pictures/chase_90.jpg)

## Play

Download **Blackbriar-Setup.exe** from [Releases](../../releases/latest), open it and press **Install**. It is free and needs Windows 10 or 11.

Windows may say that it does not know the app, because the file is not signed. Choose **More info**, then **Run anyway**.

## What is in it

- Nine jets, from the F-16 to the SR-71, each with its own flight, weapons and top speed
- Missions in the air and on foot that follow each other, and a 29 km canyon to chase through
- Air show moves that shake off missiles. If you are shot down, you land by parachute and fight until the helicopter comes
- Matches for up to 8 people, with room codes, a waiting room and automatic reconnecting
- A 40 km island with towns, a city, forests, sea waves and solid clouds. It runs at about 30 pictures a second on a laptop with Intel HD 620 graphics

| | |
|---|---|
| ![Barrel roll](pictures/school_roll.jpg) | ![Canyon bridge](pictures/canyon_4700.jpg) |
| ![Parachute](pictures/landing_canopy.jpg) | ![On foot in a town](pictures/foot_town_fight.jpg) |
| ![F-22](pictures/jet_f22_front.jpg) | ![The city](pictures/near_city.jpg) |

## Reading the code

This is a chosen part of the code, for reading. The rest of the game, its island, sounds and voices are kept private, so this part does not run by itself.

| Start here | What it does |
|---|---|
| [code/flight/flight_model.gd](code/flight/flight_model.gd) | How a jet flies: lift, drag, thrust, stalls and the speed of sound |
| [code/flight/stunt.gd](code/flight/stunt.gd) | Barrel rolls, cobras and loops |
| [code/combat/bot_pilot.gd](code/combat/bot_pilot.gd) | How computer pilots chase, aim and get away |
| [code/combat/missiles.gd](code/combat/missiles.gd) | Heat-seeking missiles, flares, and dodging |
| [code/combat/tasks.gd](code/combat/tasks.gd) | Long missions made of small jobs |
| [code/net/net_match.gd](code/net/net_match.gd) | Matches between PCs: who decides what, and hiding delay |
| [code/foot/fighter.gd](code/foot/fighter.gd) | Soldiers who run from cover to cover, lean out and shoot |
| [code/shaders](code/shaders) | Terrain, sea, clouds and smoke |
| [code/tests](code/tests) | Physics checks, robots that play whole missions, and two copies of the game fighting each other |

Recruiters who want to see everything are welcome to ask for access to the full project.

## Rights

You may read this code, but not copy or reuse it. See [LICENSE](LICENSE). The game uses Godot Engine (MIT), a WebRTC library and voices made with Kokoro (Apache 2.0).
