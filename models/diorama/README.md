# SPPPD Diorama

Drive 24 low-poly cars around a little grass platform and switch between them at any time.
A showcase, not a game. Made with Godot 4.7 (GDScript, Forward+).

## Run it

From the top of the repository:

```sh
bin/blender-export   # once, and after changing a model: makes the .glb files (needs Blender)
bin/diorama
```

`models/` here is a link to `dist/models/`, where the export puts them.

## Controls

| | Keyboard | Gamepad |
|---|---|---|
| Gas | W / Up | Right trigger |
| Brake, reverse | S / Down | Left trigger |
| Steer | A, D / Left, Right | Left stick |
| Handbrake | Space | A |
| Burnout | Gas + brake, standing still | Both triggers |
| Previous / next car | Q / E | LB / RB |
| Next paint colour | C | X |
| Lights, and pop-ups | L | D-pad up |
| Open and shut doors, bonnet and boot | O | D-pad down |
| Showroom, and back | Tab | Y |
| Look around in the showroom | Mouse, wheel to zoom | Right stick |
| Back to the start, cones too | R | B |
| Hide / show the key list | H | Back |
| Quit | Esc | |

The keys go by position, so on an AZERTY keyboard WASD is ZQSD.

## Files

- `main.tscn`: light, sky, car, camera and the text on screen
- `main.gd`: input, switching cars, paint, showroom
- `car.gd`: handling, wheels, body lean, lamps, doors and exhaust flames; the numbers to tune are at the top
- `chase_camera.gd`: chase and showroom camera
- `world.gd`: the platform, the road, and where the props and plants go
- `models/`: a link to the exported models. A new car in `models/cars/` shows up by itself.

## What the cars can do

Every car is in parts, and `car.gd` finds them by name:

- Lamps light up by themselves: brake lamps, reversing lamps, and turn signals when you steer at low speed.
- Pop-up headlights rise on their hinges with the lights.
- Doors, bonnets and boots turn on theirs. They shut when you drive off. The two single-seaters have none.
- Let go of the gas at speed and flames come out of the tailpipes. The two electric cars have none.

## What is and isn't SPPPD

Every car, prop and plant is an SPPPD model. The grass platform, road, pond, sky and tyre smoke
are simple stand-ins made for this demo, and not part of the asset packs.

## Licence and credit

The code is [BSD 3-Clause](../LICENSE-BSD-3-Clause.txt) and the models are [CC0](../LICENSE-CC0-1.0.txt),
free of any conditions. Cars, containers, loungers and buoys are recoloured while running.
