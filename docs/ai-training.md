# AI training

How the AI drivers get better over time, and what is in place for it. Nothing
here changes a race on its own: the tools produce bot files, a person checks
them with the referee, and a new version ships with the game. The AI never
learns while someone plays, so a race stays the same race and nobody can
train it into a habit to exploit.

## What a driver is

Anything with `update(car, race, dt)` that fills `car.input` each step drives a
car: `AI` (src/ai_controller.lua), `RemoteDriver` online, a person through
`input`. The AI goes through the same input table as a player, so it can't do
anything the car's physics wouldn't let a person do.

An AI driver has two sets of numbers:

| Set | Where | What it is | Tune it for |
| --- | --- | --- | --- |
| Skill | `AI.new` opts: `skill`, `reaction`, `wobble` | A person's limits: pace (the share of the planned corner speed), how long each decision is held, how far the hands stray | A target score: "rookie beats pro 25% of the time" |
| Tactics | `AI.TACTICS`, overridden by `opts.tactics` | How it races: braking, the steering point, trail braking, following gaps, defending | Strength |

Tuning skill for strength teaches nothing (it just goes to its limits), so the
two are tuned apart.

A **bot** is a driver as data, a preset name (`rookie`, `pro`, `ace` from
`Race.DIFFICULTY`, and `line`, the plan at full pace) or a JSON file:

```json
{ "name": "easy", "skill": 0.9, "reaction": 0, "wobble": 0, "tactics": { "followGap": 2 } }
```

`make ai ARGS=levels` lists the presets, and every tactic with its default
and the range the tuner may move it in.

The game's AI plans every bend on the grip a car holds at 108 km/h. Arcade
and sport grip harder the faster the car goes, so on those tiers a good
person outruns even `line`. The `speedGrip` tactic (0 by default, so the
game's own AI is unchanged) has the plan count on that share of the extra
grip, and with `gripShare` past 1 it gets a bot to a fast person's pace.

## The arena

`src/sim/arena.lua` runs whole races between bots with nobody watching. Every
car in a race is the same car, so only the drivers differ. Match *i* of a run
uses seed *i*, the tracks and cars go round (every built-in circuit but
PROVING, every car), and the two sides take turns down the grid with pole
swapping each match, so results are repeatable and fair. A one-lap race of
four takes about half a second, and the tool spreads matches over every core,
so 24 races take about 3 s.

A match's **score** is the share of A/B pairs where A placed ahead. A car that
didn't finish places by distance, as in the game. The tool also gives each
side's pace (A's race time as a share of B's), wrecks, contacts, seconds off
the road and respawns a race.

## The tools

Run through `make ai ARGS="..."` (`love . --ai ...`, tests/ai_arena.lua).

**Referee**

```
make ai ARGS="duel ace pro"                         # A's score, and both sides' numbers
make ai ARGS="league rookie,pro,ace,new.json"       # every pair, as a table
make ai ARGS="gate new.json pro --gate 0.55"        # exit 1 below 0.55
```

Options: `--matches N` (24), `--field N` cars a race (4), `--laps N` (1),
`--tracks a,b|all`, `--cars a,b|all`, `--assist arcade|sport|...`,
`--seed N` (matches use seed+1...), `--jobs N` or `--jobs 50%` (worker processes, every core by default, about 44 MB each)
and `--nice N` (0 to 19, lower priority for the workers and the run itself, so the machine
stays usable while a tune runs).

Check every new bot with a league against the shipped levels: self-play can
make a bot that beats its own ancestors and loses to everything else.

**Tuner**

Separable CMA-ES (tests/sep_cmaes.lua) proposes numbers, the arena races them,
and the best is written as a bot file. Every try of a round races the same
seeds; the winner is then checked on races it never saw.

```
# A level: skill that scores 0.25 against pro, starting from rookie.
make ai ARGS="tune --mode target --start rookie --vs pro --target 0.25 --keys skill --out easy.json"

# Stronger tactics against ace, then two more rounds against the best so far.
make ai ARGS="tune --mode strength --start ace --vs ace --rounds 3 --out strong.json"
```

`--keys a,b` picks which numbers move (skill's three in target mode, every
tactic in strength mode). `--generations N` (12), `--sigma` (0.2, of each
range). Strength counts a wreck a race against a tenth of the score, so it
won't win by crashing into people. A tuning run of 12 generations of 24
races takes a few minutes.

To ship a result, copy its numbers into `Race.DIFFICULTY` or `AI.TACTICS`,
run the league again, then `make test-full`: tests pin how the AI drives.

**Data for a learned driver**

`src/sim/observe.lua` turns what a driver sees into a fixed list of
`observe.SIZE` numbers, from its own seat (forward +x, right +y), so one model
can drive every track either way round: its speed and slide, where it sits on
the road and how it points, the road ahead at 10 to 200 m (where its middle
is, how wide, where the racing line crosses), its gear, revs and boost, and
the three nearest cars within 60 m. The hands are `observe.ACTIONS`: steer,
throttle, brake, handbrake, boost. Bump `observe.VERSION` whenever the layout
changes.

```
make ai ARGS="dataset --out ai.csv [bots...] [--matches 12 --hz 20]"   # from arena races
make ai ARGS="logdata [logs...] --out people.csv [--hz 20]"           # from race logs
```

Each row is the view at one moment and the hands taken in the step after it.
`logdata` reads race logs (`make run-log`, src/race_log.lua), so it gives what
a person saw and did; other cars come from the log's 30 Hz record of them. A
test checks that a log gives the same numbers as the race did.

Players' logs come from SHARE RACE LOGS (off unless they turn it on,
src/log_share.lua): lite logs of their offline races on built-in tracks, sent
in parts under 64 kB to the relay's `/api/racelogs` when it runs with
`-racelogs DIR` (server/racelogs.go). The relay keeps them as
`DIR/<day>/<id>.slog` with a `.json` note beside each, up to
`-racelogs-keep-gb`, and serves none of them back. The bots repo fetches them
with `make pull-logs` (rsync over SSH) and makes rows with `make logdata`.

