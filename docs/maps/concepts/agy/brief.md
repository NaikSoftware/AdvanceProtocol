# Brief for agy: map concepts and visual style

Project: Advance Protocol, a turn-based hot-seat tactics game in Godot (repo root is the current directory).
Square grid, 4-directional movement, fog of war, fixed isometric-style perspective camera, realistic art direction,
near-future (2030s) conventional war between fictional states. No real armies, flags or insignia.

Read: `docs/rules/movement-and-terrain.md`, `docs/rules/units.md`, `docs/art-direction.md`, `tools/maps/README.md`,
and the three existing maps `tools/maps/river.txt`, `crossroads.txt`, `ridge.txt` (all 26x22, 2 players) so you do NOT repeat them.

## The owner's request

Two NEW 3-player maps and one NEW 2-player map. Bigger than 26x22. Diverse. Not mirrored, but balanced: one seat
may be stronger in one thing, another seat in something completely different; overall balance and variety matter.
Unlimited fantasy: mountains, sea, anything.

## Hard constraints

- Only existing tile kinds: ROAD, FIELD, HILL, FOREST (a wall for wheeled vehicles, artillery and engineer; tanks fell it; infantry walks through), BUILDING (infantry cover + concealment), RUBBLE, MARSH (impassable unless the map ground is FROZEN), WATER (impassable), BRIDGE (engineers can demolish/repair). Ground per map: DRY, MUD or FROZEN.
- Height, weather and time of day touch no rule; terrain does not block line of sight. Mountains and sea are built from HILL/FOREST/WATER/MARSH.
- Every seat has the same 6 units: rifle squad, assault squad (drones), armoured car, medium tank, field gun, engineer vehicle.
- Each seat advantage must rest on a real rule and be paid for by a weakness under a different rule.
- 3-player maps: turn order 0 -> 1 -> 2, avoid kingmaking, think about 2-vs-1; played by two, seat 2 is just absent, so seats 0 and 1 alone must still be a fair duel.

## What to produce

1. `docs/maps/concepts/agy/pitch.md`: 4 concepts (two 3-player, two 2-player): name (EN + UK), size WxH, ground, the fantasy, concrete layout (bases, roads, water, hills, forest, towns, bridges with compass directions or coordinates), each seat's advantage + the rule + its weakness, where the key fights happen, 3-player dynamics, atmosphere and colour palette.
2. A short visual style section in the same file: how these maps should look in the game camera (palette per map, materials, season, light), consistent with `docs/art-direction.md`.
