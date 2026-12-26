# How to: AI drivers

An AI driver fills in the same steering, gas and brake as you do. It can't cheat, and it feels
every handling change. [ai-training.md](../ai-training.md) covers the tuner and learned drivers
in full.

| File | What it's for |
| --- | --- |
| `src/ai_controller.lua` | The driver: line, braking, traffic. `AI.TACTICS` is its numbers |
| `Race.DIFFICULTY` in `src/sim/race.lua` | ROOKIE, PRO and ACE |
| `src/sim/arena.lua` | Races between bots with no window |
| `tests/ai_arena.lua` | The `make ai` commands |
| `src/sim/net_driver.lua`, `observe.lua` | Drivers trained from data |

## How it drives

Each step, `AI:update(car, race, dt)`:

1. Finds where it is on the track.
2. Looks along the racing line and works out the speed it can carry at each point, from the
   grip the car really holds, and `skill`.
3. Aims at a point ahead: `lookBase` metres, plus `lookGain` for each m/s.
4. Brakes when the speed ahead can't be reached at `brakeG`, or feeds in the gas.
5. Moves over for cars: follows, passes, covers the inside, or backs out.

`skill` is the share of the planned corner speed it uses. `reaction` holds each decision longer,
and `wobble` makes its hands stray. Those are a person's limits. The tactics are how well it
races.

## See what it's doing

- `make physics` has it alone on a track, its line painted green where it's on the gas and red
  where it brakes. SETUP has its skill.
- Print from `AI:update`, for one car, once a second:

  ```lua
  if car == race.cars[2] and race.time % 1 < 1 / 120 then print(race.time, self.skill, car.input.brake) end
  ```

- A race with a fixed `seed` is the same every time, so a bug you saw once comes back.

## Test a change

Never by watching one race. Race the old numbers against the new:

    make ai ARGS="levels"                                  # every tactic, its default and range
    make ai ARGS="duel new.json pro --matches 48"
    make ai ARGS="league rookie,pro,ace,new.json"
    make ai ARGS="gate new.json pro --gate 0.55"           # exit code 1 below that

`new.json` is only what you changed:

```json
{ "name": "new", "skill": 0.92, "tactics": { "brakeG": 0.76, "followGap": 1.2 } }
```

A score is the share of pairs it beat: 0.5 is even. Use 48 matches or more for a small
difference. Also read wrecks and time off the road: a bot that wins by hitting people is no
good. `--jobs 50%` leaves you some of the computer.

For a change to the code, not the numbers, make the new behaviour a tactic whose default does
nothing, so a JSON file can turn it on, and the two can race each other.

## A new level

LEARNER, under ROOKIE.

1. `Race.DIFFICULTY` in `src/sim/race.lua`: `learner = { skill = 0.76, spread = 0.03 }`. `spread`
   is how much the drivers in one race differ.
2. `DIFFICULTIES` in `src/menu.lua`: put `"learner"` first.
3. `difficulty = { learner = "LEARNER", ... }` in both files in `src/text/`.
4. `make ai ARGS="league learner,rookie,pro --matches 6"`. Tried, it lost every match to
   ROOKIE, and ROOKIE lost every match to PRO: the levels are well apart.
5. Beat it yourself. A level is for a person: too slow is as bad as too fast.

To find the number instead of guessing, tell the tuner the score you want:

    make ai ARGS="tune --mode target --start rookie --vs rookie --target 0.25 --keys skill --out learner.json"

## Change how it drives

1. Find where it goes wrong, on which track, in which car.
2. Copy the nearest tactic to JSON and try a value either side. `duel` both.
3. If one helps, league it against rookie, pro and ace, on every track.
4. Put the number in `AI.TACTICS`. `make test-full`: tests hold the AI's lap times, and that it
   stays on the road.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| It runs wide everywhere | The car's grip changed. It plans from `dynamics.cornerGrip` |
| It weaves on straights | `lookBase` or `lookGain` too small, so it chases a point too near |
| It brakes far too early | `brakeG` too low |
| It crashes on one track only | A kink in the track. Look at it in the editor |
| It won't pass | `followGap` or `sideMargin` too big for that road |
| "unknown AI tactic" | A misspelt name in the JSON |