## Learned drivers

A bot file can carry a `model` instead of skill and tactics: a small network,
`src/sim/net_driver.lua`, that reads the `observe` numbers and sets the
hands. It races in the arena and the bots like any bot, so the referee checks
it the same way:

```json
{ "name": "clone", "model": { "observe": 1, "mean": [...], "std": [...],
  "layers": [ { "inputs": 60, "outputs": 64, "w": [...], "b": [...] }, ... ] } }
```

Inputs are scaled by `mean` and `std`, hidden layers are tanh, and the last
layer has one output a hand: steer through tanh, the others through a
sigmoid, with handbrake and boost held over a half. `w` is row by row. The
game refuses a model trained on another `observe.VERSION`. A learned driver
stuck for 3 s is put back on the road, as the AI is after its retries.

A model with `"ai": true` was taught by the game's AI, so it drives the car as
the AI does: the game gives the AI its own map (`modes.forAI`), with no brake
pull and none of the hold help people get, and the AI's hands only fit that
car. Without it a model drives as a person.

Imitation alone leaves the road and has never seen the way back. DAgger fixes
that: `dataset <model> ... --teacher ace [--mix 0.3 --stretch 1.5]` lets a
model drive while the teacher labels every moment with what it would do
there, and takes the wheel itself for a `--mix` share of the time, in
stretches. Only the model's rows are written. Training on every round's rows
so far, round after round, teaches it the way back.

The bots repo trains them (`make learn`, `make dagger`: a LuaJIT trainer, no
Python).

## What comes next

1. **Fit skill to people.** From race logs: how late people brake, how far
   their line strays, their lap times on each track and level, and set
   rookie/pro/ace from that. `logdata` already gives the rows.
2. **Better learned drivers.** The driver and an imitation trainer are in
   place (above); what's left is data and training: people's logs, then
   reinforcement learning with the arena as the environment. Gate each like
   any bot.
3. **Bots outside the game.** A separate, light program that drives on the
   relay as an ordinary client, so the relay needs little or no change.
