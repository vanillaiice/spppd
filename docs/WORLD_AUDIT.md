# Track and world audit

16 December 2026 · Game revision `7669ce4` · LÖVE 12

**Start with BOAT.** The layout describes a lakeside curve, yet the scenery system has no lake to draw. A strip of water following that curve would tell drivers both where they are and which part of the lap they have reached. HARBOUR and RIVIERA could reuse the same drawing code with different shorelines.

[Open the full-size comparison](world-audit.jpg)

![Eleven circuits, Downtown and the lot by day, plus three midnight samples](world-audit.jpg)

## What repeats

Four circuits share meadow grass and trees. Three more share desert sand and palms. Cover the minimap and sponsor names in the first row and try to pick out BOAT. Even the grandstand, which helps locate the finish, follows the same placement rule everywhere.

The road already has a strong outline, kerbs, speed bands and centre dashes. The bands are deliberate speed cues. The identical centre dashes make a speedway and a mountain road look unusually alike. Try changing the paint first on SPEEDWAY and preserve the edge contrast. Keep existing gravel, gutters and barrier positions legible.

## Circuit priorities

The middle column describes the current game. The last column proposes changes. All landmarks should sit outside the driving area and remain visible from the normal camera.

| Circuit | Current impression | First change to try |
| --- | --- | --- |
| BOAT | Meadow gives no clue to the boating lake. | Follow the long outer curve with water, reeds and a short jetty. Leave the hairpin infield grassy. |
| HARBOUR | Slab paving and yellow barriers read as industrial. Container scatter alone cannot trace the quay. | Put water and a striped quay lip along the straight. Group freight near the pier hairpin. |
| RIVIERA | Sandstone and blue trim already stand out. The sea and pool sections lack distinct boundaries. | Add a sea wall along the coastal curve and a tiled pool edge at the chicanes. |
| MARATHON | The endurance layout uses the same meadow throughout its 7 km-plus lap. | Give the two long-straight chicanes different approach markers, then use a tree belt on the return. |
| SPEEDWAY | A broad bend still has desert scenery and a dashed road centre. | Test a continuous apron line, repeating fence posts and a longer stand along one bend. |
| OASIS | Palms are also part of the standard desert theme. | Cluster palms around one pool beyond the barrier. Leave an open sandy approach. |
| MIRAGE | Open sand makes the blue barrier easy to follow. | Keep the open sight lines. Use a timing tower and pit awnings to identify the main straight. |
| TEMPLE | Striped grass and round trees offer little connection to the name. | Frame one approach with paired stone pillars and a paved courtyard behind them. |
| ARDENNES | Meadow stripes dominate the sampled bend. | Try a dense evergreen belt on the outside of fast bends and a clearing at the grid. |
| HIGHLANDS | Mud, moss and mixed foliage already distinguish it. | Use exposed rock at the first hairpin and open ground through the esses to suggest a climb. |
| TOUGE | Dark woods, narrow verges and gutters give it a clear identity. | Add retaining walls on the inside of switchbacks and sparse reflectors on the ridge. Keep gutters uncovered. |

## Free roam and darkness

- **Downtown** has a clear yellow centre line. At spawn the broad grey roofs and pavements are hard to use for orientation. Mark this junction with crosswalks and a distinctive corner roof. Repeat the test approaching from each direction.
- **Freestyle lot** has a clear practice area. Its yellow axes meet at a nearly symmetrical spawn. Paint a large directional arrow and number the practice areas so a player can find the same obstacle after spinning.
- **Midnight** leaves the centre stripe and reflective studs visible on HARBOUR and TOUGE, while most scenery disappears. Try a short row of amber quay lights and a lit Downtown corner sign. Keep TOUGE dark as a comparison. Check the turn-in point with headlights alone.

## First implementation and checks

1. Prototype one continuous lake edge on BOAT. Anchor it to a named section of the built-in circuit, beyond the existing barrier. Exclude trees from water and check nearby stretches of track for overlap. Keep custom meadow tracks unchanged.
2. Compare entry, middle and exit at race speed in both directions, by day and at midnight. Check whether a driver can recognise the section with the minimap hidden. Verify that the shoreline never looks driveable or hides a kerb.
3. Check low effects, split screen, browser and Android frame times before extending the approach to the other waterfront tracks. Keep road geometry, collision, physics and lap timing unchanged. Evaluate actual hills separately because they affect braking and lap times.

## Evidence and limits

Reviewed [track definitions](../src/tracks/manifest.lua), [circuit rendering](../src/render/track_renderer.lua), [themes](../src/render/environment.lua) and [city rendering](../src/render/map_renderer.lua). The circuit renderer scatters scenery by theme and builds one stand near the start. Downtown uses a separate renderer with chunked buildings and shadows.

Used [visual scenes](../tests/visual.lua) on a hidden desktop display. Initial grid shots were still fading in. The sheet uses frame 75, with circuits parked 30 m before sponsor board 4 (or the last available board), plus the city and burnout scenes. Midnight uses board 6 or the last available board and the city spawn. The countdown overlay belongs to the test scene. These are spot checks, mostly on straights. Full laps, handling, dusk, night mode and device performance remain untested.

To reproduce the BOAT sample from the repository root, run

```sh
SPPPD_TRACK=boat SPPPD_BOARD=4 SPPPD_BACK=30 bin/hidden-display bin/love12 . --visual boards boat.png 75
```
