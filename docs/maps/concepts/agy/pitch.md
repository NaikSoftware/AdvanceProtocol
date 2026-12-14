# Map Concepts & Visual Style Pitch

Four new asymmetric map concepts for **Advance Protocol** (near-future 2030s conventional warfare between fictional states, square grid, 4-directional movement, fixed isometric perspective, fog of war).

- **Slots covered:** Concepts 1 and 2 fulfil the **two 3-player maps**; Concepts 3 and 4 provide **two distinct 2-player candidates** (choose one or ship both).
- **Scale & conventions:** All four maps are substantially larger than the existing `26×22` rural maps (`River`, `Crossroads`, `Ridge`) and explore new geographies and all three ground states (`DRY`, `FROZEN`, `MUD`). Coordinates use `(0, 0)` at the **North-West (top-left)** corner and `(W-1, H-1)` at the **South-East (bottom-right)**.
- **Strict rules fidelity:** Only the existing 9 tile kinds are used (`ROAD`, `FIELD`, `HILL`, `FOREST`, `BUILDING`, `RUBBLE`, `MARSH`, `WATER`, `BRIDGE`). Height, weather, and time of day touch no rule; terrain never blocks line of sight. Every seat fields the identical 6-unit roster (`rifle squad`, `assault squad [2 drones]`, `armoured car`, `medium tank`, `field gun`, `engineer vehicle`).

### Quick Reference — Rule Numbers Driving the Asymmetries

| Rule lever | Mechanical consequence on these maps |
| --- | --- |
| `DRY` ground | `ROAD` & `RUBBLE` cost `10 AP` for `ARTY` (the only tiles where a field gun can move 1 tile and still fire, `10 + 14 = 24 AP`). `FIELD` costs `10 AP` for `TANK`, `15 AP` for `LIGHT`, `14 AP` for `ARTY` (move-only, no fire). `HILL` costs `18` (`TANK`), `24` (`ARTY`, move-only), `25` (`LIGHT`), `35` (`ENG`). |
| `FROZEN` ground | `FIELD` and broken `FOREST` drop to `10 AP` for `LIGHT`, `TANK`, **and `ARTY`** (field guns move-and-fire across open snowfields). Standing `FOREST` drops to `13 AP` for `TANK` (fells **2 tiles + fire**, or **3 move-only**). `MARSH` opens at penalty `20`: `INF` `10 AP`, `TANK` `18 AP`, `ARTY` `24 AP` (no fire), `LIGHT` `25 AP`, `ENG` `35 AP`. |
| `MUD` ground | `ROAD`/`BRIDGE` are immune (`10 AP`, `ENG` `15 AP`). `MARSH` is impassable. `HILL` costs `ARTY` **`34 AP > 24 AP` (impassable to field guns!)** and `LIGHT` `35 AP` (1 tile/turn). `FIELD` costs `ARTY` `24 AP` (1 tile, no fire) and `LIGHT` `25 AP` (2 tiles max). `INF` still pays `10 AP` everywhere. |
| `FOREST` wall | Standing `FOREST` is impassable to `LIGHT`, `ARTY`, and `ENG` until a `TANK` fells it; broken forest stays hidden behind `seen` fog until scouted. |
| `BUILDING` vs `RUBBLE` | `BUILDING` is impassable to all vehicles (`penalty 100`) and gives `INF` ½ damage + concealment even on `seen` ground until adjacent (`dist² ≤ 2`) or firing. `RUBBLE` gives no cover/concealment and is vehicle-passable (`10 AP` on `DRY`/`FROZEN`). |
| `WATER` & `BRIDGE` | `WATER` blocks movement, never fire: range-5 `ARTY` and `DRONES` shoot across 3–4 tile straits once `seen`. `BRIDGE` demolition/mining destroys the entire connected span and every unit on it. |
| `WRECK` corking | Destroyed vehicles block vehicles (never infantry) for **3 full rounds**, turning 1-tile dikes, streets, and viaducts into temporary walls. |

---

## Concept 1 (3-Player): Skerry Causeway / Шхерна дамба

- **Players:** 3 (fair 2-player duel with Seat 2 absent)
- **Size:** `36×32` (1,152 tiles)
- **Ground:** `DRY`
- **Fantasy:** A windswept northern sea bay in the 2030s — low granite skerries, a half-dismantled industrial container pier, a coastal garrison town, and a pine-clad mainland highway linked by concrete sea causeways converging on a central lighthouse island.

### Concrete Layout (`x: 0..35, y: 0..31`)

```text
         W (x=0)              N Mainland Highway (y=4)            E (x=35)
y=0   [ Pine bluffs & dry fields ] ===[SEAT 2: x=15..20, y=2..5]=== [ Coastal hills ]
      [ NW Pine Neck x=1..3 ]   | (x=6)        | (x=18)                 | (x=30)
y=12  [ FOREST x=1..3 ]      [NW BRG]   ~~~[N FERRY BRG]~~~        [ Land Road ]
                             y=12..14        y=13..15              [ FOREST/HILL ]
y=16  [SEAT 0: West Port]    ~~~~~~~~  [ LIGHTHOUSE SKERRY ] ~~~~~ [ East Town  ]
      [ x=3..7, y=20..25 ]  [W CAUSE]  [  x=15..20, y=16..24 ] [E CAUSE] [SEAT 1: x=28..32]
y=22  [ Tarmac + RUBBLE  ]==[x=12..14]===[Customs/Rubble/Hill]===[x=21..23]==[ y=20..25 ]
y=28  [ Open southern sea (WATER) extending into the 12-tile outer ring ]
```

