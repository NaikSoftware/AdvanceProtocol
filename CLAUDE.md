# Advance Protocol

Mobile-first, turn-based tactical warfare. Two or three players share **one device** and pass it
between turns (hot-seat / pass-and-play). Godot 4, 3D geometry under a fixed-angle perspective
camera with an isometric-style view, realistic art direction.

There is no action layer. Nothing happens in real time, nothing is reflex-tested. The two things
that carry the game are **tactical depth** and **atmosphere**, and every technical decision below
is downstream of that.

**This file is the map, not the territory.** It holds what you must not get wrong; the reasoning,
the tables and the evidence live in [`docs/`](docs/README.md) and are linked from each rule. When
you are about to change a rule, read the linked document first — most of them record a decision
that was already argued, and several record one that was got wrong once and corrected.

---

## 1. Design pillars

1. **Turns are read, not raced.** A player should be able to put the phone down mid-turn.
   No timers drive rules. No input is time-sensitive.
2. **Hidden information is sacred.** Each player has their own fog of war on a shared screen.
   The handover gate between turns is a correctness feature, not a UI nicety.
3. **Position beats stats.** Facing, terrain, range bands and line of approach decide fights more
   than raw numbers. A flanked heavy tank should lose to a light one.
4. **Atmosphere is the reward loop.** Rain on a burning wreck, mud ruts, a smoke column still
   standing three turns after the fight — this is what the player came for.
5. **Legible on a phone.** Silhouette-from-above must identify a unit at ~100 px. Every rule that
   affects a die roll must be visible as a number or an icon somewhere in the UI.

### Non-goals

- Real-time or semi-real-time play. No physics driving gameplay.
- Free camera. The camera angle is fixed; only pan and clamped zoom.
- Photoreal at any cost. Realism serves mood; it loses to frame time and readability every time.
- Online multiplayer in v1 (the architecture keeps the door open — see §6).

---

## 2. Scope

**v1 ships:** hot-seat skirmish for 2–3 players, a set of hand-made maps, and the map editor.

**Explicitly later:** AI opponent, campaign, online play. The AI is a large piece of work on its
own — fog of war plus directional armour makes for a hard search problem — and it must not be
allowed to distort the combat model before the combat model is proven in hot-seat.

**Setting: near-future conventional war, roughly the 2030s, between fictional states.** Fixed,
because it drives every model prompt, material and lighting brief. It follows the rules rather
than leading them: the drone strike (§3.9) is already load-bearing, and a contemporary setting
simply has drones. Materials, palette and the audio brief are in
[docs/art-direction.md](docs/art-direction.md).

**Vehicles are modelled on real contemporary ones, under altered names** — recognisable kit, never
its real designation. **No real army, flag or insignia** anywhere in code, data, UI or assets.
Each player fields one national set: every vehicle and squad in it comes from one country's
family, and the sets differ in numbers as well as looks (§3.6). The *rules* remain era-neutral:
nothing in `core/` encodes a period, and the class names in §3.6 are role labels.

---

## 3. The rules model

This section is the game. What is written out here is what must not drift; everything else —
worked examples, the arguments, the balance reasoning — is in [`docs/rules/`](docs/README.md).

### 3.1 Grid and space → [details](docs/rules/movement-and-terrain.md)

- **Square grid.** Movement is **4-directional** (orthogonal only). Diagonals are not moves.
- **Facing is 8-directional**, and exists solely to feed the armour model.
- Logical coordinates are integer `(x, y)`; world space is `(x, 0, y)`. The camera supplies the
  isometric look. **Never bake the 45° into the data.**
- **Range and vision use different shapes, deliberately:**

| | shape | test |
| --- | --- | --- |
| weapon range | Euclidean circle | `dx*dx + dy*dy <= r*r` — squared, never `sqrt` |
| vision | Manhattan diamond | `abs(dx) + abs(dy) <= r` |

**What may be fired on is decided by `seen` (§3.5), not by the diamond.** Over ground your side has
already scouted the weapon's full circle is available; the diamond governs how fast `seen` grows.
It constrains shooting only on **unscouted** ground, where a unit spots for itself — and there a
diamond of radius `r` sits inside the circle of radius `r`, so the envelope is the diamond. A unit
is unconstrained even then exactly when it sees further than it shoots: on the current roster the
rifle squad and the engineer.

### 3.2 Action points → [details](docs/rules/movement-and-terrain.md)

