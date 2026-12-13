# Map selection: two 3-player maps and one 2-player map

## Verdict

| slot | pick | ground | geography | how fights happen |
| --- | --- | --- | --- | --- |
| 3p #1 | **Polynya / Ополонка** (grafts from Tripoint and Frozen Reservoir) | **FROZEN**, the first one | a frozen lake in the middle that every unit can cross, but slowly | Open manoeuvre on fast frozen shores; a slow ice centre that infantry crosses as fast as armour; a minefield on the ice; a hulk frozen into the ice with infantry hidden inside |
| 3p #2 | **Three Passes / Три перевали** (redesigned: a dam exit for seat 0, tailings marsh for seat 2, passing bays from Shipbreaker) | **MUD** | a mountain massif with a hub on its saddle; valley roads around it | Vehicles are tied to the roads. There are three single-lane passes, and one wreck closes a pass. Infantry and drones are the only force that crosses the mountain |
| 2p | **Lagoon / Лиман** (with ideas from Rust Harbour and Shipbreaker) | **DRY** | coast: a sea along the north edge and a long inlet that cuts the board | A fire front across the water. One seat controls the bridges, the other the land route that can never be cut |

The set covers DRY, MUD and FROZEN. The existing maps are DRY, DRY and MUD, so FROZEN is new. The owner asked for mountains and sea, and the set has an ice lake, mountains and a sea. Topology also differs:
- Polynya has a ring of shores around a centre everyone can pass through slowly.
- Three Passes has a centre that only links the seats: wheels get through it only by its roads.
- Lagoon has a water line that fire crosses but units do not, plus one land route round its head.

None repeats River (one river with three bridges), Crossroads (a town and forest at a crossroads) or Ridge (a DRY forest-and-hill massif).

### Two filters before the criteria

1. **Water rendering.** `tests/game/test_surroundings.gd` holds two tests:
   - `test_river_water_is_connected_from_the_board_into_closed_haze`: every body of water with a river axis must reach the haze.
   - `test_no_river_course_ends_in_view`: an axis end is legal only under haze, where it joins another axis, or where the author ended the water.

   So enclosed lakes bigger than a pond (`POND_CELLS = 8`, `ARC_POND = 3`) fail. That rules out Frozen Reservoir, Caldera, Spillway (its reservoir and both arms end in view), White Silence (its channels end inside the board), and the dry docks of Rust Harbour and Shipbreaker.
   - Polynya passes: its lake is MARSH, and its open holes are compact 3x2 ponds.
   - Lagoon passes on paper: the inlet is connected to a sea that runs into the ring, so the region reaches haze, and its head is an end the author made.