- **Sea (`WATER`):** Fills the southern edge (`y=26..31`) and pushes north into two deep bays (`x=7..14, y=12..25` and `x=21..27, y=12..25`) plus a northern sound (`x=7..28, y=12..15`), carving out three distinct coastal sectors and one central island. All bays continue cleanly into the 12-tile outer ring.
- **Seat 0 — West Port Peninsula (`x=3..7, y=20..25`):** Industrial wharf built on flat tarmac (`ROAD`), dismantled crane aprons (`RUBBLE` at `x=8..11, y=19..24`), and three scattered quay warehouses (`BUILDING` at `x=8..9, y=18` and `x=10, y=25`). Connects east via the **West Causeway `BRIDGE`** (`x=12..14, y=22`) and north via the **NW Causeway `BRIDGE`** (`x=6, y=12..14`), plus a rugged **NW Pine Neck** (`FOREST` at `x=1..3, y=10..15`) around the westernmost cove.
- **Seat 1 — East Garrison Headland (`x=28..32, y=20..25`):** Rugged headland crowned by a compact harbour town (`BUILDING` cluster at `x=24..27, y=18..24`), backed by granite `HILL` outcrops (`x=25..29, y=25..27`, `x=28..31, y=15..18`) and coastal pine `FOREST` (`x=31..35, y=9..18`). Connects west via the **East Causeway `BRIDGE`** (`x=21..23, y=22`) and north via an **unbroken solid-land coastal road** (`x=30, y=4..22` winding past hills and pines — zero bridges).
- **Seat 2 — North Mainland Ridge (`x=15..20, y=2..5`):** High mainland shore traversed by an east–west coastal asphalt highway (`y=4, x=0..35`), flanked by dry coastal `FIELD` flats (`x=7..28, y=2..10`) broken by two pine shelterbelts (`FOREST` at `x=10..13, y=6..10` and `x=23..26, y=6..10`). Connects south to the island via the **North Ferry `BRIDGE`** (`x=18, y=13..15`).
- **Central Island — Lighthouse Skerry (`x=15..20, y=16..24`):** Linked by all three bay bridges. Houses a customs terminal (`BUILDING` cluster at `x=17..19, y=19..21`), a south loading yard (`RUBBLE` at `x=16..20, y=23..24`), a granite knoll (`HILL` at `x=15..16, y=16..17`), and a pine windbreak (`FOREST` at `x=19..20, y=16..17`).

### Seat Asymmetry (Rule-Backed Trade-Offs)

- **Seat 0 (West Port)**
  - *Advantage:* **Mobile artillery & fast mechanised staging on `DRY` tarmac/rubble.** Both `ROAD` and `DRY RUBBLE` cost `ARTY` `10 AP` (move 1 + fire) and `LIGHT` `10 AP` (5 + fire, 6 move). From its open wharf apron (`x=11, y=19..23`), Seat 0's `FIELD GUN` and `ASSAULT SQUAD` drones shoot across the 3-tile western strait (`dx = 4` to the island rim) at range 5 once scouted, while shifting swiftly between the West and NW bridges.
  - *Weakness:* **Bridge-tethered peninsula & weak infantry cover.** Both road exits cross demolishable `BRIDGE` spans; if an enemy `ENGINEER` drops or mines the NW Bridge, Seat 0's only northern bypass is the standing `FOREST` neck (`x=1..3`), which walls off wheeled vehicles, artillery, and engineers until its `TANK` spends turns felling trees (`18 AP`/tile). Its `RUBBLE` wharf provides zero infantry cover or concealment (`RUBBLE` ≠ `BUILDING`).
- **Seat 1 (East Garrison)**
  - *Advantage:* **Urban infantry stealth fortress & unbreakable northern land link.** Dense `BUILDING`s right on the East Quay (`x=24..25, y=19..23`) grant Seat 1's squads ½ damage and concealment even on `seen` ground (`can_see_unit()`), turning the East Causeway into a drone and close-assault kill box while walling off enemy vehicles (`penalty 100`). Its eastern road to the mainland (`x=30`) has no bridge and cannot be severed by demolition.
  - *Weakness:* **Choked vehicle egress & hill/forest movement tax.** Granite `HILL`s (`18–35 AP`) and pine `FOREST` (wall for wheels/arty/eng) funnel Seat 1's vehicles onto narrow harbour streets; one `WRECK` (`3 rounds`) or mine on `y=22` or `x=30` bottles up its armoured column, and its `FIELD GUN` loses move-and-fire the moment it leaves tarmac (`FIELD` `14 AP`, `HILL` `24 AP`).