- `cost(unit, tile) = max(10, 10 + tile.penalty - unit.cross_country)`. One number per unit
  against one number per tile — **not** a unit×terrain matrix. Impassable is an infinite penalty,
  not a special case in the mover.
- **Terrain penalties are widely spaced on purpose** (`0 / 5 / 10 / 20 / 100 / impassable`).
  Compressing them makes every terrain free for every vehicle and silently deletes the off-road
  model.
- **Tanks break forest; other vehicles need the path.** A `TANK` entering a forest tile pays the
  forest cost and fells it for good — a *broken* forest tile, penalty 10. `LIGHT_VEHICLE`,
  `ARTILLERY` and `ENGINEER` cannot enter standing forest at all (an infinite cost for those
  classes), only broken tiles. Infantry walks through and never breaks it. No single tile penalty
  can wall the wheels in and let the tanks through — the wheels have more AP — so the gate is one
  class check in `Rules.entry_cost_at()`, not a unit×terrain matrix.
- **Firing sets the unit's AP to 0.** A unit fires at most once per turn, and firing ends its
  activity. Every AP-consuming action other than movement is a decision to stop moving.
- **Movement is spent, not committed.** A unit may move in as many separate steps as its AP
  allows. Nothing tracks "has already moved", and nothing may.
- **The two movement zones are the primary UI of the game:** gold = reachable with `>= fire_cost`
  AP left, red = reachable but cannot act. Recomputed after every action that changes AP or
  occupancy. **They are how a player reads AP: no AP number is shown anywhere in the UI** — not
  on a unit, not in a preview, not in a card.
- **A move is planned from what the player can see, and walked one tile at a time.** Planning and
  the zones use fog-filtered occupancy plus known mines — the player's own and the enemy mines
  found so far — and, for a vehicle, known wrecks;
  the walk checks the truth and **stops on the tile before** anything it could not see or an
  engineer has just found. AP is charged only for tiles actually entered. Planning against the
  true occupancy would leak — the route would detour around an invisible enemy and give away
  where it stands. **Broken forest is planned the same way:** from the tiles the player knows
  are broken (§3.5), walked against the truth.

### 3.3 Combat → [formula and worked reasoning](docs/rules/combat.md)

The damage formula is written out in full in the linked document and is the single thing in this
project most likely to be "improved" by accident. It has golden tests; do not edit it without
them. The shape it produces, which is the intended one:

- Infantry is nearly harmless at range, lethal adjacent (×4), and **ignores armour entirely** —
  so armour is answered by *closing*, not by out-shooting.
- Artillery hits hardest, must stay back, and is helpless against anything that reaches it.
- Tanks dominate the middle band.
- **Minimum damage is 10.** Nothing is ever fully immune.
- **Infantry in a building is in cover:** every shot at it is halved, the last multiplier, before
  the floor of 10. Rubble gives no cover; vehicles never take it.
- **A shot never depends on how much AP the unit has left.** Movement does not degrade accuracy —
  this is what keeps the two-zone UI honest.

### 3.3.1 Retaliation → [details](docs/rules/combat.md)

**A target that survives a shot fires back immediately, in the same exchange**, at full strength,
if it has the AP and the range. That is the whole gate: no vision condition, no facing or sector
condition. Engineers never retaliate. It costs the retaliator its AP for the rest of the
attacker's turn, not its own next turn, and a retaliation never provokes another.

**A hit reveals the shooter.** Every shot that resolves against a target, the drone strike
included, marks the attacker's tile `seen` for the target's side, permanently, before the damage
lands. The consequence is the point: **there is no shooting from the fog without an answer.** A
unit inside its target's range is answered whether or not that side had ever scouted it; vision
decides what you may fire on, not whether you are fired back at.

**The survivor always turns to face its attacker, after the damage lands, never before** (§3.4) —
also when it cannot answer (no AP, out of range, an engineer). If it answers, it fires from the
new facing.

### 3.4 Directional armour → [details](docs/rules/combat.md)

Three armour values per unit — `front`, `side`, `rear` — with the sector chosen by integer dot
product against the target's facing. No trigonometry, no division.

- **`front >= side >= rear` for every unit. Hard invariant, enforced by a test.** If a rear plate
  is thicker than a side plate, flanking is punished instead of rewarded and the most
  skill-expressive move in the game becomes a mistake.
