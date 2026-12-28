<div align="center">

<img src="icon.png" width="96" alt="Blackbriar icon">

# Blackbriar

**Fly the mission. Get shot down. Fight your way home.**

A war game with fighter jets and soldiers, by **Biruh Alemayehu**.<br>
A 16-mission story to play alone, or matches for up to 8 friends over the internet.

<a href="https://github.com/BIRUHALEMAYEHU/blackbriar-public/releases/latest/download/Blackbriar-Setup.exe"><img src="pictures/install.svg" width="280" alt="Install now, free for Windows"></a>

<img src="pictures/gameplay.gif" width="800" alt="Chasing enemy jets through a canyon and doing a barrel roll">

</div>

## The game

I wanted a game that feels real to fly but doesn't need a manual, and that runs on an ordinary laptop. You can take off with one key. But the air gets thin when you climb, hard turns cost you speed, and a missile only misses if you roll at the right moment.

What I like most is what happens when things go wrong. In most flying games, getting shot down is the end. Here you come down by parachute behind enemy lines, pick up a rifle, and hold out until the helicopter reaches you. Then you get another jet and carry on.

- **Eleven jets**, from the slow and tough A-10 to the MiG-31 and the SR-71
- **A supersonic boost** that takes most of them past 2,000 km/h, even near the ground, until the engine gets too hot
- **A story that keeps going:** win a mission and the next one begins, in the air or on foot
- **A 29 km canyon** to chase enemies through, with bridges to fly under
- **Air show moves** that shake off missiles: barrel rolls, a cobra, a backflip
- **Matches with friends:** free-for-all, teams, or attacking a target together
- **A 40 km island** with towns, a city, farms, forests and moving seas

| | |
|:---:|:---:|
| <img src="pictures/chase_90.jpg" alt="Canyon chase"><br>Hunting through the canyon | <img src="pictures/foot_town_fight.jpg" alt="Soldier in a town"><br>Holding a crossroads on foot |
| <img src="pictures/landing_canopy.jpg" alt="Parachute"><br>Shot down, and still in the fight | <img src="pictures/near_city.jpg" alt="City"><br>One of the places worth defending |
| <img src="pictures/jet_f22_front.jpg" alt="F-22"><br>The F-22 | <img src="pictures/dusk.jpg" alt="Dusk over the sea"><br>Going home at dusk |

## Built with

| Part | Technology |
|---|---|
| Game | Godot 4.8 and GDScript, about 17,000 lines |
| Graphics | About 2,000 lines of GLSL-style shaders: land, sea, clouds, smoke, paint |
| Playing over the internet | WebRTC, with a small JavaScript service on Cloudflare Workers and Durable Objects |
| Playing on the same Wi-Fi | ENet over UDP, with automatic discovery |
| Voices | Python and Kokoro, a text-to-speech model |
| Tests | About 4,000 lines, including robots that play the game |
| Installer | Inno Setup |

There are no downloaded 3D models. The jets, soldiers, buildings and island are all built by code. So are the engine and weapon sounds.

## How multiplayer works

### Meeting

The host gets a short code, such as `HAWK-4827`, and sends it to a friend. The hard part is that two home PCs normally can't reach each other, because their routers block strangers. So a small online service introduces them:

```mermaid
sequenceDiagram
    participant H as Host
    participant R as Room service
    participant F as Friend
    H->>R: Open a room
    R-->>H: Your code is HAWK-4827
    Note over H,F: The host sends the code to a friend
    F->>R: Join HAWK-4827
    H->>R: How to reach me
    R->>F: How to reach the host
    F->>R: How to reach me
    R->>H: How to reach the friend
    H->>F: Direct connection, the game starts
```

Once they are connected, the game's data goes straight between the PCs and not through the service. That keeps delay low, and costs almost nothing to run. On the same Wi-Fi none of this is needed: the game asks the network who is hosting and shows a list.

### Flying together

A jet at 900 km/h moves 250 metres every second. If a PC simply drew other jets where the last message said they were, everyone would stutter and be in the wrong place. So:

- **Small messages, sent often.** Each jet is packed into 64 bytes and sent 30 times a second. A lost one isn't sent again, because a newer one is already on its way.
- **Guessing ahead.** Between messages, each PC works out where the jet must be now, from its speed, turn and G-force. This is called *dead reckoning*.
- **Hiding mistakes.** When a guess was a little wrong, the difference fades out over a fraction of a second instead of making the jet jump.
- **Clocks.** Each PC estimates how far its clock is from the sender's, so a late message still counts from the right moment.