- **Seat 2 (North Mainland)**
  - *Advantage:* **Interior mainland freedom & fog-hidden tank breaches.** Sitting on `DRY FIELD` (`10 AP` for `TANK`, road speed!) with direct road access to both flanks and the central ferry span, Seat 2 can pivot its tank effortlessly or fell hidden lanes through its flanking pine belts (`x=10..13` or `x=23..26`) before those tiles enter enemy `seen`.
  - *Weakness:* **Moves last (Seat 2) & two-front artillery stretch.** Seats 0 and 1 reach the Central Island bridges 1–2 turns earlier; Seat 2's direct island crossing is a long, demolishable 3-tile `BRIDGE` (`x=18, y=13..15`), and dragging its slow `FIELD GUN` (`24 AP`, 2 road tiles/turn) west or east along `y=4` leaves the opposite mainland approach unsupported.

### Key Fights
1. **Lighthouse Skerry (`x=15..20, y=16..24`):** Infantry contest the customs `BUILDING`s while all three sides threaten each other's causeways with engineers, mines, and cross-strait range-5 fire.
2. **North Coastal Highway (`y=4`):** High-speed `ARMOURED CAR` and `TANK` manoeuvre duel; whoever breaks past the NW Bridge (`x=6`) or East Land Road (`x=30`) threatens an opponent's unarmoured rear.
3. **East Quay vs West Wharf Straits (`x=11..15` and `x=20..24`):** Range-5 `ARTILLERY` and `DRONE` duels across impassable `WATER` where `vision 5` infantry scouts unlock the opposing shoreline permanently (`seen`).

### 3-Player Dynamics & 2-Player Duel Fairness
- **Turn order `0 → 1 → 2`:** Seat 0 moves first and seizes tempo on the West Causeway; Seat 1 moves second and immediately seeds the East Quay `BUILDING`s with hidden infantry; Seat 2 moves third with the longest run to the island but uses information from turns 1–2 to choose whether to contest the island or strike whichever neighbour overcommitted south.
- **Anti-kingmaking & 2-vs-1:** Because every seat faces two water-separated axes, a defender hit 2-vs-1 can use its `ENGINEER` to demolish or mine ONE causeway, instantly collapsing a 2-vs-1 pincer into a 1-vs-1 while the second attacker faces a multi-turn mainland detour.
- **2-Player mode (Seat 2 absent):** Seats 0 and 1 face off directly across the Lighthouse Skerry at equal road distance (7 tiles from each base to its causeway), pitting West's open tarmac/rubble mobility against East's urban cover. The empty North Mainland (`y=0..11`) becomes a fair strategic flanking ring: Seat 0's northern route is shorter tarmac gated by a demolishable bridge (plus a tank-only forest neck), while Seat 1's northern road is bridge-free but longer and narrowed by hills and pines.

### Atmosphere & Colour Palette
Crisp late-spring northern maritime morning (Baltic/Nordic industrial coast). Pale blue-grey sky, brisk sea wind rippling deep slate-teal `WATER`, sun-bleached granite outcrops, dark coastal Scots pine, weathered concrete seawalls, and oxidised harbour rubble.

---

## Concept 2 (3-Player): Frozen Basin / Крижана улоговина

- **Players:** 3 (fair 2-player duel with Seat 2 absent)
- **Size:** `38×34` (1,292 tiles)
- **Ground:** `FROZEN`
- **Fantasy:** A sub-arctic mountain valley locked in deep winter frost. An unfrozen, fast-running glacial river feeds a concrete hydroelectric dam, while an expansive peat bog — deadly in thaw — has frozen solid enough to carry infantry briskly and heavy armour slowly across the basin floor.

### Concrete Layout (`x: 0..37, y: 0..33`)

```text
         W (x=0)              Glacial River (WATER)              E (x=37)
y=0   [ Frozen quarry flats ]   || (x=18..19)   [ Hydro Town (BUILDING) ]
      [SEAT 0: x=3..7, y=5..9]==[N SPILLWAY y=7]==[SEAT 1: x=30..34, y=5..9]
y=11  [ Open FROZEN FIELD   ]   ||              [ Town blocks x=24..28  ]
      [ + RUBBLE x=11..14   ]===[HYDRO DAM y=15]==[  Road x=20..30      ]
y=17  [ Quarry track x=11   ]  //               [  FROZEN PEAT BOG      ] [E Cliff]
y=21  [W GORGE BRG x=11..12]==//                [  (MARSH x=20..31,     ] [ROAD   ]
      [ River exits W y=25 ]  [ South Pine Belt: FOREST x=13..26,y=23..26][x=34..35]
y=28  [ Alpine hills ]        [ SEAT 2: Timber Ridge x=16..21, y=27..31 ] [HILLs  ]
```

- **Glacial River (`WATER`, 2 tiles wide):** Flows straight south from `(18..19, 0)` to the central dam (`y=15`), then swings southwest past `(11..12, 21)` and exits the west edge at `(0, 24..25)`. Fast current keeps it open `WATER` (impassable even on `FROZEN`).
- **Three Bridges (all with `ROAD` approaches on both banks):**
  1. **North Spillway `BRIDGE`** (`x=18..19, y=7`): Direct northern highway linking Seat 0 and Seat 1 (11 tiles from each base).
  2. **Central Hydro Dam `BRIDGE`** (`x=18..19, y=15`): Links the NW quarry yard to the southern edge of Hydro Town.
  3. **West Gorge `BRIDGE`** (`x=11..12, y=21`): Links Seat 0's southern quarry track to Seat 2's western logging road.