- **Firing turns the shooter; surviving a shot turns the target.** The attacker turns before its
  own shot resolves; the target turns onto its attacker only **after** the damage lands, so the
  shot that hit it still reads the old facing — and it turns whether or not it answers. The order
  is the rule — inverting it deletes flanking. A flank is therefore worth one shot: the next
  attacker from the same side finds the front. Consequences, costs and the whole-unit (not
  turret-only) decision are in the linked document.
- **A unit with AP left may turn in place toward any tile, free, on its own turn.** At 0 AP it cannot
  turn itself — so a unit that fired or spent its AP is flankable, but for one shot only: surviving
  that shot turns it onto the attacker.
- The UI must always show which sector a shot will land in **before** the player commits.

### 3.5 Vision and fog of war → [details](docs/rules/vision-and-fog.md)

- **The fog hides enemy units and their mines — never the map.** Terrain is public from the first
  turn, at full brightness. The one exception is forest a tank has broken (§3.2): a player knows a
  tile is broken only once it is in their `seen` grid, so knowledge can lag the truth but never
  contradict it, and planning never reads the truth. Hiding the ground would make the two movement
  zones lie, since a contour bending around unscouted obstacles is itself a tell. **It hides enemy
  units only until the ground under them is scouted**, and since scouting is permanent, by
  mid-match it hides little but mines — an opening mechanic, not a standing one. See the linked
  document.
- Every player keeps **two grids**, and **`seen` is the one the rules read**: a tile ever scouted
  stays scouted, and an enemy standing on it is visible, shootable, inspectable and able to fire
  back. `visible` (inside a vision diamond right now) exists only to extend `seen`.
- **Scouting is permanent and one-way** — a scout that dies on turn two has still bought you
  everything it saw. Scouting is not the only way in: a hit reveals the shooter's tile to the side
  it hit (§3.3.1), so being unscouted protects a unit only until it fires. See the linked document.
