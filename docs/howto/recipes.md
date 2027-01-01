# How to: recipes

Each one is a real change, tried in a copy of the game. Swap in your own names.

## A setting

SPEED LINES, on or off.

1. `src/settings.lua`: `streaks = true,` in the defaults. Its type matters: a saved value
   only loads if it's the same type as the default.
2. `src/menu.lua`, in `menu.settingsTabs`: `hinted(toggle("streaks", "streaks"), t("hint.streaks")),`.
   The first name is the row's id, the second the setting. For choices use `stepper`, for a
   number `numberStepper`.
3. `src/text/en.lua` **and** `fr.lua`: `row.streaks` and `hint.streaks`.
4. Use it. In `src/race_manager.lua`: `if view.streaks and settings.streaks then`.
5. `./bin/love12 . --test text`, and `make text-check` for text that doesn't fit.
   `SPPPD_TAB=2 ./bin/hidden-display ./bin/love12 . --visual settings out.png 30` shows the tab.

## A race mode

SURVIVOR: wreck and you're out.

1. `src/modes/survivor.lua`. The fields are listed at the top of `src/modes/init.lua`.

   ```lua
   local M = { opponents = true, laps = "choose", standings = true, lapTimes = true, results = true }

   -- Backwards, because knockOut takes the car out of race.cars.
   function M.step(race)
     for i = #race.cars, 1, -1 do
       local car = race.cars[i]
       if car.wreck and not car.outAt and not car.finished then race:knockOut(car) end
     end
   end

   return M
   ```

2. Add `"survivor"` to `modes.ORDER`.
3. `mode.survivor = { name = ..., sub = ... }` in both languages.
4. Its tile on PLAY borrows RACE's picture until `ART` in `src/menus/play.lua` has one. A
   seventh tile makes a third row on a small phone, where DRIFT ATTACK's "X2" then wraps. In
   `art.drift` (`src/menus/art.lua`), give it more room: `cx - size * 2`, and `size * 4` wide.
   `make text-check ARGS=play` finds this sort of thing.
5. `./bin/love12 . --test modes`. Add a test for your rule: `tests/test_modes.lua` shows how
   to set up a race and step it by hand.

The race, HUD and menus read a mode's fields, never its name. If you're about to write
`if mode == "survivor"` somewhere, add a field instead. Playing it online is separate work:
`network.MODES` and a new `FEATURES` level.

## A sound

1. In `src/audio.lua`, add it to `SHOTS`:

   ```lua
   chime = { waveform = SQUARE, frequency = { start = 0.5 }, envelope = { sustain = 0.1, decay = 0.35 },
     change = { speed = 0.55, amount = 0.3 } },
   ```

2. Add `"chime"` to `SHOT_NAMES`, or it's never loaded and playing it does nothing, silently.
3. Play it: `audio.play("chime", 0.6)`. Volume and pitch are optional.
4. `./bin/love12 . --test sound`, then hear it in a race. [SOUND.md](../../SOUND.md) has the levels.

The cache is named after the code, so a changed sound renders again by itself.

## A track theme

FROST, from the forest's scenery.

1. `src/render/environment.lua`, after `variant` is defined:

   ```lua
   environment.THEMES.frost = variant("forest", {
     groundA = { 0.92, 0.95, 0.98 }, groundB = { 0.82, 0.88, 0.94 },
     gravel = { 0.80, 0.84, 0.90 }, dust = { 0.94, 0.96, 1 }, barrierB = { 0.1, 0.45, 0.85 },
   })
   ```

   Add `roadSkin = "street"` for a street's road rather than a circuit's. `variant` keeps
   the one it starts from.
2. Allow it in shared tracks: `THEMES` in `src/tracks/wire.lua`, and `trackThemes` in
   `server/tracks.go`. `TestTrackLimitsMatchTheGame` holds the game's list word for word, so
   update that line in `server/tracks_test.go` too.
3. Offer it in the editor: `model.THEMES` in `src/editor_model.lua`.
4. `scenery.frost` in both languages.
5. `make test` and `make test-server`.

An older game that's sent the track shows MEADOW, and the official relay only knows the
theme once it's redeployed.

## A control

LOOK BACK, held.

1. `src/input.lua`: add `"lookBack"` to `ACTIONS` and `PAD_ACTIONS`, a free key to `DEFAULT_KEYS`
   and a free button to `DEFAULT_BUTTONS`.
2. `action.lookBack` in both languages. KEYBOARD and PAD list it by themselves.
3. Read it in `handleControls` in `src/race_manager.lua`: `view.lookBack = hands:isDown("lookBack")`.
   Use `hands:consume("...")` for something that happens once a press.