- **Seat 0 — NW Quarry Terrace (`x=3..7, y=5..9`):** Broad, open frozen alpine `FIELD` shelves (`x=2..16, y=3..18`) and an abandoned ore-crushing yard (`RUBBLE` at `x=11..14, y=9..12`), with only a lone 2-tile dam control house (`BUILDING` at `x=15..16, y=14`).
- **Seat 1 — NE Hydro Settlement (`x=30..34, y=5..9`):** Anchored on a concrete company town (`BUILDING` blocks at `x=24..28, y=6..12`) facing the northern river, bordered on the south by the **Frozen Peat Bog (`MARSH`, `x=20..31, y=16..23`)** and on the far east by a narrow **East Cliff `ROAD`** (`x=34..35, y=9..28`) squeezed between `HILL` slopes (`x=32..33` and `x=36..37`).
- **Seat 2 — South Timber Ridge (`x=16..21, y=27..31`):** Logging depot screened across its entire northern arc by a thick alpine pine wall (`FOREST` at `x=13..26, y=23..26`) and `HILL` spurs (`x=14..17, y=25..26` and `x=23..26, y=24..26`), with outer logging roads running northwest to the West Gorge Bridge (`x=11..12, y=21`) and northeast to the East Cliff Road (`x=34..35`).

### Seat Asymmetry (Rule-Backed Trade-Offs)

- **Seat 0 (NW Quarry Terrace)**
  - *Advantage:* **Off-road `FROZEN` gunnery & armoured car blitz.** Under `FROZEN`, `FIELD` and `RUBBLE` drop to `10 AP` for `LIGHT`, `TANK`, and **`ARTY`** (`penalty 5` / `0`). Seat 0's `FIELD GUN` can move 1 tile and fire (`10 + 14 = 24 AP`) freely across the entire NW terrace to shell both northern bridges and the Hydro Town rim at range 5, while its `ARMOURED CAR` sprints 6 tiles/turn off-road to contest any crossing.
  - *Weakness:* **Zero urban concealment & triple bridge dependency.** Seat 0 has almost no `BUILDING` tiles, leaving its infantry exposed once the terrace enters `seen`; worse, EVERY route toward Seat 1 or Seat 2 crosses a demolishable `BRIDGE`, tying down Seat 0's `ENGINEER` on bridge security and repair.
- **Seat 1 (NE Hydro Settlement)**
  - *Advantage:* **Urban cover + `FROZEN MARSH` infantry highway.** Seat 1's `INFANTRY` pays `10 AP` everywhere — hiding in the Hydro Town `BUILDING`s (½ damage, invisible on `seen` ground) AND striding 3 tiles/turn straight across the huge `FROZEN MARSH` (`x=20..31, y=16..23`) where enemy vehicles bog down (`TANK` `18 AP`, `ARTY` `24 AP` no-fire, `LIGHT` `25 AP`, `ENG` `35 AP`). Seat 1 scouts the entire south-central basin first (`vision 5`) and screens bog approaches with range-5 drones.
  - *Weakness:* **Bog-trapped vehicles & narrow chokepoint roads.** Seat 1's own vehicles suffer the same `FROZEN MARSH` penalty (`24–35 AP`) if they try to push south directly, forcing its `FIELD GUN`, `ARMOURED CAR`, and `ENGINEER` onto either the single East Cliff `ROAD` (easy to mine or cork with one 3-round `WRECK`) or narrow town alleys toward the two northern bridges.
- **Seat 2 (South Timber Ridge)**
  - *Advantage:* **High-speed `FROZEN` tank logging & standing-forest shield.** On `FROZEN`, standing `FOREST` costs a `TANK` only **`13 AP`** — Seat 2's tank fells **2 forest tiles + fires (`26 AP`)** or **3 tiles move-only (`39 AP`)** per turn! Seat 2 can punch secret lanes through its northern pine belt (`y=23..26`) behind enemy fog (`seen`), unleashing its `ARMOURED CAR` and `FIELD GUN` onto the frozen bog rim or gorge road from unexpected exits, while untouched forest completely blocks enemy wheeled vehicles, artillery, and engineers.
  - *Weakness:* **Moves last (Seat 2) & single-tank dependency.** Arriving 3rd leaves the Hydro Dam contested before Seat 2 reaches it; if Seat 2's `TANK` falls early (to drones or range-5 artillery), no other unit can fell forest, trapping Seat 2's wheels and gun on two predictable outer roads (`x=11` West Gorge Bridge and `x=34` East Cliff Road).

### Key Fights
1. **Central Hydro Dam & Spillway (`x=18..19, y=7` and `y=15`):** Fast NW frozen-field artillery vs NE concealed town infantry, with engineers racing to mine or drop the spans.
2. **The Frozen Peat Bog (`x=20..31, y=16..23`):** Asymmetric combined-arms chess — infantry glides freely across frozen reeds while tanks and armoured cars carefully manage gold-zone AP (`>= fire_cost`) so they do not stall in the red zone without retaliation.
3. **The South Pine Line (`x=13..26, y=23..26`):** Scouting cat-and-mouse — Seats 0 and 1 must push rifle squads forward to put the timberline into `seen` before Seat 2's hidden tank-felled lanes spill vehicles into their flank.