2. **No seat can be sealed in by demolition.** Victory is by elimination only, so every seat keeps at least one link by land. The pitched Three Passes broke this rule (both of seat 0's exits were bridges) and is fixed below. The Fork breaks it in every sector.

Turn order 0 → 1 → 2 is a real asymmetry: seat 0 moves first and wins any race to a shared point it is the same distance from. **Convention for all three maps: seat 0 is +1 tile further from every shared objective.** In 3p, seat 2 is never further away than the others. Polynya's pitch had this backwards: it added 3 tiles to seat 2, as if that paid for moving last, when it makes it worse.

**Pace metric.** "Turns" below means `path cost / max_ap`, the measure `test_map_pace` uses. The current bounds are car 4–6 and tank 6–8.

**Tooling every new map needs (said once, applies to all three):**
- Explicit per-seat spawns in `tools/maps/*.txt`. The format now mirrors player 1 through the centre.
- `test_map_pace` and `test_map_sides_are_balanced` rewritten for 3 owners and for per-seat sectors instead of halves.
- On FROZEN maps, MARSH counted as slow ground, not impassable.
- Balance measured as pace from each seat to each named objective. Memroot: base-to-base parity proves nothing.
- `test_exactly_the_three_new_maps` updated.
- `docs/maps/map_check.py` is ready for the per-seat checks.

---

## 1. Polynya / Ополонка (3 players, FROZEN)

### Size, ground and pace

**Size: 40 × 32** (1,280 tiles, 2.2× the current maps).

Why this size: on FROZEN, a field costs the car, tank and gun 10, the same as a road. The car does 6.8 tiles a turn over any land, so the board needs depth. The growth goes into flanking room and the lake, not into base-to-base distance.

**Ground: FROZEN.** Costs from `core/terrain.gd`:

| terrain | car | tank | gun | engineer | infantry |
| --- | --- | --- | --- | --- | --- |
| field | 10 | 10 | 10 | 20 | 10 |
| road | 10 | 10 | 10 | 15 | 10 |
| hill | 20 | 13 | 19 | 30 | 10 |
| standing forest | wall | 13 | wall | wall | 10 |
| broken forest | 10 | 10 | 10 | 20 | 10 |
| MARSH, i.e. ice (penalty 20) | 25 | 18 | 24 | 35 | 10 |

WATER stays impassable.

What a unit can do on the ice in one turn:

| unit | on the ice |
| --- | --- |
| car | 2 tiles and fire (25 + 25 + 18 = 68, exactly its AP) |
| tank | 2 tiles and no shot, or 1 tile and fire (18 + 20) |
| gun | 1 tile and no shot (24 of 24) |
| engineer | 1 tile and one action (35 + 30) |
| **infantry** | **3 tiles** |

**On the ice, infantry outpaces every vehicle.**

### Seats

Manhattan distances are close to equal: 0–1 is 29, 0–2 is 32, 1–2 is 31.

- **Seat 0: south-west,** base about (5,24).
- **Seat 1: south-east,** base about (34,24).
- **Seat 2: north,** base about (20,7), on a plateau behind the moraine.

Every spawn is more than 25 squared distance from the others.

### Features (approximate coordinates)

- **Lake: frozen MARSH,** an irregular oval of about x 11–29, y 13–26, around 170 cells. It is wider than it is tall and narrows to about x 14–26 near y 24.
  - The ice edge is about 7–8 tiles from each base (± 1): seat 0 is +1, seats 1 and 2 are equal.
  - No WATER touches it except the holes.
- **Hulk: the central post.** An islet at about (19–21, 19–20) with an ice-locked barge: BUILDING (19,19), (20,19), (21,19), RUBBLE (19,20) and (21,20), FIELD (20,20).
  - Every shore must be at least 6 tiles away orthogonally and at squared distance over 25 diagonally, so no gun on a shore reaches it. That puts the north shore at y ≤ 12 and the south shore at y ≥ 27 below it, with 9 or more tiles to the west and east shores.
  - **Fix from the pitch:** "more than 5 from every shore" and "about 5 from seat 2's hill foot" cannot both hold. The gun-safe hulk is kept, and seat 2's head start to the island is dropped.
- **Three holes (WATER),** each a compact 3x2 or 2x3, at most 8 cells, surrounded by ice and not touching land.
  - Place one on each seat's straight line from its landing to the hulk, at least 2 tiles from shore and from the hulk.
  - Shapes differ, but each hole must add the same 2 ± 1 tile detour for each seat.
  - Suggested positions: about (13–15, 21–22), (25–26, 20–22) and (19–21, 15–16).
- **Seat 0's fishing village:** about 9 BUILDING in 2x2 blocks with RUBBLE lanes, at x 8–12, y 18–23, on the ice edge north-east of the base. Its two streets are the 1-wide vehicle exits.
- **Seat 1's pine forest:**
  - A standing FOREST block of about 70 cells at x 29–37, y 10–20, with two 1-wide ROAD gaps at y 13 and y 18.
  - A FOREST belt 1–2 tiles wide along the east ice edge, y 13–23, so no wheels land off the ice behind it.
  - The base sits in a clearing south of the block.
- **Seat 2's moraine:** a HILL band 4 rows deep at x 11–29, y 9–12, solid enough to pass `test_board_hills_have_a_solid_body`.
  - Two ROAD serpentines cross it at about x 14 and x 26 and come down to landings at about (10,13) and (30,12).
  - Graft from Shipbreaker: each serpentine has one 2-wide passing bay half-way down.
  - Behind the base (y 0–7) lie open frozen fields and a radio mast. The mast is scenery, not a building cell.
- **Roads:**
  - A south shore road along y 28 from seat 0 to seat 1, with a south strip of y 27–31 for the fast 0–1 lane.
  - A west shore road along x 6, from seat 0 north to y 7, then east to seat 2.
  - An east road through the forest gaps to seat 2.
  - **On this ground roads matter only to the engineer**: 15 on road against 20 on field. Keep the network sparse.
- **West lane (0–2):** open frozen fields, x 0–10, y 5–18, with at most two 1-wide windbreak strips running north–south. They must not form an east–west wall.
- **Graft from Tripoint:** a small frozen peat bog (MARSH) of about 10 cells on the east lane (1–2), at about x 31–34, y 4–7. It gives seat 2's east flank something that slows armour without blocking it.

### Advantages, rules and weaknesses

| seat | advantage | rule it rests on | paid for by |
| --- | --- | --- | --- |
| 0 | Its village is on the ice edge. Infantry there takes half damage and stays hidden on seen ground until an enemy unit stands in one of the eight cells around it. A squad there spots 5 tiles into the ice. | Building cover and concealment (§3.3, §3.5); BUILDING is 100+ for vehicles | An open hinterland: seat 2's car comes down the west shore at 6.8 tiles a turn. Its own tank and car leave the village by two 1-wide streets, where one wreck or mine stops them. It moves first: +1 tile to every objective. |
| 1 | The forest walls out enemy cars, guns and engineers. Only tanks and infantry come straight in; wheels use the two gaps, which its engineer mines. | Forest access by class (§3.2); mines go off on entry and are obstacles to planning once known (§3.11) | No buildings, so its infantry never gets cover. On FROZEN a tank fells forest at only 13 AP, 3.7 tiles a turn, and every lane it cuts stays open to enemy wheels for good. Its own wheels are bound to the gaps. |
| 2 | The moraine: attacking cars pay 20 a tile, guns 19 (move or fire), engineers 30, so they keep to the serpentines. It moves last, so it reads two replays before it commits. | Hill penalty under FROZEN (15) against road | No cover and no forest at home. It has two neighbours on two open lanes. Its own wheels leave by two serpentines, where one mine or wreck sends them into the hill crawl. |

### Key fights

1. **The hulk.** Squads cross 8–9 ice tiles, about 3 turns, to reach it. One hidden squad there scouts most of the ice, and since the drone strike needs ground the squad's side has seen, holding it decides where that side's drones can strike. Finding the squad means an adjacent enemy unit, which itself has to crawl over the ice.
2. **Minefield on the ice.** Mines may be laid on frozen marsh because every unit can enter it. Engineers on the ice move at 1 tile plus one action a turn, which makes them precious and exposed.
3. **The shores as a racetrack.** Field costs road speed. Tank duels run on the south shore strip. A gun on a shore covers 5 tiles of ice, so the edges are deadly and the middle is safe from guns.
4. **Forest gaps and the serpentine mouths:** tanks fell lanes, and engineers fight mine duels.

### Three-player dynamics

Each pair has its own lane:
- **0–1:** the south shore, or straight over the ice.
- **0–2:** the open west shore.
- **1–2:** the forested east shore.

How a 2-vs-1 plays out:
- **Against seat 2:** the attackers come up both shores, and its serpentines become a defensive choke.
- **Against seat 1:** they must break the forest and push the shore road, two fronts more than 15 tiles apart.
- **Against seat 0:** they hit the open flank, but the village holds the infantry fight.

The lever against kingmaking is the ice between all three: finishing a weak neighbour means crossing slow ice in front of the third seat's drones and shore guns, or going round the long way. This is not solved; turtling has to be playtested.

### Pace targets (turns = cost / max_ap)

| route | car | tank | infantry |
| --- | --- | --- | --- |
| 0↔1 by the south shore, about 35 tiles | ≈ 5.1 | ≈ 7.3 | about 10.3 turns walking, ice or shore |
| 0↔2, 1↔2 by the shores, 32–34 tiles | ≈ 4.8 | ≈ 6.9 | |
| 0→1 straight over the ice, about 8 land + 18 ice | ≈ 7.8 | ≈ 8.4 | |

**The current test bounds hold.**

Per-seat objectives, tolerance 5%:
- Infantry to the hulk: 15 / 14 / 14 tiles for seats 0 / 1 / 2.
- Car to the seat's own landing and to the south shore midpoint (20,28), seats 0 and 1.
- Car from seats 0 and 1 to the nearer serpentine foot.

### 2-player fallback (seats 0 and 1)

- A 29-tile duel: the south shore road against the ice.
- The village's cover against the forest wall.
- The empty moraine is about 18 tiles from both seats by the side roads, so neither gets a free flank.
- Check `test_start_zones_have_comparable_cover` deliberately: village against forest is the trade.

### Atmosphere

- Low winter sun and long blue shadows. Wind-scoured snow on the ice with grey pressure ridges.
- Black, steaming water in the three holes; reeds frozen into the rim.
- A rust-red barge locked in the ice at the centre.
- Smoke from village chimneys and a red boathouse. Snow-loaded pines in the east, a radio mast on the moraine.
- Wrecks melt a black ring into the ice. Tank tracks stay on the snow as a record of the match.
- Audio: creaking ice and wind.

Art needs:
- A cosmetic **surface subtype for MARSH**, "lake ice" against "frozen reeds". It changes only the look, but it is needed so the lake does not read as marsh.
- Snow-field and snow-forest materials.
- Ice and water must be clearly different at 100 px.

### Risks

- FROZEN may play too fast on land. Grow the board to 42 × 34 rather than add roads.
- Movement zones on open snow will be huge diamonds; check readability.
- "Ice over water" is a later feature in `movement-and-terrain.md`, and this map deliberately does not use it.
- Bake about 3.3k cells with the ring; check bake time.

---

## 2. Three Passes / Три перевали (3 players, MUD)

### Size, ground and pace

**Size: 38 × 30.** The extra rows (30 rather than 28) give room for seat 2's town and the tailings belt. On MUD, movement off the roads is crippled, so pace is set by road length.

**Ground: MUD.** Costs:

| terrain | car | tank | gun | engineer |
| --- | --- | --- | --- | --- |
| field | 25 | 18 | 24 | 35 |
| hill | 35 | 28 | wall (34 > 24) | 45 |
| standing forest | wall | 28 | wall | wall |
| broken forest | 25 | 18 | 24 | 35 |
| rubble | 20 | 13 | 19 | 30 |

MARSH is impassable. Infantry pays 10 everywhere passable.

### Seats

- **Seat 0: west,** base about (5,5).
- **Seat 1: east,** base about (33,5).
- **Seat 2: south,** base about (19,27).

### Features

- **The massif:** HILL plus FOREST over x 9–29, y 9–22, with no fields inside. Infantry walks it at 10.
- **Saddle hamlet:** centred about (19,13). 5 BUILDING and 2 RUBBLE around a 3-way ROAD junction, with a stone chapel.
- **Three single-lane pass roads:**
  - NW pass: from about (14,8) up to the junction.
  - NE pass: from about (25,8) up to the junction.
  - South switchback: from seat 2's town up to the junction.
  - Each runs between standing forest and hill, a wall for car, gun and engineer, and 1 tile a turn for a tank.
  - **Each has one 2-wide passing bay half-way**, so one wreck delays a column instead of stopping it for 3 rounds (a graft against gridlock).
- **Upper lake:** WATER at about x 14–23, y 0–5, touching the north edge and running on into the ring.
  - **A dam replaces the pitched outflow river's source:** a 1-lane crest ROAD of land at about (12–13, 5–6), between the lake and the river.
  - The outflow river (WATER, 2 wide) starts below the dam and runs south along x 12–13 to y 11, then west along y 11–12 to the west edge.
  - Rendering: the lake region reaches haze through the north edge. The river region reaches haze at the west edge, and its source at the dam is an end the author made. **Art check:** it must read as a spillway outlet, not as the rounded cap the owner rejected on River.
- **Seat 0's pocket:** x 0–11, y 0–10, bounded by the lake, the river and the board edges. It has three exits:
  - the dam crest, land that can never be demolished: single file, minable, the 0–1 road and the NW pass;
  - a south BRIDGE across the river at about (4, 11–12), the west valley road toward seat 2;
  - an east BRIDGE at about (12–13, 8) on a second road to the NW pass.

  **No seat can be sealed in.**
- **Seat 1:** an asphalt junction with three open exits, plus a quarry of about 14 RUBBLE at x 29–35, y 9–14. The quarry is the one patch of fast ground off the roads (car 20 against 25).
- **Seat 2:** a mining town of about 9 BUILDING with RUBBLE spoil heaps at x 15–24, y 24–29.
  - **New: a tailings belt** of MARSH (impassable on MUD for every class) at about x 16–27, y 21–22, south of the massif.
  - Its one gap is at x 13–15, where the switchback enters.
  - It stretches seat 2's walk to the hamlet to match the others (see below).
- **Valley roads:** north (0–1), south of the lake along y 7–8; west (0–2) down x 3–6 and along y 26; east (1–2) down x 32–35 and along y 26.
  - Use hairpins and bends so every pair is **36 ± 2 road tiles**.
  - The north road is the naturally short one: lengthen it with a hairpin around a spur of the massif near (24–27, 7–9).

### Distance targets

The fix to the pitched geometry: in Manhattan terms, a hub equidistant from three seats lies on the line between the pair that sits side by side. So the distances are tuned with obstacles, not by moving the hub.

| measure | target |
| --- | --- |
| infantry walk to the nearest hamlet building | 20 ± 1 tiles for each seat (seat 0 +1); the dam and river lengthen seat 0's, the tailings seat 2's |
| pass road from base to junction | 24 ± 1 road tiles for each seat |
| valley road between each pair | 36 ± 2 |

### Advantages, rules and weaknesses

| seat | advantage | rule it rests on | paid for by |
| --- | --- | --- | --- |
| 0 | A moat: every ground approach crosses a bridge or the 1-lane dam crest. Its engineer mines a bridge (it falls with everything on it) or drops one under enemies. | WATER impassable; a mine on a bridge drops the crossing (§3.11); demolition (§3.8) | Its own units leave by the same chokes. The river is 2 wide and terrain never blocks fire, so enemy guns and tanks shell the pocket from the far bank. No cover inside. It moves first: +1 tile. |
| 1 | Three open exits, and the quarry: wheels drive around a wreck or mine instead of waiting. | Road against MUD field cost; RUBBLE 15; wrecks block only their own tile (§3.14) | No cover and no moat: any enemy that arrives reaches its spawn directly, and the quarry gives enemy cars a fast flank too. |
| 2 | Town cover and concealment for its squads at home. | Building cover and concealment (§3.5) | A single switchback is its only wheeled route into the massif. The tailings belt hems its town: wheels go out by the switchback or a 36-tile valley road. It moves last. |

### Key fights

1. **The saddle.** Hidden squads in 5 houses, with drones at range 5, cover all three pass mouths. A tank cannot leave a pass and arrives nose first. This is the "drones beat tanks" leg of the triangle on home ground.
2. **Blocking the passes.** Kill the lead vehicle on a single lane and its wreck closes everything up to the passing bay. Engineers clearing mines at the pass mouths are the prime targets.
3. **Siege of the river pocket:** the moat stops movement, not shells.
4. **The quarry:** the only real armour manoeuvre on the map, fighting for flank and rear angles.
5. **Valley raids:** cars run the valleys. The gun is tied to the roads (2 tiles a turn) and cannot climb, so it works at its seat's own crossings.

### Three-player dynamics

- **The hub gives interior lines.** Whoever holds the saddle shifts squads between fronts faster than two attackers in different valleys can coordinate, so a seat holding the hub is hard to finish.
- A column on a pass can be stopped by one wreck, which lets the third seat intervene.
- Without the hub, a 2-vs-1 puts both attackers on long valley roads, with their columns exposed to the seat between them.
- Turn order is offset by the +1 tile rule.

### Pace targets

| route | car | tank | gun |
| --- | --- | --- | --- |
| valley road, 36 tiles | ≈ 5.3 | ≈ 7.5 (bounds hold) | |
| pass to junction, 24 tiles | 3.5 | 5.0 | about 12 turns, so the guns stay home |

Infantry needs about 7 turns to the hamlet. Per seat, within 5%: infantry to the hamlet, car and tank to the junction, car to each valley-road midpoint.

### 2-player fallback (seats 0 and 1)

- The north valley road (dam against open junction) plus the two northern passes through an empty saddle.
- Seat 2's south is about 36 or more tiles from both seats: there, but not worth a detour.
- The trade is the moat against mobility.

### Atmosphere

- Rain-soaked mud and low cloud on a mountain lake.
- A concrete dam with its outlet roaring into the river.
- Mine headframes over the town, grey tailings ponds, and a stone chapel on the saddle.
- Hairpins lit by burning wrecks, wet spruce, and ruts that fill with water.

### Risks

- **Gridlock.** If the passing bays are not enough, make one pass 2 wide.
- Test that each seat's gun can reach both of its valley roads; one wrong hill tile on MUD walls a gun in.
- A lot of forest on hills: use the baked forest rings and check draw calls.

---

## 3. Lagoon / Лиман (2 players, DRY)

### Size, ground and pace

**Size: 38 × 28** (1,064 tiles, 1.9×). The board has to hold one short crossing over water and one long land route round the inlet's head.

**Ground: DRY.** Costs:

| terrain | car | tank | gun | engineer |
| --- | --- | --- | --- | --- |
| field | 15 | 10 | 14 | 25 |
| road | 10 | 10 | 10 | 15 |
| rubble | 10 | 10 | 10 | 20 |

MARSH and WATER are impassable.

### Seats

- **Seat 0: west, the port,** base about (6,9).
- **Seat 1: south-east,** base about (31,18).

### Features

- **Sea:** WATER in rows 0–2 across the full width, running into the ring. A beach strip of field at y 3.
- **Lagoon:** WATER from the sea at about x 16–21, narrowing to 3–4 wide, running south to about y 19.
  - It is never narrower than 3, so tanks (range 4) and guns (range 5) duel across it.
  - Rendering: the region reaches haze through the sea. The head is an end the author made, closed in the salt marsh. **Owner and art check:** this is a sea inlet, not a river, so a closed head is realistic. It still needs an "estuary head" look.
- **Salt marsh:** MARSH, irregular, at the head, about x 13–24, y 19–23.
- **Isthmus:** land rows y 23–27, at least 4 wide, with a dirt road. **It can never be cut.**
  - A ruined resort of RUBBLE plus 3 BUILDING at about x 15–18, y 24–26. This is neutral cover that seat 1's armour reaches first.
- **Seat 0's isthmus gate:** salt pans (MARSH) at x 9–13, y 21–24 narrow the west exit of the isthmus to a 2-wide road. It is land and minable, never demolishable.
- **Crossings:**
  1. **Causeway:** BRIDGE across the lagoon mouth at y 5, **4 tiles** (the pitch had 6; shortened against dead space). Asphalt on both banks.
  2. **Mid bridge:** BRIDGE_DESTROYED at y 13, 4 tiles, road on both banks, repaired as a whole.
  3. **The isthmus road.**
- **Seat 0's port:** about 10 BUILDING with quays at x 8–14, y 3–8, at the west end of the causeway. Graft from Rust Harbour: brick warehouses, two cranes.
- **Seat 1:**
  - A pine dune FOREST along the east shore of the lagoon, x 22–26, y 8–17, with one ROAD gap at the mid bridge (y 13). Enemy wheels that cross by bridge land only on the gap road.
  - **New:** saltworks of about 4 BUILDING at the east gate of the isthmus, about (24–26, 22–24). Each side's cover now sits at its own crossing, which also suits `test_start_zones_have_comparable_cover`.

### Road distances (tune to these)

| from | causeway end | mid-bridge end | isthmus centre |
| --- | --- | --- | --- |
| seat 0 | 12 | **15** | about 28 |
| seat 1 | about 22 | **14** | about 16 |

Seat 0 is one tile further from the mid bridge because it moves first, so the repair race is fair.

### Advantages, rules and weaknesses

| seat | advantage | rule it rests on | paid for by |
| --- | --- | --- | --- |
| 0 | It owns the bridges. The causeway is next to its port: its engineer drops it with every enemy on its 4 tiles, or mines it. It decides which crossings over the water exist on which turn. Port cover holds the causeway's west end. | Demolition and repair of a whole crossing (§3.8); a mine on a bridge (§3.11); building cover (§3.3) | The isthmus, the one route that cannot be cut, is 28 tiles away against 16. All its bridge play rests on one 200 HP engineer: lose it, and the bridges stay in whatever state they are in. Any bridge it opens is open for the enemy too. |
| 1 | It owns the land. The isthmus is 16 tiles away, and no demolition closes it (a mine is one obstacle, not a cut crossing). The dune forest walls out wheels that land from the bridges. | Land cannot be demolished; forest access by class (§3.2); road against field | Its fastest routes over the water use bridges seat 0 controls. The isthmus is long and ends at seat 0's 2-wide salt-pan gate. Its own wheels leave the dunes through one gap. |

### Key fights

1. **Fire front across the lagoon.** Guns and tanks fire across 3–4 tiles of water, and with retaliation every shot is answered. Range rings, which may be shown for an enemy unit too, are the central tool on this map.
2. **The causeway:** cross in bulk and risk losing everything on it, or in ones and twos.
3. **Mid-bridge race:** the engineers arrive one tile apart. Repair it and watch the enemy drop it under your column.
4. **The isthmus:** armour and infantry in a 4–5 wide strip, the resort ruins against the saltworks, and seat 0's salt-pan gate.
5. **Cars switching fronts** along the shore roads, and drones hunting tanks lined up on the shore.

### Pace targets

The test measures the board as it stands, and the mid bridge starts blown.

| route | car | tank | in current bounds? |
| --- | --- | --- | --- |
| base-to-base by the causeway, **tune to 38 road tiles** | 5.6 | 7.9 | yes |
| after the repair, mid bridge, about 33 tiles | 4.9 | 6.9 | |
| by the isthmus, about 46 tiles | 6.8 | 9.6 | |

- `test_map_pace` uses the middle columns as its midpoint metric, and here they are mostly water. Replace it for this map with per-crossing pace.
- **Owner decision:** per-crossing parity within 5% fails here **by design** (12 against 22 to the causeway, 28 against 16 to the isthmus). Proposed metric:
  - each seat owns exactly one crossing it reaches at least 8 tiles earlier;
  - the shared mid bridge is within 1 tile, in seat 1's favour;
  - the sum of distances to all three crossings per seat is within 5%: currently about 55 for seat 0 against 52 for seat 1, tunable.

### Atmosphere

- A bright, windy day after a storm. Turquoise lagoon, white salt pans with pink brine at the head.
- A rusty causeway with lamp posts. Gulls, fishing boats on the beach, nets drying on frames.
- A ruined seaside resort with empty pools. Pines on the dunes bent by the wind.
- Whitecaps at sea and a stranded cargo ship in the outer ring.
- A demolished causeway lies half-sunk at the mouth for the rest of the match.

New art: shoreline, beach, salt pans, the estuary head.

### Risks

- **Seat 0 may be too strong:** bridges, port, and its engineer next to the causeway. The levers are the causeway's length and seat 0's distance to the isthmus.
- A demolition threat may make the causeway dead space.
- The sea plus the lagoon is a T-shaped junction in the river skeleton. `_trace` builds several axes and the end-in-view test accepts an axis that joins another, but **check `RiverCourse` on a draft first.**

---

## Rejected, worth keeping

1. **Escarpment (2p, MUD).** The best runner-up. Its MUD hill walls the gun (34 > 24), and its three ascents (serpentine, ravine, gorge bridge) form a strong class gate. Rejected only for variety: next to Three Passes it is the same map twice (MUD, serpentines, a gun tied to the roads). The first candidate for the next 2p map, but its "seat 1 reaches every crest first" tempo asymmetry is an owner question.
2. **The Fork (3p, DRY).** A Y of rivers with a hub island, and a blown bridge that one seat chooses when to repair. Rejected because every sector can be sealed by demolition, it repeats River's bridge game, and the branching river is unverified in `RiverCourse`. Keep the idea of a "blown outer bridge as one seat's private timing lever".
3. **Timberline (2p, DRY).** The tank builds the road network by felling forest, and a lane cut to attack becomes the enemy's way back in. Rejected because it overlaps Ridge and Crossroads (DRY forest). Keep the breakthrough-lane idea for a future map.
4. **Tripoint Reservoir (3p, FROZEN).** Good, but too close to Polynya. Its frozen peat bog was grafted, and its weir bridge is a candidate for a later FROZEN map.
5. **Harbour City (2p, DRY).** A city cut by a canal. Hiding and searching houses is real depth, but about 105 buildings blow the draw-call budget, and it overlaps Crossroads. Keep it for once instanced building blocks exist.

Rejected on a hard filter:
- **Water rendering:** Frozen Reservoir, Caldera and Spillway (enclosed or capped water), White Silence (channels end in view), Rust Harbour and Shipbreaker (enclosed docks over 8 cells).
- **Tempo asymmetry that breaks parity:** Watershed Fen, deliberately; an owner question.
- **Legibility and a MUD duplicate:** Vintners' Hill. Vine rows as 1-wide FOREST are legal under the rules, but double the forest cells and read as hedges.

### Relevant files

- /home/naik/Dev/AdvanceProtocol/core/terrain.gd
- /home/naik/Dev/AdvanceProtocol/core/unit_types.gd
- /home/naik/Dev/AdvanceProtocol/tests/game/test_maps.gd
- /home/naik/Dev/AdvanceProtocol/tests/game/test_surroundings.gd (water rendering tests at lines 220 and 271)
- /home/naik/Dev/AdvanceProtocol/game/battle/river_course.gd
- /home/naik/Dev/AdvanceProtocol/docs/maps/map_check.py