- **Infantry in a building stays hidden on `seen` ground** from each enemy side until that side
  finds it: a living unit of that side in one of the eight cells around it, or a hit on that side.
  Found stays found until the squad leaves the tile. Every rule asks `BattleState.can_see_unit()`.
  See the [linked document](docs/rules/vision-and-fog.md#cover-in-buildings).
- Recomputed for the active player from scratch at turn start and after every move step.
  **Never carry another player's visibility into the renderer.**
- **The handover gate is mandatory.** Not skippable, not animated through, and the camera must not
  leak the previous player's positions — recentre on the incoming player's first unit. The gate
  shows each team's remaining HP share, read from `core/` and drawn as lines or a bar: a deliberate
  exception that reveals aggregate losses the incoming player did not witness
  ([details](docs/ui/hud.md#handover-gate-and-pause)).
- **After the gate, the incoming player watches a replay of the opponents' turns, filtered to what
  their side would have seen live** and to everything that hit their own units or mines. A squad
  that ends a move hidden in a building shows none of its route. Fogged actions take no time and
  no camera move. `ReplayFilter` in `core/` decides; the view never re-derives it. See the
  [linked document](docs/rules/vision-and-fog.md#replay-of-the-opponents-turns).

### 3.6 Unit classes and roster → [roster table and balance notes](docs/rules/units.md)

Five classes drive every matchup rule: `INFANTRY` (spots, holds ground, ignores armour),
`LIGHT_VEHICLE` (fast, thin, screens), `TANK` (the main line), `ARTILLERY` (longest reach,
helpless up close), `ENGINEER` (no weapon; mines, bridges, repair).

**`core/unit_types.gd` is the source of truth for the numbers.** The table in the linked document
is documentation. Two invariants hold there and are tested:

- `front >= side >= rear`, every unit (§3.4).
- **Tank mobility is strictly ordered** light → medium → tank destroyer → heavy, in both AP and
  cross-country. Armour must be paid for with mobility.

**One roster per national set, each with its own numbers, is a planned rules change and is not
designed yet.** Until it is, every side uses the one roster, and the two invariants above will
hold inside every set.

Squad-level units are **one asset per tile** — one mesh, one draw call, one tile footprint. That
mesh may sculpt three or four figures sharing a base, and it should.

### 3.8 Engineers → [verb list](docs/rules/units.md)

No gun; a verb list instead. All actions are on an **orthogonally adjacent** tile and cost
`fire_cost` AP: lay/clear mine (never where no unit can enter; a bridge may be mined),
repair/demolish bridge, always the whole crossing, never part of it (every enemy on it dies, every
mine on it goes with the span; a friendly unit anywhere on it, the engineer included, forbids the
demolition), repair a friendly unit. Repair is the one place where unspent AP matters.

### 3.9 Drone strike — assault squad only → [details](docs/rules/units.md)

Range 5, `120 + rand(0, 60)`, **armour ignored entirely**, vehicles only, **2 per squad per match**.
The remaining count is **public** — shown on any visible squad to every player, not just its owner.
Deliberately the most dangerous thing a 100 HP unit can do. Three constraints keep it in check —
ammo, it cannot touch infantry, and the squad is still infantry — and **none may be removed
without replacing it with another.** The strike orients the squad onto its target like any other
attack (§3.4), even though it computes no armour sector — the rule has no exception.

The triangle it produces is the spine of the game's matchups:
**drones beat tanks → light vehicles beat infantry → tanks beat light vehicles.**

### 3.10 Victory → [details](docs/rules/combat.md)

A player with no units left is eliminated, checked the moment their last unit falls. Last player
standing wins.

### 3.11 Mines → [details](docs/rules/vision-and-fog.md)

Laid by engineers, invisible to everyone except the owner, **found only by an engineer** within
its own vision diamond — searched at the start of its owner's turn and from **every tile it passes
through**, not only the one it stops on. **A mine detonates under whoever drives onto it**, its
owner's units included, so no unit ever stands on a mine. It goes off **on entry, not at the
destination**, so a minefield cannot be crossed by stopping past it. **A known mine is an
obstacle** that planning routes around: every mine of the player's own, and every enemy mine an
engineer has found. A mine on a bridge brings the whole crossing down, and every unit on it, whoever owns it, is lost
with the bridge, as with a demolition (§3.8).

### 3.12 Weather, time of day, and ground state → [details](docs/rules/movement-and-terrain.md)

**Weather and time of day are cosmetic and touch no number.** In a hot-seat game with hidden
information, a rule that silently shrinks your vision feels like cheating when you cannot see it.

**Ground state is a rule that lives in the numbers, not on screen.** `dry / mud / frozen`, fixed
per map, offsetting off-road penalty. Roads are never affected — that is the point of a road. No
label or icon shows it anywhere in the UI: every movement zone and move preview already includes it.

### 3.13 What the board shows, and when → [details](docs/ui/overlays.md)

- **Movement zones: always on**, selected unit only, drawn as two nested **contours** rather than
  filled tiles, so terrain and battle scars stay visible underneath.
- **Fire radius: on demand** — press and hold a unit to see its reach, release to hide it; a tap
  never shows it. Drawn as a **circle** of the weapon's range, with a mark on the ground under each
  unit it can hit. **Any visible unit, including an enemy's**, because with retaliation "is it safe to shoot
  this" is the central question of a turn.
- An enemy's marks ignore its AP and are computed from **that unit alone**, never from its owner's
  vision network — the network is hidden, and drawing from it would reveal unseen spotters.
- **Its gun marks cover the whole weapon range circle, with no vision check**, because return fire
  needs no vision (§3.3.1): outside the circle there is never an answer, inside it there is one
  whenever the unit has the AP for it. A gun-only ring carries no floor caption. Its **drone
  marks** are measured with the squad's own vision diamond, since the drone strikes only on its
  owner's turn and only on `seen` ground; they are **a floor, not a ceiling**, and the UI must say
  so whenever a drone ring is shown.
- **The drone strike gets its own ring and its own marks**, and an enemy squad's remaining drones
  count towards the threat it is shown to pose. The count is public by rule (§3.9), so reading it
  reveals nothing; omitting it would under-report the most dangerous action in the game.
- Both computations live in `core/`. **Neither may be re-derived in the view.**

### 3.14 Wrecks → [details](docs/rules/movement-and-terrain.md#wrecks)

A destroyed vehicle leaves a wreck on its tile; infantry and a unit lost with a bridge leave none.
**A wreck blocks vehicles only** — infantry stands on it, and fire, vision and victory ignore it.
It burns out after 3 full rounds, a demolished crossing takes every wreck on it along, and a player knows it only
on `seen` ground (§3.5): planning routes a vehicle around the wrecks its side knows of.

---

## 4. Resolving disputes about the rules

When something here is ambiguous, contradictory, or missing — and the answer matters for balance
or feel — **check how the original did it before inventing an answer.**

Reference of record, reverse-engineered Java MIDP sources:
<https://github.com/NaikSoftware/Blitzkrieg>. Where to look, which obfuscated fields map to what,
and every finding recovered so far: **[docs/reference/blitzkrieg.md](docs/reference/blitzkrieg.md)**.

- **It is a reference, not a dependency.** No code and no assets are copied from it.
- **It is not automatically right.** It has quirks that look like bugs, and this project departs
  from it in several places on purpose. When you consult it and find something surprising, **record
  the finding** in the reference document rather than silently matching or silently ignoring it.

---

## 5. Tech stack

| | |
| --- | --- |
| Engine | Godot **4.8 stable** |
| Language | GDScript, statically typed |
| Renderer | Mobile (Vulkan; Metal on Apple). Visuals are tuned for current devices. The `gl_compatibility` fallback for old devices must run and stay playable; small visual differences there are accepted |
| Targets | Android and iOS, **landscape** |
| Tests | GUT, run headless |
| 3D assets | GLB, generated with `asset-manager`, edited with `3d-modelling` |

If Godot is not on `PATH`, point `$GODOT` at the binary and set `GODOT_PATH` to the same value —
the `godot` MCP server defaults to `/usr/bin/godot` and fails with `ENOENT` otherwise.

```bash
$GODOT --path .                                   # run
./run_tests.sh                                    # tests (needs $GODOT)
tools/godot_run.sh [--solo] <godot args>          # agents: ≤4 runs at once, 180 s each
tools/export.sh Android build/advance-protocol.apk  # bakes every map, verifies, exports
```

Map bakes (`maps/bakes/`) are export-time artefacts: `tools/export.sh` generates them before every
export and deletes them after; they are never committed. A build without them builds each board live.

### Which tool drives what

Agents that build carry no tool list, and this table decides which tool they use. Every other
agent keeps its restricted list.

| tool | drives | use it for | not for |
| --- | --- | --- | --- |
| `run_tests.sh`, `tools/godot_run.sh`, `tools/*_shot.gd`, `tools/*_seq.gd` | a headless or short-lived Godot | tests, captures, real-speed frame sequences — the evidence a report rests on | live editing |
| `godot` MCP (`@coding-solo/godot-mcp`) | a Godot process it spawns (`run_project` stays up until `stop_project`) | running the project and reading its output, small scene edits, UIDs | anything that needs the editor's state; a run left up past 180 s; `launch_editor` |
| `godot-ai` MCP (`addons/godot_ai/`) | the Godot editor the controller opened on the agent's worktree with `tools/godot_ai_editor.sh <worktree>` | tuning particles, materials, shader parameters, `AnimationPlayer` and `AnimationTree` while looking at `editor_screenshot`; scripted input in a running game | tests (GUT runs through `run_tests.sh`), batch work, an editor open on any other checkout |
| `blender` MCP | the human's open Blender | looking: object summaries, screenshots | processing an asset — that is `blender --background --factory-startup --python` (`3d-modelling`) |
| `tripo` CLI | Tripo's cloud, for credits | generating meshes, rigging and preset animations (`asset-manager`) | anything Blender can do for free |

Every Godot process counts towards the limit of four at once, an editor opened for `godot-ai`
included. Each one costs RAM, and `/tmp` is a RAM disk: delete build outputs, frame dumps and
scratch copies as soon as a round is done. An agent never opens a long-lived editor itself. With several editors open, every
`godot-ai` call passes the `session_id` of the editor on your own worktree (`session_manage`, op
`list`). Never call `session_activate`: the active session is one setting shared by every agent
attached to the server.

The editor re-saves `project.godot` and drops `renderer/rendering_method.mobile`: restore that
line after every editor session. Set the exclude filter of every release export preset to
`addons/godot_ai/*` (`export_presets.cfg` is not in git, so check it on the machine that
exports); the plugin strips its `_mcp_game_helper` autoload from every export itself. The MCP
entries pin the plugin version, so a plugin update means registering them again.

---

## 6. Architecture → [details](docs/architecture.md)

The single most important structural rule:

> **`core/` contains the entire game. It does not import Godot node types and does not know a
> renderer exists.**

Everything under `core/` is plain data and functions, runnable headless with no scene tree.
Everything under `game/` is Godot scenes that *display* what `core/` decided.

```
input → intent → Command → Rules.validate() → Rules.apply() → [BattleEvent] → view animates
```

**The view never computes an outcome.** If a shell is in flight for 400 ms, the damage was already
decided before it left the barrel.

**Determinism.** One `RandomNumberGenerator`, seeded per match and stored in `BattleState`. Every
roll goes through `Rules.roll()`. **Never call global `randi()` / `randf()` anywhere in `core/`.**

**Known debt:** events are not filtered per observer. Harmless in hot-seat; online would have to
build that filter in `core/`, not in the view.

---

## 7. Agent Team workflow

**Primary mode: work in Agent Team mode.** Spawn child agents for implementation, research,
verification and other separable subtasks. Keep the main context focused on analyzing child-agent
results, making decisions, integrating outputs and validating the final state.

| task | model |
| --- | --- |
| Simple, mechanical work | Sonnet |
| Complex reasoning, architecture, tricky implementation | Opus |
| Image generation and visual asset work | Agy |
| Cross-model review and independent verification | Agy |

- Give every child agent a discrete subtask with clear inputs, outputs and acceptance criteria.
- **Every implementation gets a review pass by a separate agent**, rotated across reviewers. An
  implementer's own report of its work is not a review, however detailed.
- **A visual implementer judges its own frames first.** After every render it opens the frames
  at full size, checks each claim against them at both zooms, and fixes what is plainly wrong
  before anything goes to `visual-critic`.
- Use separate worktrees/branches when several child agents modify the repo in parallel, and
  **never commit in a tree where a child agent is working.**
- Ask child agents to report concise findings, changed files, validation commands and blockers.
- Do not let child agents make final product/design calls; the main context decides, owns
  integration, final validation and any user-facing summary.

---

## 8. Rendering and mobile budget → [details](docs/art-direction.md)

Fixed perspective rig, ~45° yaw, pitch easing with zoom, pan and clamped zoom only. **Undersides
are never seen and backs rarely are** — judge every asset from that angle.

**The tile grid exists only in the rules.** Ground, rivers, roads and surface boundaries are drawn
as natural shapes that ignore cell edges; a tile may mix water, bank and grass. One limit keeps the
picture honest: every cell must still visibly carry its own terrain kind, since each kind changes a
movement number, and visual water stays ≥ 0.3 tile from any land-cell centre, where units stand. Height is cosmetic and touches no rule. World scale: 1 tile ≈ 8 m — size every
texture and effect from real metres.

Budget on a mid-range phone at 60 fps: **under ~100 draw calls and ~150k triangles on screen.**
Bake static terrain lighting. One directional light: it casts real shadows from units on every
map and from the board's buildings on sunny maps; vehicles also add a hull-sized contact shadow on
every map, centred under the hull when overcast, and each standing soldier a small soft one under
his feet; forest shadows are baked, and under River's overcast the
light's shadows are faint and blurred
([details](docs/art-direction.md#rendering-and-mobile-budget)). No SSAO, no SSR, no volumetric
fog. **Persistent battle scars** — wrecks, the scorch under them, lingering smoke, ruts — are the
cheapest atmosphere in the game and double as information.

Turn-based means the screen is usually static: enable low-processor mode and drop the frame rate
hard when nothing is animating. Battery life is a feature for a game passed between people.

3D asset generation, poly budgets and the GLB pipeline are covered by the **`asset-manager`
skill** — read it before generating anything. Editing an existing mesh — scale, origin, facing,
decimation, baking — is the **`3d-modelling` skill**; it carries the world-scale numbers an asset
must hit (one tile = 1.0 unit, ground at `y = 0`, front along `−Z`).

---

## 9. Conventions

- Typed GDScript everywhere: `var hp: int = 0`, `func fire(target: Unit) -> Array[BattleEvent]:`.
- `snake_case` files and members, `PascalCase` for `class_name`.
- No `get_node("../../Foo")` path strings in gameplay code; wire dependencies explicitly.
- Rules never run in `_process`. If gameplay logic is in a frame callback, it is in the wrong file.
- Signals go view-ward only. `core/` returns events; it does not emit Godot signals.
- UI: tap targets ≥ 48 dp, respect notch/safe areas, every rule-relevant number visible somewhere —
  except AP and ground state, which the movement zones carry (§3.2, §3.12).
- Localisation from day one: Ukrainian and English, no hard-coded display strings.
- Comments explain **why**, not what, and are written in Ukrainian in `core/`.
- Tests are required for anything in `core/`. The damage table gets golden tests; the roster gets
  a structural test for `front >= side >= rear`.

---

## 10. Before you build something

- If it changes a number a player can be killed by, it belongs in `core/` and it needs a test.
- If the rule cannot be shown in the UI, reconsider the rule.
- If it is ambiguous, check the reference (§4) before inventing.
- If it is a new mechanic rather than a listed one, ask first — the combat model is small on
  purpose and every addition has to earn its place against the two movement zones.