### 3-Player Dynamics & 2-Player Duel Fairness
- **Turn order `0 → 1 → 2`:** Seat 0 opens with long frozen-field dashes toward the Dam; Seat 1 answers by occupying Hydro Town buildings and pushing infantry into the bog; Seat 2 reads both openings and carves its pine-belt exit toward whichever flank offers the cleaner strike.
- **Anti-kingmaking & 2-vs-1:** The `FROZEN MARSH` slows heavy vehicle dogpiles between Seat 1 and Seat 2, while the river separates Seat 0 from both rivals via three discrete bridges — preventing effortless simultaneous vehicle collapses onto one victim and letting an outnumbered player trade a bridge for time.
- **2-Player mode (Seat 2 absent):** Seat 0 (NW) and Seat 1 (NE) sit symmetrically 11 road tiles from the North Spillway Bridge and ~14 tiles from the Hydro Dam. Seat 0's open frozen-field firepower squares off against Seat 1's Hydro Town cover and frozen-bog infantry web, while the empty South Timber Ridge (`y=23..31`) forms a wide southern flanking loop equally reachable via West Gorge Bridge (Seat 0) or the bog/East Cliff Road (Seat 1).

### Atmosphere & Colour Palette
Cold sub-arctic winter daylight under high thin cloud (bright crisp snow light, no blizzard clutter). Off-white wind-packed snow over frozen grass (kept carefully desaturated-grey in shadow so unit silhouettes and movement contours pop), frozen ochre-brown peat reeds in the bog, near-black slate glacial `WATER`, dark evergreen spruce, and weathered brutalist concrete on the Hydro Dam.

---

## Concept 3 (2-Player — Option A): Iron Pass / Залізний перевал

- **Players:** 2
- **Size:** `34×26` (884 tiles)
- **Ground:** `DRY`
- **Fantasy:** A stark, high-altitude mountain saddle in late summer — sheer scree ridges, dwarf alpine pine, a deep glacial torrent cutting a rocky gorge in two, a concrete highway viaduct guarded by an alpine relay village, and a crumbling landslide service track down in the lower canyon.

### Concrete Layout (`x: 0..33, y: 0..25`)

```text
         W (x=0)                 Mountain Chasm (WATER)             E (x=33)
y=0   [ Deep NW Pine Ridge: FOREST x=9..17, y=1..6 ] [ Cleared shelf x=21..26 ]
                                 | (Tarn starts y=7)  [ HILL/FOREST x=18..20  ]
y=9   [ SEAT 0: Freight Valley ] || (x=16..17)        [ Relay Village         ]
      [ x=2..6, y=10..15       ] ||                   [ BUILDING x=19..22     ]
y=12  [ Open RUBBLE/FIELD rim  ]=[VIADUCT x=16..17]===[  Narrow Main Street   ]=[SEAT 1: x=27..31]
      [ x=11..15, y=10..15     ] ||                   [  HILL terraces        ] [ y=10..15 ]
y=18  [ Smooth valley road     ] ||                   [  x=22..26, y=17..21   ]
y=22  [ South scree RUBBLE     ]=[LOWER BRG x=16..17]=[  East Gorge Road      ]
```

- **Mountain Chasm (`WATER`, 2 tiles wide):** Runs north–south along `x=16..17, y=7..25` (originating from a mountain tarn at `y=7` and exiting south into the outer ring), leaving the **North Logging Saddle (`y=1..6`)** as a solid land crossing with no water.
- **Three East–West Corridors:**
  1. **North Logging Saddle (`y=1..6`):** Roadless mountain crest of `HILL` + standing `FOREST` (`x=9..20, y=1..6`). Impassable to `LIGHT`, `ARTY`, and `ENG` until a `TANK` fells a lane (`18 AP`/tile on `DRY`); `INF` crosses freely at `10 AP`/tile. East holds a pre-cleared logging shelf (`FIELD` at `x=21..26, y=2..5`), while West faces a deeper forest wall (`x=9..17`).
  2. **Central Highway & Viaduct (`y=11..14`):** Paved `ROAD` linking both bases across the **Central Viaduct `BRIDGE`** (`x=16..17, y=12`). West's chasm rim (`x=11..15, y=10..15`) is an open `RUBBLE` + `FIELD` freight staging yard with one small customs shed (`BUILDING` at `x=14..15, y=10`); East's chasm rim is the dense concrete **Relay Village** (`BUILDING` block at `x=19..22, y=10..15`).
  3. **South Landslide Gorge (`y=20..24`):** Dirt `ROAD` descending to the **Lower Gorge `BRIDGE`** (`x=16..17, y=22`), flanked by dry landslide `RUBBLE` (`x=12..15, y=19..23` and `x=18..21, y=20..23`).
- **Seat 0 — West Freight Valley (`x=2..6, y=10..15`):** Broad, level valley floor of `FIELD`, `RUBBLE`, and dual paved valley roads connecting Centre and South with zero hills in the way.
- **Seat 1 — East Relay Plateau (`x=27..31, y=10..15`):** Rugged alpine shelf broken by broad `HILL` ridges (`x=22..26, y=7..9` and `x=22..26, y=17..21`, all solid 2×2+ bodies) separating the central street from the northern and southern tracks.

### Seat Asymmetry (Rule-Backed Trade-Offs)