4. Use it. In `syncView`, add `(view.lookBack and math.pi or 0)` to the chase camera's `targetRot`.
5. `./bin/love12 . --test controls`.

**Watch out:** if a player already moved another action onto your new default key, the two
clash, and `input.setBindings` puts *all* their keys back to the defaults. Pick a key few
people would have used, or handle the clash there.

## A HUD readout

Cornering force over the dash.

1. `hud.g = "{g} G"` in both languages.
2. In `src/hud.lua`, above `drawDriving`, and call it from there:

   ```lua
   local function drawG(car, sw, sh, s)
     local x, y, w, h = hud.dashBox(sw, sh, s)
     y = dashOnTop() and y + h + 3 * s or y - 10 * s  -- touch controls move the dash to the top
     local g = math.abs(car.model.ay) / 9.81
     ui.text(t("hud.g", { g = string.format("%.1f", g) }), x, y, 6 * s, colors.paint, "right", w)
   end
   ```

3. Multiply every size by `s`, the screen's scale. Place things from `hud.dashBox` or
   `hud.minimapBox`, which already move for phones and notches.
4. Look at it on a desktop, a phone and two at a screen: scenes `day`, `touchbuttons` and
   `split`. Without the `dashOnTop` line it's cut off at the top of a phone, and no test says
   so. SLIPSTREAM and the FPS counter sit near the dash too.

## A field in the online packet

How full a rival's boost is. Old and new games race each other, so fields only ever go on
the **end**.

1. `network.packState`: one more `|%.2f` at the end of the format, and `s.boostTank or 0` last.
2. `network.unpackState`: read it by its place, as optional, and refuse nonsense:

   ```lua
   local tank = tonumber(parts[22] or "")
   if tank and tank >= 0 and tank <= 1 then out.boostTank = tank end
   ```

   Written this way "nan" fails too. A packet comes from a stranger.
3. `network.sendCar`: fill it in, with `boostTank = model.boostTank / car.spec.boostTime`.
4. `src/sim/remote_driver.lua`: `if state.boostTank then ... end`. An older game won't send it.
5. `tests/test_network.lua` checks how the packet ends, so update that, and test that a packet
   without the field still reads. Its `fakeCar` needs whatever `sendCar` now looks at, here
   `boostTank` in the model and `spec = { boostTime = 2 }`. Only `make test-online` sends it,
   so only that fails.
6. `./bin/love12 . --test network`, then `make test-online`, which races over a real local relay.

Raise `network.FEATURES` only if a race would go wrong for someone without the field.
Changing `PROTOCOL` locks every older game out.

## The relay

A count of open rooms in `/api/status`.

1. `server/status.go`: a field in `Status`, filled in `Relay.Status()`. That holds `r.mu`, the one
   lock over all the relay's state: never touch the disk or network while holding it.
2. A test. `setup()`, `host()` and `join()` in `main_test.go` make a relay with no network:

   ```go
   func TestStatusCountsRooms(t *testing.T) {
   	relay, _, _ := setup()
   	host(relay, "ABCD", 1)
   	host(relay, "EFGH", 2)
   	if got := relay.Status().Rooms; got != 2 {
   		t.Fatalf("got %d rooms, want 2", got)
   	}
   }
   ```

3. `cd server && go test -run Status .` `TestTheStatusPage` compares the whole JSON, so it
   fails until you add the field there.
4. `make test-server`, which adds the race detector.
5. Try it: `make server`, `./dist/relay -addr :8080 -status :8081 -db= -temp-db=`, then
   `curl localhost:8081/api/status`.

A whole new feature goes behind a flag that's off by default. New tables go in `schema` in
`store.go`; read `migrate` before changing one that exists.

## A test

1. `tests/test_pebble.lua`:

   ```lua
   local h = require("tests.harness")
   local garage = require("src.entities.garage")
   local free = require("tests.free_body")

   h.describe("pebble", function()
     h.it("reaches 100 km/h in a hot hatch's time", function()
       local s, t = free.sim(garage.byId("pebble"), "arcade"), 0
       while s.vx < 100 / 3.6 and t < 20 do
         s:step(free.input({ throttle = 1 }))
         t = t + 1 / 120
       end
       h.assertBetween(t, 4, 8, "0-100 km/h")
     end)
   end)
   ```

2. Add `"tests/test_pebble"` to `SUITES` in `tests/run.lua`, or it never runs and nothing says so.
3. `./bin/love12 . --test pebble`. Break the code on purpose once, to see it fail.
