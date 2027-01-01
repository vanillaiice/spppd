# SPPPD cars

24 low-poly cars as `.glb` (glTF 2.0), from the game SPPPD (https://spppd.xyz).

- `car.glb` is the full model. `car-low.glb` is a lighter copy, for phones or far away.
  The lightest cars have no copy.
- Metres. Up is +Y, the nose is +Z, and the wheels stand on y = 0.
- Parts: `body`, `wheel_front_left`, `wheel_front_right`, `wheel_rear_left`, `wheel_rear_right`, and what the car has
  of doors, `bonnet`, `boot` or `tailgate`, bumpers, `wing`, mirrors, exhausts and lamps. There are no animations.
- Each wheel's origin is its hub: turn it about X to roll it. A door's, bonnet's or boot's is its hinge.
- Lamps are named for what they do: `headlight`, `tail_light`, `turn_front`, `turn_rear`, `reverse`, `brake_light`, `fog`,
  `marker`, with `_left` or `_right`. `popup_left` and `popup_right` carry their headlight: turn them about X by minus
  the `opens` in their extras, in degrees.
- `exhaust_tip_...` is an empty at the end of each tailpipe. Its +Z is the way the fire goes; `radius` is in its extras.
- To repaint a car, change the material called `paint`. There are no textures.
- No interiors: the glass is a solid dark surface.

## Licence

CC0 1.0, no conditions: https://creativecommons.org/publicdomain/zero/1.0/

Use them for anything, also commercially, changed or not. You don't have to give credit, but it's welcome:

> Cars from SPPPD by vanillaiice (https://spppd.xyz)

They were made with AI: Claude, by Anthropic, wrote the Blender scripts that build them, directed by vanillaiice.