- **Seat 0 (West Freight Valley)**
  - *Advantage:* **Superior `ARTY`, `TANK`, and `LIGHT` mobility across the valley rim.** On `DRY`, West's `FIELD` (`10 AP` tank) and `RUBBLE`/`ROAD` (`10 AP` artillery & armoured car) let its `FIELD GUN` shoot-and-scoot anywhere along `x=11..15` to pound the Relay Village approaches at range 5 across the chasm, while its `ARMOURED CAR` switches from Viaduct to Lower Gorge in 2 turns without losing gold-zone retaliation AP.
  - *Weakness:* **Exposed rim & deep northern forest barrier.** With only one small rim `BUILDING`, West's infantry lacks concealed ambush positions once `seen` expands, and West's `TANK` must fell 6–7 standing `FOREST` tiles (3–4 turns) to force vehicles across the North Logging Saddle.
- **Seat 1 (East Relay Plateau)**
  - *Advantage:* **Bunker-village Viaduct lock & North Saddle forest shortcut.** East's `INFANTRY` holds the Relay Village `BUILDING`s (`x=19..22`) with ½ damage cover and invisibility on `seen` ground (`can_see_unit()`), threatening any unit on the Viaduct with close assault (×4 ignoring armour) or range-5 drones while `BUILDING` tiles physically wall off West's armour. Meanwhile East's pre-cleared northern shelf means its `TANK` only needs to fell 3–4 `FOREST` tiles to open a surprise vehicle breach behind West's valley floor.
  - *Weakness:* **`HILL`-taxed vehicle pivoting & street wreck vulnerability.** East's `HILL` terraces cost `18 AP` (`TANK`), `24 AP` (`ARTY`, move-only — cannot fire!), `25 AP` (`LIGHT`, forcing red-zone arrivals that forfeit retaliation and free turn-in-place!), and `35 AP` (`ENG`). East's `FIELD GUN` is pinned to the single central street for move-and-fire, and a single `WRECK` (`3 rounds`) inside the Relay Village street jams East's own vehicle reinforcements.

### Key Fights
1. **The Central Viaduct (`x=16..17, y=12`):** High-stakes engineer and range-5 standoff — West's mobile rim gunnery tries to flush East's hidden village infantry without letting a vehicle get caught on a mined or demolished span.
2. **The North Logging Saddle (`x=9..20, y=1..6`):** Pure infantry scout war (`vision 5`, `10 AP`/tile) trying to spot and intercept East's tank before it fells a secret breach through the pines.
3. **The Lower Gorge Bridge (`x=16..17, y=22`):** Fast armoured-car and engineer duel across landslide `RUBBLE` — the moment the Central Viaduct blows, the South Gorge becomes the sole open road between both halves of the mountain.

### Atmosphere & Colour Palette
High-altitude dry late-summer afternoon (Caucasus / high Carpathian pass). Clean bright sunlight at a mid-low angle carving sharp relief onto grey-buff slate `HILL` slopes, sun-parched olive-tan alpine meadows, deep cedar-green dwarf pine `FOREST`, pale concrete avalanche shelters, and foaming turquoise-grey glacial `WATER`.

---

## Concept 4 (2-Player — Option B): Delta Marshes / Плавні дельти

- **Players:** 2
- **Size:** `32×26` (832 tiles)
- **Ground:** `MUD`
- **Fantasy:** A waterlogged coastal river delta hours after a heavy squall — geometric polder dikes raised above impassable reed marshes, a wide dark shipping canal, flooded willow groves, and an industrial riverside concrete shipyard and grain silo terminal perched on a muddy clay bluff.

### Concrete Layout (`x: 0..31, y: 0..25`)

```text
         W (x=0)                 Shipping Canal (WATER)             E (x=31)
y=0   [ Polder fields ] [ Willow FOREST x=12..17,y=3..8 ] [SEAT 1: x=25..29,y=2..6]
y=6   [ Muddy meadow  ] [ Dirt track y=5 ]  [ MUD HILL bluffs x=21..26, y=5..9  ]
y=10  === [W CANAL BRG x=10..11] ==\\       [ Concrete Shipyard & Silos         ]
y=14  [ MARSH ] [Central Dike ]====[SHIPYARD CAUSEWAY x=15..16]==[BUILDING x=16..21]
      [ basins] [ ROAD web    ]      \\     [ MARSH basins x=17..20, x=25..31   ]
y=19  [SEAT 0: SW Polder      ] [MARSH] \\                     [ East Clay Road ]
      [ x=2..6, y=19..23      ]==========[S LOCK BRG x=22..23]==[ x=26..28      ]
```

- **Shipping Canal (`WATER`, 2 tiles wide):** Winds diagonally NW → SE from `(0, 9..10)` through `(10..11, 10)` and `(15..16, 14)` to `(22..23, 21)`, exiting South at `(24..25, 25)` into the outer ring.
- **Impassable Reed Marshes (`MARSH`, impassable on `MUD`):** Large organic flood basins (`x=1..9, y=12..17`, `x=9..14, y=16..21`, `x=17..20, y=17..21`, `x=25..31, y=14..20`) that carve the map into distinct dike corridors and island approaches without relying on water everywhere.
- **Three Bridges (all with `ROAD` on both banks):**
  1. **West Canal `BRIDGE`** (`x=10..11, y=10`): Links Seat 0's western dike (`x=5, y=10..19`) into the flooded **Willow Bend** (`FOREST` at `x=12..17, y=3..8`).
  2. **Central Shipyard Causeway `BRIDGE`** (`x=15..16, y=14`): Links Seat 0's central dike (`x=6..14, y=14`) straight into the **Shipyard & Silo Terminal** (`BUILDING` + `RUBBLE` at `x=16..21, y=8..13`).
  3. **South Levee Lock `BRIDGE`** (`x=22..23, y=21`): Links Seat 0's long southern polder levee (`y=22, x=6..21`) onto Seat 1's eastern clay road (`x=26..28, y=7..21`).
