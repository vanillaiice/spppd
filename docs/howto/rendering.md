# How to: rendering and effects

[ARCHITECTURE.md, section 11](../../ARCHITECTURE.md#11-rendering) says how a frame is made.
[ART.md](../../ART.md) says what art has to look like. Car drawings are in [cars](cars.md).

| File | What it's for |
| --- | --- |
| `src/race_manager.lua`, `drawWorld` | The order everything is drawn in |
| `src/render/post.lua` | Light, glow, haze, blur, colour: the last pass |
| `src/render/environment.lua` | Themes, and each time of day |
| `src/render/track_renderer.lua` | Road, ground, fences, trees |
| `src/render/props.lua`, `map_renderer.lua`, `water.lua` | Things beside the road, city maps, waterfronts |
| `src/render/car_view.lua` | A car: body, wheels, smoke, flames, lamps |
| `src/vfx_manager.lua` | Particles |
| `src/skid_manager.lua` | Tyre marks |
| `../models/toys` | Another repository: the models that the pictures in `assets/` come from |

## The order of a frame

1. `drawWorld`: ground, road, skids, ghost, shadows, wrecks, boost air, cars, smoke, flames,
   lamps, then what hangs over the road.
2. `post.drawLights`: at dusk and night, a half-size picture of the light. The scene is
   multiplied by it.
3. `drawGlow`: lamps, flames and sparks again, blurred, added on top. Nothing else glows.
4. `drawHaze`: where hot air bends the picture.
5. `post.present`: puts it all together on the screen.
6. The HUD, straight onto the screen, so it's never dark or blurred.

So where you draw decides how it looks. Draw a lamp in `drawWorld` only, and at night it's a dark
smudge. It belongs in the emissive pass too.

## See what you're doing

    ./bin/hidden-display ./bin/love12 . --visual midnight out.png     # one scene
    make fx                                                            # flames, smoke, sparks by hand
    make shading                                                       # paint, outline, shadow on sliders

Scenes are in `SCENES` in `tests/visual.lua`. When you're working on something, add one for it:

```lua
SCENES.confetti = function()
  race({ track = "mirage", time = "day" })
  require("src.vfx_manager").finish(rm.race().player.body:getPosition())
end
```

**If a scene never ends, it crashed.** LÖVE's error screen is waiting on a display you can't
see. Run `timeout 40 stdbuf -oL ./bin/hidden-display ./bin/love12 . --visual confetti out.png 40`,
and the error is on your terminal.

## A new particle effect

Confetti for the winner.

1. In `src/vfx_manager.lua`, add `"confetti"` to `SYSTEMS`, so it's emptied between races.
2. At the end of `vfx.load`:

   ```lua
   local confetti = newSystem(textures.spark, 200)   -- 200 at once, at most
   confetti:setParticleLifetime(1.2, 2.4)
   confetti:setSizes(0.35, 0.3, 0.25)                -- over its life
   confetti:setSpin(-9, 9)
   confetti:setRotation(0, math.pi * 2)
   confetti:setLinearDamping(1.5, 3)
   confetti:setColors(1, 0.85, 0.2, 1, 1, 0.45, 0.5, 1, 0.4, 0.75, 1, 0)  -- r g b a, over its life
   vfx.confetti = confetti
   ```

3. A function that sets it off:

   ```lua
   function vfx.finish(x, y)
     vfx.confetti:setPosition(x, y)
     vfx.confetti:setSpeed(4 * M, 22 * M)            -- px/s: M is pixels to the metre
     vfx.confetti:setSpread(math.pi * 2)
     vfx.confetti:emit(math.floor(120 * vfx.density))
   end
   ```

   `vfx.density` is halved on LOW effects. For something thrown off a moving car, `aim` sets
   the direction and speed from the car's.
4. In `vfx.update`: `vfx.confetti:update(dt)`. Forget it and nothing shows, with no error: the
   particles are born and never move.
5. In `vfx.draw`: `love.graphics.draw(vfx.confetti)`. Something that burns goes in
   `drawEmissive` instead, so it glows.
6. Call it from `updateFinish` in `src/race_manager.lua`, by the finish sound:
   `if car.place == 1 then vfx.finish(car.body:getPosition()) end`.

Every particle has the same colours over its life. For paper in several colours, make a system
for each.

## A new thing beside the road

A satellite dish for city roofs. It needs Blender 5 (see [cars](cars.md)).

1. In `models/toys`, `blender/props.py`, a function with the prop's name. Sizes are metres, z is up:

   ```python
   def roof_dish():
       """A satellite dish on a square foot."""
       box(-.6, .6, -.6, .6, 0, .15, "dark")                    # x0 x1 y0 y1 z0 z1
       drum(0, 0, .15, .8, .12, "steel", 12)                    # x y z0 z1 radius
       turned([(.05, .8), (.7, .95), (1.2, 1.35), (1.1, 1.38), (.6, 1.02), (0, .95)], 0, 0, "white", 32)
       drum(0, 0, .95, 1.5, .08, "red", 12)
   ```

   `turned` spins a list of (radius, height) points round, as on a lathe. The colours are `MATS`
   in `props_list.py`.
2. There too, `SIZES` in `blender/props_list.py`: `"roof_dish": (3, 3, 40)`. Metres wide, metres deep,
   pixels to the metre (16 to 64).
3. `assets.PROPS` in `src/assets.lua`: `roof_dish = { 3, 3 }`. The same size, or it's refused.
4. `TALL` in `src/render/props.lua`: `roof_dish = 0.6`, how long its shadow is.
5. Somewhere that uses it. For a roof, `ROOF_PLANT` in `src/render/map_renderer.lua`.
6. In `models/toys`, `bin/props roof_dish`: a few seconds, and `props/roof_dish.png`
   is there. Open it, then `bin/import-models --draft` here.
7. `make art-check`, then `SPPPD_MAP=downtown ./bin/hidden-display ./bin/love12 . --visual city
   city.png`.

Trees and bushes go through `blender/world.py` and `bin/world <name>` in `models/toys`, then
`assets.TEXTURES`, and the `theme.scenery` branches in `track_renderer.lua`, which say how many
of each a theme grows.

## Shaders

They're GLSL, as strings in the Lua files, through LÖVE's `effect` and `position` functions.

- Phones run OpenGL ES, which is stricter. Test on it:
  `LOVE_GRAPHICS_USE_OPENGLES=1 ./bin/hidden-display ./bin/love12 . --visual flow`.
- On phones, plain `float` in a pixel shader can be too coarse for world coordinates, and
  stripes crawl. Use `highp`.
- Write `1.0`, not `1`. ES won't turn a whole number into a float.
- A `uniform` you declare but don't use is thrown away, and sending it a value is an error.
- Your own vertex attributes go through `compat.attributeDeclarations`, from location 3, so
  LÖVE 11 and 12 both take them.

## Keep it fast

A frame has 16.7 ms on a 60 Hz phone.

    ./bin/love12 . --perf          # fps, draw calls and time per part, day to midnight
    make apk-perf                  # the same on a phone; read it with adb logcat | grep PERF

- Draw calls cost most. Things that don't move go into one mesh or sprite batch, built once in
  `track_renderer.load`.
- Don't make tables, strings or closures in code that runs each frame. The garbage has to be
  collected, and that shows as a hitch.
- Don't make canvases, fonts, images or text objects each frame. Make once, keep.
- Check it's on screen before drawing it: `inView` in `race_manager.lua`.
- Compare before and after on the same machine, more than once. The desktop hides most of it.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| Everything after your drawing is tinted | You left `setColor`, a blend mode or a shader set. Put them back |
| It's there by day and gone at night | It isn't in the emissive pass |
| It's in front of the cars | Draw it earlier in `drawWorld` |
| Your picture isn't used | `asset-problems.txt` in the save folder says why, and so does `make art-check` |
| It swims as the camera moves | Drawn in screen pixels, not world ones, or the other way round |