### Who decides what

| Decision | Who makes it | Why |
|---|---|---|
| Where a jet is | The PC that flies it | Your own controls never feel slow |
| Whether a shot hits | The PC that fired | If you aimed well, it counts |
| What the hit breaks | The PC that was hit | One place keeps the truth about each jet |
| Score, teams, computer pilots, ground targets | The host | Everyone sees the same match |

The price of this is trust: it is made for friends, and wouldn't stop a determined cheater. For a public ranking I would move those decisions to a server.

If someone's connection drops, the game keeps their place and score for 90 seconds, and their PC keeps trying to get back in by itself.

**Known limit:** a few strict networks block every direct connection. The service can use a relay for those, but it isn't switched on yet because it costs money.

## Engineering notes

**The physics know nothing about the graphics.** The flight model is a plain class: forces in, movement out, 120 fixed steps a second. That means the game flies the same at 20 or 200 pictures a second, and tests can fly for minutes in a few seconds without opening a window.

**Computer pilots don't cheat at flying.** They use the same stick, throttle and trigger as you, on the same flight model. An easy opponent reacts later, turns more gently and aims worse. It doesn't get a weaker jet.

```mermaid
flowchart LR
    K[Keyboard, mouse, gamepad] --> C[Stick, throttle, trigger]
    B[Computer pilot] --> C
    C --> F[Flight model<br>120 steps a second]
    D[Damage] --> F
    F --> V[Picture and sound]
    F --> N[Network, 30 times a second]
```

**Work is done ahead of time.** The island, mountain shadows, sea waves and clouds are calculated once by tools and saved. Smoke is written once and then ages on the graphics card. That is a big part of how it reaches about 30 frames a second on an Intel HD 620, a 2016 laptop chip with no gaming power. Busy fights are slower.

**Missions are data.** A long mission is a list of small jobs such as *climb*, *chase*, *destroy* and *go home*. A new mission is mostly a new list, not new code.

**Robots test the game.** Automatic tests check top speeds, fly every air show move, send computer pilots down the canyon in both directions, and play missions until they are won. Two copies of the game also connect and fight each other. This finds problems reading code can't. One robot was shot down in the same canyon again and again, which showed me the enemies there were too deadly.

## Reading the code

This repository holds a chosen part of the code. The rest of the game, its island and its sounds are kept private, so this part doesn't run by itself. If you're hiring and want to see more, just ask.

| Start here | What you'll find |
|---|---|
| [flight_model.gd](code/flight/flight_model.gd) | Lift, drag, thrust, stalls and the speed of sound |
| [bot_pilot.gd](code/combat/bot_pilot.gd) | How a computer pilot chases, aims and gets away |
| [missiles.gd](code/combat/missiles.gd) | Heat-seeking missiles, flares and dodging |
| [tasks.gd](code/combat/tasks.gd) | Long missions made from small jobs |
| [net_match.gd](code/net/net_match.gd) | Matches: who decides what, scores, getting back in |
| [remote_jet.gd](code/net/remote_jet.gd) | Guessing ahead and hiding delay |
| [online.gd](code/net/online.gd) | Room codes and WebRTC |
| [fighter.gd](code/foot/fighter.gd) | Soldiers who move from cover to cover |
| [shaders](code/shaders) and [tests](code/tests) | The graphics, and the robots |

## Install

1. Press the button, and open the file when it has downloaded.
2. Windows may say it doesn't know the app, because the file isn't signed. Choose **More info**, then **Run anyway**.
3. Play. Press **H** in the game to see the controls.

<div align="center">

<a href="https://github.com/BIRUHALEMAYEHU/blackbriar-public/releases/latest/download/Blackbriar-Setup.exe"><img src="pictures/install.svg" width="280" alt="Install now, free for Windows"></a>

Windows 10 or 11, 64-bit. Free.

</div>

## About me

I'm Biruh Alemayehu, and I made Blackbriar. If you're hiring, or just want to ask how something works, I'm happy to talk: [github.com/BIRUHALEMAYEHU](https://github.com/BIRUHALEMAYEHU).

<sub>© 2026 Biruh Alemayehu. The game is free to play. The code is here to read, not to reuse: see [LICENSE](LICENSE). Made with Godot Engine (MIT), a WebRTC library and Kokoro voices (Apache 2.0).</sub>