- **Seat 0 — SW Dike Polder (`x=2..6, y=19..23`):** Low reclaimed farmland webbed by raised, mud-immune gravel/asphalt dikes (`ROAD`) radiating north, northeast, and east between `MARSH` basins, with only small pump-house `BUILDING`s (`x=6..7, y=18`).
- **Seat 1 — NE Shipyard Bluff (`x=25..29, y=2..6`):** Clay bluff (`HILL` apron at `x=21..26, y=5..9`) overlooking the sprawling **Shipyard & Silos (`BUILDING` + `RUBBLE` at `x=16..21, y=8..13`)**, flanked northwest by willow `FOREST` (`x=12..17, y=3..8`).

### Seat Asymmetry (Rule-Backed Trade-Offs)

- **Seat 0 (SW Dike Polder)**
  - *Advantage:* **`MUD`-immune dike web & early engineer/vehicle tempo.** `ROAD` ignores `MUD`, so Seat 0's `ENGINEER` (`15 AP`/tile -> 3 tiles + mine/demolish/repair, or 5 tiles move!), `ARMOURED CAR` (`10 AP` -> 5 tiles + fire), and `FIELD GUN` (`10 AP` -> move-and-fire!) pivot cleanly across all three bridges while Seat 1's off-road units slog through mud. Seat 0 dictates the opening bridge and minefield battle.
  - *Weakness:* **Single-file dike choke, fatal wrecks & scarce infantry cover.** Leaving the 1-tile dikes drops vehicles into `MUD` fields (`25 AP` car, `24 AP` arty no-fire) or against impassable `MARSH`. One `WRECK` (`3 rounds`) or unseen mine on a dike freezes Seat 0's entire column, and Seat 0 has almost no `BUILDING`s near the canal to conceal its squads.
- **Seat 1 (NE Shipyard Bluff)**
  - *Advantage:* **Mud-immune `INFANTRY` ambush + `MUD HILL` anti-artillery barrier.** Seat 1's `INFANTRY` pays `10 AP` everywhere — slipping invisibly through the Shipyard `BUILDING`s (½ damage, hidden on `seen` ground) to launch range-5 drones onto Seat 0's dike-bound vehicles, and patrolling the willow `FOREST` effortlessly. Crucially, Seat 1's clay `HILL` apron (`x=21..26, y=5..9`) costs `34 AP > 24 AP` on `MUD` — **literally impassable to an enemy `FIELD GUN`** and a 1-tile/turn crawl for enemy `ARMOURED CAR`s (`35 AP`) — while Seat 1's `TANK` can still grind through the northern willows (`28 AP`/tile, 1 + fire) to pressure the West Canal.
  - *Weakness:* **Road-chained artillery & sluggish engineer response.** Seat 1's own `FIELD GUN` cannot leave the single paved Shipyard road (`x=25..16`) because surrounding `HILL`s are impassable (`34 AP`) and `MUD FIELD`s strip its move-and-fire (`24 AP`). Seat 1's `ENGINEER` crawls off-road (`35–45 AP`), making it hard for Seat 1 to reinforce the South Levee Lock Bridge in time if Seat 0 commits south early.

### Key Fights
1. **Central Shipyard Causeway (`x=15..16, y=14`):** Seat 0's dike-mounted artillery and armoured car probe the causeway while trying to flush Seat 1's concealed infantry out of the concrete cranes and silos before drones or mines punish the crossing.
2. **South Levee Lock (`x=22..23, y=21`):** Tempo race — Seat 0's fast levee column tries to breach the southern lock and sweep up Seat 1's eastern clay road before Seat 1's engineer can blow the span or infantry can screen it.
3. **Northern Willow Bend (`x=10..17, y=3..10`):** Slow `MUD` grind where Seat 1's tank fells willow woods behind fog of war (`seen`) to ambush the West Canal dike exit.

### Atmosphere & Colour Palette
Clearing-after-storm late-afternoon golden hour (completely distinct from `River`'s flat grey rain). Low warm amber sun breaking beneath heavy indigo-slate storm clouds, glistening wet mud and puddles on flat dikes (never on slopes or banks), deep dark-olive reed beds in the marsh, wet dark concrete on the shipyard silos, and bright specular sky glint across wind-rippled canal `WATER`.

---

## Visual Style & Camera Guide

All four maps follow [`docs/art-direction.md`](../../../art-direction.md): **2030s near-future realism**, contemporary Eastern/Northern-European industrial and rural architecture (concrete, corrugated steel, asphalt, gravel, timber — never medieval stone arches or quaint cottages), viewed through the fixed isometric perspective rig (~45° yaw, pitch 55° zoomed out to 38° zoomed in) within the mobile budget (~100 draw calls, ~150k triangles, baked static terrain lighting, one directional light, no SSAO/SSR/volumetric fog).

### Per-Map Look & `BattleLook` Direction

| Map | Season & Sky | Light & Shadow Rig | Dominant Palette | Signature Materials & Landmarks |
| --- | --- | --- | --- | --- |
| **Skerry Causeway** (`DRY`) | Late spring, bright coastal breeze (`sky_clear ~0.75`, high `water_wind ~0.85`) | Crisp cool-white sun, mid pitch (~42°), clean soft-edged shadows (`sun_angular_deg 2.0`, `shadow_opacity ~0.75`), pale marine haze | Cool granite grey, muted coastal turf, dark pine needle green, deep slate-teal sea, faded industrial concrete | Concrete wave-wall causeways, stripped container-yard rubble, modern steel-and-concrete harbour sheds, navigation beacon on central skerry |
| **Frozen Basin** (`FROZEN`) | Mid-winter, high thin overcast-bright (`sky_clear ~0.35`, `wetness 0.0`, subtle wind) | Diffuse cold-white directional light (~48° pitch), soft wide shadows (`shadow_opacity ~0.40`, strong `unit_contact_shadow ~0.80`), pale blue-grey alpine haze | Desaturated snow-grey (`L*` capped below pure white so highlights never blow out), frozen ochre-brown peat sedge, dark charcoal glacial river, deep spruce green | Brutalist concrete hydroelectric dam & spillway sluices, snow-dusted metal-roofed company houses, frozen timber piles & crushed quarry concrete |
| **Iron Pass** (`DRY`) | High-altitude late summer, clear sky (`sky_clear ~0.95`, `wetness 0.0`, crisp dry air) | Strong warm-neutral afternoon sun (~36° pitch, angled across the chasm to sculpt cliff faces), crisp shadows (`shadow_opacity ~0.85`), light dust-blue valley haze | Warm grey-buff scree & slate, dry olive-ochre highland grass, dark cedar-green pine, pale poured concrete, turbid glacial turquoise torrent | Modern girder-and-concrete gorge viaduct, concrete avalanche-shelter bunkers, satellite/comms relay masts on village roofs, rockslide rubble |
| **Delta Marshes** (`MUD`) | Late autumn post-storm clearing (`sky_clear ~0.45`, `rain false`, high `wetness ~0.70`, moving `cloud_shadow_strength ~0.40`) | Low amber-gold breaking sun (~26° pitch) against cool slate-blue sky ambient (`ambient_color` cool indigo-grey), dramatic warm/cool split, glossy mud & puddles on flat dikes | Dark wet clay-brown, sodden olive grass, muted golden-russet reed marsh, wet charcoal concrete, reflective dark canal water | Raised earthen-and-asphalt polder dikes, steel lock gates on bridges, concrete grain silos & gantry-crane rubble at the shipyard, flooded willow clumps |

### Camera Readability & Terrain Honesty Rules

1. **All three national unit sets must pop on every new ground tone.** Sets 0 (olive), 1 (sage green), and 2 (warm sand) share one uncluttered matte military palette. Keep terrain saturation low and value controlled — especially on **Frozen Basin** (avoid glaring white snow: target cool weathered snow-grey with dark rock/sedge breaks so warm sand Set 2 and white/gold UI overlays stay legible) and **Iron Pass** (keep scree slightly cooler grey-taupe so warm sand Set 2 does not blend into dry rock).
2. **Instant terrain-kind recognition under the fixed camera:**
   - **Passable `FROZEN MARSH` vs impassable `WATER` / `MUD MARSH`:** On *Frozen Basin*, `FROZEN MARSH` reads as matte frost-rimmed ochre reed hummocks and grey frozen peat (solid, textured, non-reflective), clearly distinct from the glossy, near-black moving `WATER` of the glacial river. On *Delta Marshes*, impassable `MUD MARSH` carries standing dark water pockets between tall wet cattails/reeds so players never mistake it for traversable wet meadow.
   - **`RUBBLE` vs `BUILDING`:** Keep standing half-walls and exposed concrete slabs on `RUBBLE` visibly open to the sky (no roofs), contrasting cleanly with intact metal/concrete roofs on `BUILDING` tiles that shelter and conceal infantry.
   - **Overlay legibility:** Gold/red movement contours, mine rings, HP bars, and drone pips must always read cleanly on top of snow, dark wet mud, concrete quay aprons, and faded canopies — keep ground noise low-frequency and canopies calm in value.
3. **Horizon & `outer_margin=12` continuity:** Each map's 12-tile outer ring sells the fantasy without adding draw calls to the playable board — open sea and distant skerries beyond *Skerry Causeway*, rising snowy peaks and dam reservoir behind *Frozen Basin*, towering valley walls framing *Iron Pass*, and endless flooded reed flats and estuary channels stretching past *Delta Marshes*.
4. **Battle scars as seasonal storytelling:** Persistent scorch marks, lingering smoke columns leaning with each map's wind vector, crushed props, and mud/snow ruts gain maximum visual contrast across these four palettes — black scorch and dark smoke against *Frozen Basin*'s snow, glowing embers and drifting plumes in *Delta Marshes*'s post-storm amber light, and scarred concrete aprons on *Skerry Causeway* and *Iron Pass*.
