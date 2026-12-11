# Art direction

The detail behind the setting note in §2 and all of §8 of CLAUDE.md — what the game looks like, and what it may cost to draw.

[back to CLAUDE.md](../CLAUDE.md)

## Setting — fixed

**Near-future conventional war, roughly the 2030s, between fictional states.** Decided ahead of
asset generation, which is the deadline that mattered: the setting drives every model prompt,
every material, and the whole lighting and audio brief.

It follows the rules rather than leading them. The drone strike ([§3.9](rules/units.md)) is already load-bearing —
it is one corner of the matchup triangle — and a contemporary setting simply *has* drones. The
alternative was a mid-century setting with a weapon that does not belong to it, which is a rule
bent to fit a mood; here the mood fits the rules.

What this fixes, concretely:

- **Materials:** modern composite and appliqué armour, slat cages, rubber-padded tracks, thermal
  optics, antenna clusters. Not riveted plate.
- **Palette:** low-saturation greys, greens and tans; each national set's vehicles in one plain
  tone, no camouflage pattern.
  Dust, rain and mud are the only things that dirty a vehicle.
- **Light and audio:** per-map daylight (see below), turbine and diesel notes, radio chatter as
  texture rather than language.
- **Countryside:** contemporary Eastern-European — brick and plaster houses under metal or
  fibre-cement roofs, farm hangars, silos, concrete fences and poles, modern bridges.
  **Nothing medieval or old-world:** no stone-arch bridges, no slate-and-fieldstone cottages.
  Panel blocks are urban and stay off the village maps.
- **Infantry:** plate carriers, ballistic helmets, optics on rifles.

**Vehicles follow real contemporary designs under altered names**: a player recognises the
family, but no model carries its real designation. **No real army, flag or insignia** anywhere in
code, data, UI or assets. Each player's set comes from one country's family — never a mix — and
wheels and tracks turn when a vehicle moves.
Era-neutrality in the *rules* also stands — nothing in `core/` encodes a period, and the unit
class names in [§3.6](rules/units.md) remain role labels. The setting is an art-direction decision, not a rules one.

## Maps: season, sky and two characters

Each map has its own season and sky, and the sky decides the light:

| map | season and sky | light and shadows |
| --- | --- | --- |
| River | late autumn, overcast, rain | soft diffuse light, faint blurred shadows, high cool ambient, bare broadleaf |
| Crossroads | late summer, sunny, dry | strong warm low sun, strong soft-edged shadows, sky-blue ambient, full leaf |
| Ridge | early autumn, clear | bright sun higher up, soft light shadows, yellow-orange birch and oak |

The season never contradicts the map's ground state (§3.12): snow needs `FROZEN`, rain needs a
wet ground state. Deciduous trees and grass come in three seasonal variants; pine serves every map.

**The two halves of a map differ in character and are fair only by numbers.** Rules-relevant
layout is balanced by the pace and terrain-count tests in `tests/game/test_maps.gd`; the scenery
(field and forest sub-types, props, bridge designs, the ring beyond the board) differs per half.
A 180° copy reads like a chessboard.

**Land use follows how the country is really farmed**, never noise. Ploughed land is a man-made
rectangle reached by a road or track; it keeps at least one cell of meadow from water, marsh and
houses and never lies on a hill. Floodplains and riverbanks are meadow and reed, hamlets sit on
roads with gardens and orchards around them, woods take hills, poor ground and field edges. Format and examples: [`tools/maps/README.md`](../tools/maps/README.md).

**Fields are nearly level** — meadow and ploughed land rise and fall by a few decimetres within a
cell, on the board and in the ring alike. Relief belongs to hills, banks and woods; a rolling
field reads as dark swells that look like shadows with no source.

## Rendering and mobile budget

The camera is a fixed perspective rig, roughly 45° yaw, with pitch easing from 55° zoomed out to
38° zoomed in (`IsoCameraRig.pitch_for`). Pan and clamped zoom
only; no free rotation (90° snaps are acceptable if playtests ask for them). Because the angle is
fixed, **undersides are never seen and backs rarely are** — judge every asset from that angle.

Budget on a mid-range phone at 60 fps: under ~100 draw calls and ~150k triangles on screen.

Techniques that buy atmosphere cheaply here:

- **Bake** static terrain lighting. One directional light casts every real shadow, set per map in
  `game/battle/look/*.tres`:
  - **Sunny maps** (Crossroads, Ridge): a 2° sun disc, so a shadow's edge softens with distance
    from its caster. Crossroads keeps full shadow opacity; Ridge's shadows are light (opacity 0.3),
    so the ground in shadow stays readable. Units and the board's buildings cast through the light;
    ruins, boulders and blocks lay a contact patch stretched along the sun, and fences, poles and
    other small props cast nothing. Units also get a contact shadow under the hull (0.6; 0.78 on Ridge, whose sun shadow is lighter), centred under the hull on every map and weaker on asphalt, or they float: Ridge's light sun shadow falls to the side, and a patch shifted along it would leave the ground under the unit bare.
  - **River** (overcast): shadow opacity 0.35 with a wide blur — a faint smudge, as under cloud.
    Only units cast through the light, and every unit also gets the contact shadow (0.78), centred under the hull because overcast light has no direction: it reads as ambient occlusion and keeps the hull from floating. Over water the shadow is halved, so an overhanging hull leaves a thin band rather than a stain on the sheet.
  - Trees never cast through the light: the forest's shadow is baked onto the ground in the map's
    sun direction, and lone trees and bushes lay a shade patch under them, stretched along the sun on
    sunny maps.
- Time of day is a **per-map baked preset**, not a dynamic cycle.
- Weather = particles + a screen overlay + a wind parameter on foliage shaders + an audio bed.
- Skip volumetric fog. A depth-based fog gradient reads nearly as well and costs almost nothing.
- Wetness is a material parameter (roughness + normal blend) driven by the weather controller.
  Puddles collect only where water would stand: on dirt tracks, in hollows and on flat ground,
  never on a hill slope and never on a riverbank, where they read as a mistake, not as rain.
  Smoke drifts with the same wind that slants the rain, so a column never leans against it.
  Wave size on open water follows the map's weather: River's rain and wind give the full ripple,
  the calm sunny maps a fraction of it.
- Post-processing: a colour-grade LUT, light vignette, minimal grain. **No SSAO, no SSR.**
- **Persistent battle scars.** Wrecks block for a few turns, then their burnt scorch stays. Smoke columns linger for several turns. Mud ruts
  accumulate. There are no craters: units are the only targets, and the one battle mark on the
  ground is the scorch under a destroyed vehicle. This is the cheapest atmosphere in the game and it doubles as information:
  the map should tell you where the fighting has been.

Turn-based means the screen is usually static — enable low-processor mode and drop the frame rate
hard when nothing is animating. Battery life is a feature for a game passed between people.

## Unit models

The contract between the asset side and `game/battle/unit_silhouettes.gd`. A type with no file
falls back to the box placeholder, so a model may land one type at a time.

- **Path** `res://assets/units/<slug>.glb`, by type id: 0 `rifle_soldier`, 1 `assault_soldier`,
  2 `armoured_car`, 3 `troop_carrier`, 4 `scout_car`, 5 `medium_tank`, 6 `tank_destroyer`,
  7 `light_tank`, 8 `heavy_tank`, 9 `field_gun`, 10 `howitzer`, 11 `engineer_vehicle`.
- **Soldiers.** A squad's four slots are fixed in the world, not in the squad's frame: the camera
  never turns, so they stand in a row across the camera's view, 0.76 m apart, zigzagging 0.36–0.48 m
  towards and away from it, and only the figures turn to the squad's facing, step by 45° as the
  squad turns or walks round a bend, never snapping at the end of a move. No facing can then put
  two soldiers one behind another along the view; any two stand at least 0.6 m apart across the
  screen at all 8 facings. Each squad takes one of 8 fixed layouts (the slots shuffled between the
  figures, each shifted up to 0.06 m across and 0.24 m along the view and turned up to 20°), picked
  once per unit, so survivors do not jump when a figure falls and squads are not all the same row.
  `rifle_soldier` is the plain soldier; `rifle_soldier_crouch` is the same man crouched (1.42 m),
  on slots 1 and 3, so a squad does not stand in one pose; `assault_soldier` is the plain soldier
  with the drone launch tube (1.52 × 0.19 m, faded sand composite (150, 142, 100) with dark olive
  end caps, the lightest kit on the figure and its mark from afar; on the back, 0.1 m off to one
  side and leaning 12°, bottom at hip height, top 0.6 m above the helmet); the fallen are three
  separate meshes —
  `rifle_soldier_body` on his side with knees bent and an arm under the torso,
  `rifle_soldier_body_prone` face down, `rifle_soldier_body_back` on his back — each with the rifle on
  the ground beside him, and each body takes one of them by its seed. All six come out of one run
  of `tools/blender/units/figure.py` (units.json `rifle_soldier.figure`) on the same atlas layout: a squad mixes the standing poses and the tube
  under one material in one draw call, and the fallen of a national set are one `MultiMesh` per pose
  under a copy of the plain soldier's material with the shader uniform `fallen`. An assault squad carries
  as many tubes as it has drones left (0–2, public by §3.9), on its first standing slots, which
  fall last; the rest are plain figures, so at 0 drones it looks like a rifle squad, which by then
  it is. The remaining count also shows as a small munition pictogram with one pip per drone,
  centred above the squad's HP number, which keeps the shared size and place of every unit's
  number; it never overlaps its own bar or number, nor the bars, numbers, figures or pictograms of
  the eight neighbouring tiles. It is sized with the bar in world units (0.42 tile wide; each pip
  at least 3 × 3 px with a 2 px gap at the farthest zoom) and drawn over everything, as the bar
  is, so a faded crown never hides it.
- **The fallen** are the same cloth, darker and matte: hue within 5° of the living, chroma at
  least half of theirs relative to lightness (C/L*, since a darker body cannot carry the same
  absolute chroma), a touch of warm mud, never ash grey and never a greener second uniform, under
  every sky. Under a clear sky faces turned to the sky are dimmed to 0.8 and a weak fill lifts the
  shaded side out of black. Under overcast (River) the light is even and the wet ploughland dark
  and grey, so the body keeps its own values: lighter darkening, a warmer khaki, tops not dimmed,
  so a body does not read as a grey clod or as moss. The shading inside a body spans at least
  10 L* at both zooms; the median body no lighter than the ground under it plus 2 L*. Specular at
  most 0.1, roughness 1.0. A faint elongated contact patch lies under each torso. A figure that
  falls tips over about its feet in 0.2 s, sliding meanwhile to where its body lies and turning
  along it, so the body appears where the fall ended and stays there all match. Each body lies
  around the tile's centre, 1.6–3.2 m out and up to 40° off its own slot's direction (one body of
  a destroyed squad on the edge of its scorch), with a fixed seeded shift of up to 0.3 m and turn,
  its long axis at least 35° off the camera's view (along it, a body foreshortens into a standing
  shape). It keeps at least 0.3 m of bare ground between itself and the feet of every soldier
  still standing on the tile, on a bridge too: when the seeded spot is too close, the body moves
  round the tile or further out. Next to water no corner of a body passes 0.3 tile from the cell's
  centre, where visible water may begin. On a bridge the bodies lie at deck height through the
  deck, neither a parade nor a single file down its middle: most lie across it within 3° of
  square, one along it (80–90°; two along it no longer fit the tile with these gaps), one head the
  other way; each sits 0.5–1 m to one side of the deck's axis and one against a railing, always
  inside the railings (the narrowest roadway is 0.46 tile); the gaps between neighbours' visible
  edges are 0.22, 0.45 and 0.9 m in a seeded order, so next gaps differ at least twofold and no
  head touches the next torso, and the row stays within its tile. With soldiers still standing
  on the bridge, or bodies already lying on that tile, each new body moves to the nearest spot on
  the deck that keeps clear of both, preferably on the other side of the deck from the body before
  it, and the bodies of one hit still do not form a file. Measured on each body's visible centre
  (the mesh sits about 0.27 m off its pivot towards the rifle): two bodies span at least 0.35 of the
  clear deck width; three span as much with one in each outer third, and the spacings between
  neighbours along the deck differ by at least 30 %. Earlier bodies never move for later ones;
  when the deck has no free spot left, the new body takes the one it overlaps least. Anywhere, a
  body avoids lying where it would read as a smudge behind standing soldiers seen from the
  camera: its centre right behind one of them, or both its head and feet behind them; next to
  water that is a preference, not a rule.
- **Contact under soldiers.** Each standing soldier has his own contact shadow, a 0.9 m quad
  (about 0.6 m of visible core) under his feet at a fixed opacity of 0.39 under overcast and 0.65
  of that under sun, where he also casts a real shadow: the ground under him drops 5–10 L*, never
  more than about 15 and never to black.
- **Walk cycle.** The walking files, `rifle_soldier.glb` and `assault_soldier.glb` of every set,
  carry four glTF morph targets on their one primitive, `walk0`..`walk3`, evenly spaced over one
  gait cycle (two steps): `walk0` left heel strike, `walk1` left mid-stance with the right leg
  swinging through (knee bent, foot lifted), `walk2` right heel strike, `walk3` the mirror of
  `walk1`. A target holds POSITION deltas only, in the figure's model space (1.8 m = 0.225, front
  −Z, X to the figure's right); the normals stay the rest ones. Only the legs bend, at hip, knee
  and ankle, from textbook gait angles: hip +25° to −10° (× 0.85 in sets 0 and 1, whose legs
  would otherwise drop the figure more than 5 cm at heel strike), knee 5° at heel strike and 60° in
  the swing. Every key stands on the ground: at heel strike the striking heel and the trailing toe
  are both down (the trailing knee bends until they are), at mid-stance the stance foot, and the
  swing foot is lifted 9–14 cm. The pelvis follows the legs, so torso, arms, hands, rifle and tube
  move only with one vertical shift of the whole figure per key, at most 5 cm: down 2.6–4.8 cm at
  heel strike, within about 1 cm of the rest height at mid-stance. Hands and pouches fused to a
  thigh stay with the body. One gait cycle covers a stride (the feet's fore-and-aft gap at both heel
  strikes) of 0.166 units in set 0, 0.173 in set 1 and 0.175 in set 2. The rest mesh is the
  standing figure byte for byte: `tools/blender/units/walk.py` appends the targets to the exported
  GLB (`figure.py` runs it after its export). `walk.py --check <unit>` compares the base
  primitive, material and atlas with the GLBs of the commit before the walk came in, and checks
  ground contact, alternating legs, the lifted swing foot and the rigid upper body; `--selftest`
  shows each of those rules failing on keys broken the way it guards against. The crouch, the
  kneel and the fallen carry no targets. Godot 4.7 imports a target as a blend shape whose array
  holds absolute positions (base plus delta), aligned to the imported surface's own vertex order,
  which is not the GLB's: the delta of vertex `i` is the blend shape's `ARRAY_VERTEX[i]` minus
  the surface's.
- **Walking at runtime.** A set whose plain soldier has no `walk0`–`walk3` targets does not walk at
  all (its crouchers stay crouched). There is no skeleton and no extra draw call. On load
  `UnitSilhouettes` finds the targets by name and keeps their deltas with the mesh (delta = key −
  base, read from Godot's own arrays as the walk cycle above says); a key whose vertex count differs
  from the base is an error. A squad's or gun crew's walking mesh carries each vertex's four keys in
  `CUSTOM0`–`CUSTOM2` (RGBA float, 4 × xyz in a row: key 0 = `CUSTOM0.xyz`, key 1 = `CUSTOM0.w` +
  `CUSTOM1.xy`, key 2 = `CUSTOM1.zw` + `CUSTOM2.x`, key 3 = `CUSTOM2.yzw`), turned with the figure
  like its normals, and in `CUSTOM3` (RGBA float) the slot's phase offset, its cadence and the
  figure's ground point (x, z in the mesh). The keys stay full floats (258 KB a face): with half
  floats (`RGBA_HALF`) `gl_compatibility` scatters the walking figures' vertices, although Mobile
  draws them right. The mesh's bounds grow by the longest key times 1.25 (the uniform Catmull-Rom
  overshoot: weights −1/16, 9/16, 9/16, −1/16 at mid-segment) plus the chord of the 22.5° turn about
  the figure's ground point (2 sin 11.25° × the farthest vertex), so neither a striding foot nor a
  turning figure is culled. The offsets are `UnitSilhouettes.WALK_PHASE` (0, 0.625, 0.25, 0.875; a
  gun crew takes slots 0 and 2, a quarter cycle apart) and the cadences `WALK_CADENCE` (1.03, 1.01,
  0.99, 0.97), so the phase pattern drifts and does not read as drill, yet over the longest squad
  move (3 tiles, 3.75 cycles) no two slots come within 0.100 of a cycle of walking in step or within
  0.050 of mirror step, while slots 0 and 3 drift 0.225 apart. `unit_model.gdshader` blends the keys
  cyclically (Catmull-Rom) at phase `walk_cycle × cadence + offset` and adds them times the `walk`
  instance uniform. `UnitView` counts `walk_cycle` from 0 at each move start: travel divided by
  `walk_stride` (`WALK_STRIDE`, 0.8 tile per cycle) and by `Engine.time_scale`, so the accelerated
  replay steps as often per real second as a normal move. Above `WALK_FADE_FROM` (2.5×, never below
  `BattleScreen.REPLAY_SPEED`, a test ties the two) the amplitude fades, to 0 at 8×: the tap-to-skip replay (20×) would otherwise
  strobe. At 0.8 a squad on the march makes about 2.1 cycles (4 steps) a second and a gun crew about
  1. The cycle without foot skating is 0.17–0.18 tile, about 10 cycles a second at
  `MOVE_TIME_SCALE`, which flickers, so the feet skate. `walk` is the share of cruise speed,
  following the move's acceleration and braking; it is exactly 0 when the move ends, and every new
  move, an empty one included, starts from rest. At fast-forward (`WALK_FADE_TO` and faster) a move
  stays on the rest mesh, since its amplitude would be 0 anyway. While walking, every figure stands:
  the crouched slots and the crew's kneeler take the plain soldier. Every figure faces the move with
  no per-slot turn. A merged mesh turns its figures only in 45° steps (one mesh per facing), so on a
  walking mesh the shader turns each figure about its ground point by the rest of the node's angle
  (`walk_turn`, set by `UnitView._hold_slots`, at most 22.5°): the figures turn smoothly on route
  corners and in the in-place turn before a move, and the legs do not jump at a step. A rest mesh
  still turns in steps. When the move ends the unit is back on the very same rest mesh, which has no
  walk channels. A squad's walking meshes are built one a frame after its rest meshes, the current
  facing first, so a casualty or a drone launch costs no more than without walking. Vehicles and
  rest meshes carry no walk channels and never get `walk`, and `UnitView` sets a non-zero `walk`
  only on a node whose mesh carries the channels. The shader reads `CUSTOM` only inside `if (walk >
  0.0 || walk_turn != 0.0)`, so no mesh without the channels has them read; `gl_compatibility` does
  not guarantee zeros for a missing attribute. A rest frame is pixel-identical to the shader without
  walking on Mobile and `gl_compatibility`.
- **Soldier tones.** Slot 0's cloth is plain olive, uniform and helmet (153, 147, 93), plate
  carrier (118, 113, 61), up-facing cloth at 0.7 (no hot helmets and shoulders), roughness 0.95
  and a weak specular (0.2), gloves, boots and rifle dark: a middle-value olive that renders at
  hue 95° or more on Crossroads and 100–112° on Ridge and River, within 8° of the set's tank on
  every map, and the brightest tenth of the cloth no lighter than L* 64. The contrast gate at
  the farthest zoom is the rule (`unit_contrast_gate.py`, whole squad as it starts a match, top
  ΔE ≥ 14.5); the closest zoom (`--zoom 6`) is advisory. A set's soldiers drop in through the same path
  (`set<N>/rifle_soldier.glb`, `set<N>/rifle_soldier_crouch.glb`, `set<N>/assault_soldier.glb` and
  `set<N>/rifle_soldier_body.glb` with its `_prone` and `_back` poses, with their `_SET_SPECS` rows).
  Sets 1 and 2 follow the same targets against their own tanks, in their own paint family and with
  their own figure (units.json `set1_rifle_soldier`, `set2_rifle_soldier`; the build writes to
  `assets/units/set<N>/`), except for the departures named below. Set 1: cloth and helmet (129,
  142, 91), carrier (82, 94, 55), tube (138, 152, 90), up-facing cloth at 0.7, no baked occlusion
  darkening (`ao_gain` 0) and dark camouflage patches on the cloth (`camo`) to break the flat
  tone; the rifle is found by value (`gun_v` 0.09), as it is darker than any cloth. It renders as
  a sage field green, hue 111–129 against its tank's 102–139, chroma 19–28 against the tank's
  8–16. Set 2: cloth (170, 143, 96), helmet (153, 129, 86, a tenth darker than the cloth so it
  reads as a separate shell), carrier (70, 56, 40), tube (168, 144, 100), up-facing cloth at 0.9.
  Its rifle is the colour of its cloth, so it is found by position (`rifle_capsule_m`) and carried
  across the chest at low ready (`rifle_pose`), so that it is never edge-on behind the torso at
  the start facing. Its helmet crown is pressed flat, its rim drawn in and an inset ring raised on
  the head plate (`crown_cap_m`, `crown_rim_m`, `crown_ring`), so the night-vision mount does not
  make a point and the plate reads as a shell. Its second pose is a kneel (one knee down, 1.44 m)
  where set 0's is a crouch. The fallen of both sets carry a tint in
  `UnitSilhouettes.FALLEN_TINT`. Set 2's are lifted by 1.08, which keeps their median at the
  ground's value minus 1.4 L* on Crossroads and minus 2.4 L* on River (a higher lift pushes sunny
  bodies past the ground + 2 L*). Set 1's are tinted a little cooler, because the warm tint of mud
  turns a green cloth's hue off the living. The tubes of sets 1 and 2 are shaded across their side
  in four steps; set 0's is one flat tone. The figures differ from set 0's at the closest zoom by
  helmet (set 1 low and rounded with goggles, set 2 high-cut with a darker shell), carrier and
  tone; at the farthest zoom the HP bar carries the side.

  **Departures from the soldier targets above, named and accepted.**
  1. Set 1 on Ridge, farthest-zoom gate (the rule is ΔE ≥ 14.5). The squad's tightest place must
  not fall below 10.1 for the rifle squad and 12.3 for the assault squad. Ridge's meadow is yellow
  (hue about 95) and set 1's sage green is the paint that keeps the squad reading as the same army
  as its tanks; a greener or lighter cloth passes the number and reads as plastic or pale
  (measured: a cloth of (122, 144, 75) passes at 15.7 and renders at chroma 30–36 against the
  tank's 8–16). On this one map the squad is judged on the real frame with its HP bar, which
  locates it. Every other set and every other map passes the rule.
  2. Set 1 on Ridge, brightest tenth of the cloth (the target is L* 64). The figure-masked p90 at
  the closest zoom is 64.5 for the rifle squad and 65.3 for the assault squad: 0.5 and 1.3 over.
  Accepted because the sage cloth reads as field green on the frames, and lowering it fails the
  gate floor above.
  3. Set 2 on Crossroads and Ridge, brightest tenth of the cloth. The figure-masked p90 at the
  closest zoom is 67.9 and 68.0 on Crossroads and 69.0 and 70.3 on Ridge (rifle and assault
  squads), 4 to 6 over. Accepted because the sand cloth reads as warm sand, not white, and a
  darker cloth fails the Ridge gate (the set passes it at 15.1 and 15.9). River is inside the
  target.
- **One mesh, one primitive, one material**, node transforms applied (a leftover transform is
  baked in on load, but a rotation off the X axis would misplace the wheel axles). Base colour
  texture, optional normal and glTF metallicRoughness (roughness in G, metallic in B), ≤ 1024 px.
  The same texture carries baked occlusion in R (white if none): the unit shader scales the
  specular by it, so seams and recesses do not catch the sky.
- **Painted metal, not plastic:** matte paint (roughness ~0.74 with ±0.06 over metres), a satin
  band 10–12 cm wide (~0.5) on rubbed convex edges that face up, half-gloss oil patches at deck
  level at the rear; bare steel (metallic 1) only where paint is worn through on edge lines,
  never on whole patches, and
  polished steel (0.8) on track pins and sprocket teeth. Chips under ~7 cm vanish in the
  mips even at the closest zoom (the atlas is ~1 cm per texel), so wear is sized in bands, not
  specks. No gloss on large flat faces: under River's back light it reads as a tin can.
  `tools/blender/units/paint.py` knobs: `paint_rough`, `rough_var`, `edge_polish`, `bare_rough`,
  `bare_metal`, `bare_c`, `oil_dark`, `oil_gloss`, `normal_gain`, `pin_metal`.
- **Scale and axes:** 1 tile = 1.0 unit = 8 m. Origin bottom-centre, lowest vertex at y = 0, front
  along −Z. A vehicle's hull footprint matches `_SPECS.hull` X/Z and its barrel tip lands at
  `UnitSilhouettes.muzzle()`, because muzzle flashes, wrecks and contact shadows read those
  numbers, not the mesh. A soldier is 1.8 m = 0.225 units tall, feet at y = 0.
- **COLOR_0** (RGBA, black elsewhere): **R** = 0 everywhere — units carry no team colour; the side is
  shown by the HP bar fill, and units are told apart by shape. **G** = track tread faces. **B** = wheel faces that rotate; their alpha is
  half the wheel's spin rate relative to the road wheels: the model's road-wheel radius / (2 × its
  own radius), the road-wheel radius being what `_SPECS.wheel` matches within 0.002. 0.5 on road
  wheels, above 0.5 on a smaller sprocket or idler and below it on a larger one (the heavy tank's
  sprocket), so every wheel keeps pace with the track.
- **UV2** (TEXCOORD_1 as Godot reads it): on track faces u = arc length along the track loop in
  model units, v = 0..1 across the track; on wheel faces (centre_y, centre_z) of that wheel's
  axle in model units; (0, 0) elsewhere.
- **Tread strip:** the base colour atlas (and the normal and ORM maps, if any) reserves its top
  1/16 — Godot UV v in [0, 0.0625], full width — for exactly one tread period of 0.25 model units
  (2 m of track), tiling horizontally. Track faces ignore UV0 and sample
  `vec2(fract((UV2.x + travel) / 0.25), UV2.y * 0.0625)` (`TREAD_PERIOD`, `TREAD_STRIP` in
  `unit_model.gdshader`), so as the vehicle moves the pattern slides towards decreasing u: run u
  from front to rear along the top of the loop for the top run to move forwards. One tile is
  exactly four periods, so the pattern always rests at the same phase after a move.
- **Wheels:** driving forwards turns a wheel about X through its axle by travel / radius, top
  moving towards −Z. The radius is `_SPECS.wheel` per type, the model's road-wheel radius —
  default 0.06 (0.5 m); tanks: medium 0.043, tank destroyer 0.041, light 0.038, heavy 0.039.
- **Wheeled vehicles** (armoured car, troop carrier, scout car) have no track part. The build cuts the
  source's fused tyres (`units.json` `gear.kind: "wheels"`, the axle discs) and adds one procedural tyre
  per axle and side: a barrel of the axle radius, a sloping sidewall, a flat painted hub. Every tyre face
  is COLOR_0 B = 1 with alpha 0.5 (one tyre radius, which is `_SPECS.wheel`: 0.083, 0.075, 0.061); the
  tyre is rubber, never body paint, and its sidewall carries lugs so a turning wheel reads at 100 px.
  The gun is a roof mount inside the hull outline, so `UnitSilhouettes.muzzle()` is a point above the
  roof, and the hull row (`hull` x, z) is the overall width and length with tyres.
- **Import settings** (`<slug>.glb.import`; `test_unit_silhouettes.gd` checks only the first four —
  `force_disable_compression` true, `generate_lods` false, `create_shadow_meshes` false,
  `light_baking` not 2 — the rest are set by hand):
  `meshes/force_disable_compression=true` (compression quantises UV2), `meshes/generate_lods=false`
  (import LODs rewrite the vertex data and the runtime merge would drop them; the game builds its own,
  see **Drawing**),
  `meshes/create_shadow_meshes=false` (the game merges the mesh and drops both anyway),
  `meshes/light_baking=1` (2 regenerates UV2 and erases tracks and wheels),
  `meshes/ensure_tangents=true` for the normal map, `gltf/embedded_image_handling=1` (textures
  extracted next to the file) and `import_script/path="res://tools/prop_import.gd"`, which sets
  specular 0.3 like the props; the unit shader copies the imported material's specular, roughness,
  metallic and textures. The extracted textures import VRAM-compressed (`compress/mode=2`; the
  normal map with `compress/normal_map=1`, the ORM with `2`): 2.7 MiB a tank against 16 lossless,
  no visible change at the closest zoom. After editing `compress/mode` in an `.import` by hand,
  check that the `[remap]` section shows `vram_texture: true`; the albedo once kept its old
  import until its `.godot/imported/<texture>*` files were deleted.
- **Drawing:** one mesh and one material per type, shared by every owner and painted the same for
  all of them; the distance travelled is a per-node `instance uniform`, so a unit stays one draw call. They work on
  both the Mobile renderer and `gl_compatibility`. A wreck is the same mesh under the burnt
  material, sunk by `HULL_SAG`; its barrel does not droop, since the mesh is one piece.
  `UnitSilhouettes` gives a model up to two coarser levels (LODs) when it loads it, switched in by
  Godot's mesh LOD once a tile spans less than about 91 and 67 pixels on screen (zoom 10 and 13.5 at
  the centre of a 900-pixel-high frame), so a unit in the middle of the screen at zoom 6–8 draws the
  full mesh. A level is only another index set over the same vertex buffer, so the COLOR_0 masks and
  UV2 axles that turn wheels and scroll tracks are untouched, and merged squads, gun crews and wrecks
  carry the levels of the models they are made of. The simplification never crosses a UV seam of the
  atlas or a hard edge (copies whose normals differ by more than 30° are not welded): a triangle with
  corners on two islands pulls the texels between them across its face, and one folded over a bend
  (roof to casemate side) lights up like a pillow and loses the edge. Road wheels, tracks and tyres
  (COLOR_0 wheel and track masks), barrels and roof guns stay whole on every level. Each level takes,
  of the simplifier's candidates that pass every check, the one nearest its target share. A candidate
  fails if it moves an edge of the model by more than 8 cm, takes more than half the area of any
  island from 0.064 m² (0.001 tile²) up (a strut, a trail, a shield), joins two islands, or has more
  than 0.002 tile² of triangles whose corner normal turns further from the face than anywhere in the
  full mesh. With no passing candidate the model keeps the full mesh: only 8 of the 36 vehicle and gun
  files have levels (63–84 % of the triangles), the infantry figures nearly all. Every unit model of
  the match, the gun's travel pose and the squad and crew figures included, loads with its levels at
  battle start and on Continue, so a unit first seen mid-turn no longer loads a model or builds levels
  then; its view still merges the squad facings, the crew mesh and the materials on first sight. Fallen
  bodies load mid-turn and therefore get no levels.

## Props

- **Realistic, never cartoon or toy-like:** real proportions and materials, weathering. Flat
  faces, blob trees and boxes with painted windows fail.
- **Detail matches the screen**, 7 cm/px at the closest zoom and 22 cm/px at the farthest: a
  feature under ~15 cm is texture or nothing; a feature of ~0.5 m or more that changes the
  silhouette from above is geometry. Textures sit at 1.5–3 cm per texel. Check every asset at both
  zooms: no blur close, no shimmer far.
- **Props add no rule.** A structure stands only on `BUILDING` cells and fits a whole number of
  tiles, so no unit ever stands inside a neighbour's wall. Ruins stand on `RUBBLE` and are mostly
  half-destroyed: a standing wall or two reads as a ruin from above, a flat heap reads as noise.
  Small props (fences, bales, poles, trailers, blocks) sit near cell edges on passable cells; a
  vehicle that enters the cell crushes them and the debris stays as a scar, infantry passes them by.
  Power poles, fences and gates are the exception: the vehicle's hull knocks them over, they fall
  away from it (never across a unit or a building), break into real pieces with dust and debris
  of their material, and then disappear — a pole takes its wires with it. Only what the hull
  actually reaches breaks; the rest of a fence run stays standing.
- **Props never hide a rule.** Fences and other low props draw under the movement-zone contours,
  which always read on top (§3.13).
- **Wet maps wet the props too:** on River walls darken and roofs take on a wet sheen, or the
  buildings look dry in the rain.
- **Placed as a real village would be.** The layout of each map is authored, not scattered cell
  by cell: power lines run beside the roads across the board and on through the ring to its outer
  edge, so no line visibly starts or ends. Lines are straight runs on the map axes that turn only at
  right angles, with a pole at every corner; they never follow the curve of a road. Only a drop to a
  house may run at another angle. One transformer feeds each settlement. Every settlement keeps a 0.4 kV line on the verge of its main street, running from
  the transformer to the last pole in front of a house. A house gets a drop under its eaves only
  where a street pole reaches it with a short straight span (≤ 16 m) that keeps off gardens and a
  neighbour's yard; a drop may cross the street only square to it (within 25°) and no longer than
  14 m, and never points straight along the view (it reads as a vertical stroke) — then it takes another
  wall facing the pole. Poles stand at least 1.6 m outside a yard's fence line, never in a gate opening or next to a
  hay bale; a 0.4 kV span keeps off yards, gardens and forest (a wire coming out from under the canopy
  reads as from nowhere) and must not read from the camera as hanging over a building (checked at the zoom-11 pitch, the lowest that keeps every settlement powered; chimneys at the lowest pitch)
  (wall, eaves, roof, chimney) — a drop only over its own wall, never its roof, and it ends clear of
  the chimney; gardens, yards and asphalt are judged on the ground, as seen from above; it hangs at least 6 m above the
  ground and over asphalt runs only square across the road, to a pole set opposite, never along the
  inside of a bend. A
  street pole carries at most three spans; a transformer pole its two 10 kV spans plus at most two
  0.4 kV. The three bare 10 kV wires are fainter each, so the trunk reads no darker than a village
  cable. No pole is added just to reach a house, and about one reachable house in three in each
  settlement is left without a drop, so neighbours are never all wired and the village does not
  turn into a web. Wires are a thin, half-transparent
  grey-olive close to the ground tone, still readable as a line at play zoom. Never a lone pole, a
  wire over a roof or a line from nowhere; a yard is a house facing the road, a garden of tilled rows
  behind it, a shed, and one fence around them with a gate to the road; bales and trailers stand
  at field edges or by a shed, never on a garden or the road; nothing hangs over a bank or stands
  within ~0.4 tile of water; bridge ends meet the banks. Every building stands on a levelled pad
  cut into the slope uphill and built up downhill, never sunk to the windows or raised on a plinth.
  Heights are real: a 0.4 kV pole 8–9 m, a single-storey house 6–7 m to the ridge.
- **Materials read in battle as in the asset preview:** textured and matte; straw, concrete and
  dry steel never shine. Ruins show floor debris inside, never grass. A few chimneys and ruins
  give off a faint smoke.
- **Forests are dense woods** a tank could hide in — canopy masses, a shrub belt at the edge, not
  a few trees with units visible between them. The wood is a calm mass of even tone: bright or
  busy foliage competes with the units and the zone contours. Two shapes per tree species, each
  tree turned and scaled on its own. Forest shadows are baked onto the ground in the map's sun
  direction (the canopy casts no real shadow); the ring beyond the board carries canopy only, and
  the understory under the canopy drops out above zoom 15 (play zoom is 12). A tank that enters a forest cell
  breaks it: no standing trees or stumps, fallen trunks lying in the dug-up soil, and the lane it
  leaves stays visible — crowns keep clear of it.
- **Loose vegetation where it really grows:** reed, cattail and willow in patches along some
  banks; fruit trees and shrubs in many yards, not all; a few lone bushes and trees on meadow,
  never on ploughed land. Every species comes in at least three shapes. A vehicle that enters the
  cell leaves a low pile of crushed branches or a flattened clump, never a flat stain. Fallen and
  broken wood keeps its bark colour: no pale fresh breaks or splintered ends anywhere, they only
  litter the picture.
- **Whatever hides a visible unit turns semi-transparent** — crowns, roofs and walls between the
  camera and a unit the current player can see fade smoothly with alpha blending to about
  30–40 % (crowns and garden trees 35 %), bark a little more. A crown or garden tree fades only
  around the units it hides, never whole: 35 % within about 0.25 tile of a shown unit, measured
  across the screen, back to full opacity by 0.6 tile, so the wood around a squad stays standing
  instead of opening into a bare clearing with a crisp rim. Only the nearest faded surface
  blends, so stacked crowns do not darken one another, and the zone contours and the drone icon
  stay visible through them. A crown counts when it really hides a soldier: taken as a column
  of its own radius from a quarter of the tree's height to its top, the line of sight from some
  soldier's feet to his head towards the camera passes through it, with the soldiers anywhere
  within about 0.2 tile of the cell's centre. Behind the unit, only a crown it stands under
  counts. A roof or wall fades only when it hides at least half of a unit from the camera; one
  that only clips the unit's edge stays solid, since the unit already reads. Never a dither,
  stipple or hole pattern; low rubble that cannot hide a unit stays solid.
- **Scars respect the fog:** crushed props, wrecks and their scorch show only where the viewer's
  `seen` covers the tile, cut at the tile's edge with no blur into unseen ground, or they report
  enemy movement. A destroyed squad's scorch is restrained and has no ash flecks; nothing is
  scorched on water or on a bridge, whose deck lies over the river bed the scar map paints. A prop is crushed only on a cell the
  viewer has seen, judged by the prop's own cell; a falling pole picks its direction from what the
  viewer may know, never from hidden units.
- **Roads are asphalt or dirt, never cobble.** A town street is clearly narrower than the houses
  beside it: about 5 m of asphalt, with gravel or dirt verges filling the rest of a two-cell band.
  A dirt road that branches off an asphalt one is dirt from the asphalt's edge: no asphalt tongue
  runs into the branch, and the asphalt keeps its edge through the junction.
- **Footpaths are wear, not a laid strip.** From each house door through the gate to the road, plus
  trodden patches at gates and sheds and one or two meandering tracks from a road to the water.
  `Footpaths` bakes one RG8 mask per board (64 px per tile; R is path wear, G a trodden patch);
  `ground.gdshader` tints the ground with it, so there are no nodes, decals or draw calls. 0.4–0.8 m
  wide, wider at doors and gates, one smooth curve with a ragged, noisy edge, bare earth in patches
  with grass sprouting even in the middle, low contrast. Every path tone is the grass's own
  brightness under it times an earth hue, never a fixed colour, so the ground texture always shows
  through. On screen the middle of a path is about 0.85 of the grass beside it in rain or mud (wet
  earth) and about 1.1 on a dry map (dust); the patch at a door or gate is a little stronger, so the
  way into a yard reads at zoom 6–8. The dry earth hue and strength are set per map in its look
  (`BattleLook.path_earth_dry`, `path_trod_dry`, `path_dry_k`): on pale ochre grass a path needs a
  warmer, stronger tone with little blue, or it vanishes into the grass or turns mauve. The noise
  lives in path coordinates (along, across), never in a world texture. A path fades out on the verge
  and never reaches the carriageway or the water. No puddles or standing water on a footpath or
  trodden patch, even in rain or on marsh. Public: the fog never touches it, and it changes no rule.
- Briefs, sizes and routes per prop (Blender, Tripo or CC0): [`art/props-research.md`](art/props-research.md).

## Ordnance — mines and the drone

Built procedurally in Blender (`tools/blender/ordnance/`), exported to `assets/props/ordnance/`,
one vertex-coloured mesh each (no textures, no team colour).

**Mine.** A round anti-tank mine: dark disc body with a dark contact ring about 15 % wider, a light
top plate, fuze and carry handle. It is drawn **×5 the real 0.3 m, so 1.5 m across**: a deliberate
readability exception, one fixed factor (`F` in `mine.py`, mirrored by `MineLayer.MINE_FACTOR`, and a test
measures the exported model against it; no zoom-dependent scaling), because at
the true size it is under two pixels at the closest zoom (7 cm/px) and invisible at the farthest
(22 cm/px). Compared at ×4, ×5 and ×6 on all three maps at both zoom ends on road, grass and plough;
×4 loses the plate and handle at the farthest zoom, ×6 starts to dwarf a rifle squad, so ×5. Nothing
else on the board is upscaled. The two states differ in shape, not only colour:

- **Own mine** (always shown to its owner): buried flush, only the top plate, fuze and handle show,
  in a patch of disturbed soil about 1.5× the width of the contact ring, with a ragged edge of
  10–20 cm lobes and a few clods. On hard ground, which cannot be buried in, it lies on the surface
  in a patch of broken asphalt in three greys, with a lower body.
- **Found enemy mine** (only once core marks it known to the viewer): dug out and lying on the
  surface with its whole body, on a spoil patch of the same width with a raised lip of earth around
  the mine (broken asphalt on hard ground).
- **Hard ground** is chosen from the surface the ground renderer actually draws, not the tile kind:
  an asphalt (or cobble) road cell and a bridge deck are hard; a dirt track is soil, like a field.
- **Whose it is:** a thin flat ring on the ground around the mine, in that player's HP-bar colour
  (`UnitView.hp_fill_color`, sRGB), 0.05 tile wide (the zone contour's 0.02 is under a pixel at the
  farthest zoom), draped on the ground per vertex. An overlay, not an object. There are no stakes,
  flags or tape and no national marking.

An unfound enemy mine leaves **no trace at all** for a viewer who has not found it: no node, no soil
patch, nothing in the ground, scar map or reflections ([§3.11](../CLAUDE.md)). The patch and ring
exist only inside the marker layer, which is rebuilt per observer, on render layer 3 (the
reflection probe shoots layers 1 and 5, world and foliage) and below the zone contours. Laying a mine draws nothing for
anyone else. A mine on a bridge sits on the deck. All mines of one model are one `MultiMesh`, and
all rings one mesh, so the worst case (own and enemy on soil and on hard ground: four models plus the
rings) is five draw calls, however many mines there are. A found mine also fades roofs and crowns
above it, like a unit. Tapping a visible mine shows a
caption (“Your mine” / “Enemy mine”): a tag in the unit-tag style near the mine's tile, placed
like the unit tag, with the name in the owner's HP colour and no silhouette or pips; a tap on an
unfound mine behaves exactly as on empty ground.

**Drone.** A tube-launched loitering munition at **real size: 1.2 m long, 0.1 m body diameter,
0.7 m wingspan** (folded-out wings, tail fin, pusher propeller). It is not upscaled; it reads
through motion: a short flat spread of dust on the ground at the squad (at most 0.5 s and 0.4 tile,
about 30 % opaque; kept in the units container so it outlives the drone), a climb, an arc and a dive
onto the target in 0.9 s, then the usual drone hit, with a ~3 m fireball (a drone warhead against a
2.5–3 m target; the shell burst is unchanged). The flight is spawned in the units container (unit views are
rebuilt after every event batch). If the viewer cannot see the launching squad, or the target,
there is no flight and no launch puff: only the hit plays, as before, because a launch from an
unscouted tile would reveal where the squad stands ([§3.3.1](../CLAUDE.md)).

## Effects — fire, explosions, smoke

**What a hit shows.** A vehicle that survives a hit shows only the hit itself — sparks and
ricochets for small arms, a flash with a dust and debris burst for shells and drones — and no
lasting damage. A destroyed vehicle burns, then smokes, and leaves a burnt-out wreck that blocks
vehicles for a few turns ([§3.14](../CLAUDE.md)). A squad loses figures as its HP drops — one of
four per quarter lost. A soldier who falls stays on the tile where his squad stood when it was hit
and does not move when the squad moves on in later turns; a destroyed squad's last figures lie on
its last tile. Every figure lost leaves a body, also after an engineer's repair, so a repaired
squad can leave more than four. Bodies on a bridge span go into the river with it, and a squad
lost with a demolished bridge leaves none. Bodies stay for the whole match and show only to a
player who has seen their tile; once shown they stay shown, so a squad hiding again in its
building on that tile is not given away by them vanishing. They are never an obstacle and touch
no rule; a destroyed squad also leaves
a restrained scorch. Effects attach only to units the current player can see, the attacker's muzzle flash included.
Sizes, durations, colours and sources: [`art/damage-fx-research.md`](art/damage-fx-research.md).


Each effect is the cheapest technique that reads at both zooms, in `game/battle/`:

| effect | technique | why |
| --- | --- | --- |
| explosion, ground dirt, impact and muzzle flash | one camera-facing quad per layer playing a **baked flipbook atlas** (`assets/vfx/`, offline renders of CC0 sims), soft depth fade where it meets the ground or a hull, dissolving by a noise threshold rather than by alpha | rolling smoke and fire need a real fluid sim; one quad with a 64-frame atlas costs one draw |
| where the blob is born | each atlas's **blast point** (`SOURCES.md`) is pinned to the hit point — the ground for bursts, the hull for a kill, the gun tip for a muzzle flash | without it the fireball floats above the hull or sinks under the ground |
| the flash | an `OmniLight3D` for 3–5 frames plus a hot core quad | the light is what hits the eye |
| debris (ground bursts, kills) | one `GPUParticles3D` of irregular dark chunks, ballistic under real gravity, landing on a collision box and settling; shared meshes and materials | a brown cloud alone reads as smoke, not as earth thrown up |
| fire on a wreck | the Unity Labs **`Flame02` flipbook** (16×4, 64 frames, `assets/vfx/flame02.png`) on two billboards rooted on the turret roof either side of the ring, each with its own phase and rate; one warm noise-flickering light per fire (at most 4 on the board); a few sparks | a baked loop costs one quad per root; with its own phase and rate per instance, no two flicker in step and nothing moves periodically |
| smoke column | one `MultiMesh` of flipbook puffs for every column on the board, born at the flame tip | a column stands for several turns; a particle system per wreck would simulate forever |
| the scar | a stamp into the ground's **scar map** (scorch under wrecks only) | statics, not particles — see below |

The thing that is not obvious: **good fire is not simulated at runtime, it is simulated offline and
baked into a flipbook.** The explosion and smoke atlases are CC0 volume sims made in EmberGen,
rendered in Blender with our light and camera (`tools/blender/vfx/vdb_flipbook.py`) into 64
frames, and the game plays one quad with a shader. Procedural noise in a shader looks like a gas hob, not like an ammunition rack going
up. `Flame02` is CC0 1.0 per the publisher's blog page;
see the [licence notes](art/vfx-flipbook-sources.md#licence-notes). A procedural flame with a
stable base and detaching tongues stays in `WreckLayer` behind the `USE_FLAME02` flag.

The fire burns at full size, shrinks to about half, then leaves only smoke over the wreck's life.
Fire and smoke step on one timer at 30 per second, not on `TIME`, and the timer stops when nothing
burns, so the idle frame cap can engage.

What our own constraints add on top:

- **Overdraw is the killer, not particle count.** Twenty large half-transparent quads covering half
  the screen cost more than five hundred small ones. So: fewer particles, larger atlas, better
  flipbook.
- **A smoke column standing for three turns must not be a particle system.** Every column on the
  board is one `MultiMesh` of flipbook puffs stepped by the shared timer. Otherwise five wrecks are
  five systems simulating forever, and the frame rate never drops between turns — and dropping it
  is the battery budget above.
- **An explosion is sharp, its smoke is slow.** The cloud reaches full volume in 0.1–0.2 s; then
  the flipbook crawls, the cloud rises with deceleration (1.5–2 m/s at the start), widens and
  drifts downwind, and thins evenly to zero in 3–6 s (a tank-gun hit puff 3.5 s, a 155 mm burst or
  a kill 6 s). The cloud keeps its shape for the first third of its life, then dissolves by a
  noise threshold from 35 % of its life, linearly — thin edges first, the dense core last — never
  with the last flipbook frame; the rise slows but does not stop. A cloud widens around its middle,
  not upwards from the blast point, and the rise baked into the dirt flipbook is cancelled: a
  155 mm cloud centre rises 1.5–3 m in 3 s. The player waits only for
  the flash (0.3 s), not the smoke.
- **Smoke never buries a neighbour.** Over the screen footprint of a visible unit other than the
  target, all the moment's smoke layers together are capped at 0.45 from 0.3 s, so the unit keeps
  a smoke tint rather than showing through a hole; the cap's edge is feathered over a tile.
- **Hot cores, not white stickers.** A flash core is white-yellow in the middle with an orange edge,
  alpha-blended, for two frames; sparks cool along the blackbody ramp (white → yellow → orange →
  dull red) and arc under gravity; a gun firing leaves grey-beige powder smoke along the barrel and a
  low, ragged dust sheet 1–1.5 tiles wide on the ground under and in front of the hull. A muzzle
  core is yellow-orange for three frames (~50 ms). Ground dust is one soft radial layer 0.3 m above
  the ground with a noise-eaten edge, fading softly where the relief meets it — never per-cell
  alpha or a regular grid.
- **Peaceful smoke:** 1–3 chimneys and 1–2 ruins per map breathe a barely visible plume — one
  continuous strip per source, never puffs: puffs born at a steady rate read as smoke rings fired
  in volleys. A chimney plume is 14 m tall, 0.8 m wide at the pot and a tile wide at the top; a ruin
  rises from the breach at roof level, 0.75 as tall and twice as wide at its source, and a little
  denser (density 0.65 against the chimney's 0.36), because wind lays it flat and thins it. Density
  and the ragged edge come from noise that scrolls up at the smoke's own 0.8 m/s, so nothing along
  the plume repeats; a slow edge noise bites up to ~30 % of the width so the outline is torn, not a
  cone. The strip reads as a volume without volumetrics: a smooth height field of billows gives each
  fragment a normal (finite differences, no seams; the vertical component is flipped into the
  screen basis, where y points down), lit by the map's sun on clear maps (warm lit side, cool shadow
  side) and by a sky light from above on overcast ones, **with higher contrast than the sun**
  (stronger normal, wider lit-to-shadow range) so the volume still reads without a sun. Hollows
  between billows are darker and the plume breaks into tatters towards the top. Still one strip per
  source, one draw call for all of them.
  Wet weather (`1 − sky_clear`) switches on a heavier branch: the plume is up to 2.2× wider and
  1.5× denser near the pot, the wind lean is capped at 0.16 per unit of height so it does not lie
  on the ground, and the small noise octaves are weaker so billows stay 0.9 m and larger instead of
  breaking into streaks. Clear maps keep the original values. Otherwise the plume leans with the
  wind like the wreck columns. No `sin` in the shader — game time grows all match.
  Target: the plume reads about 15–25 levels (8-bit grey, mean over its pixels) lighter than the
  ground behind it at zoom 8, never white. Measured with `tools/smoke_seq.gd` (the same frame with
  and without smoke): River 16, Crossroads 20; the brightest tenth of the pixels 36 and 39.
  Houses and ruins are public map props, so it is always on.
- **No crater after a burst:** the cloud, dust and clods play out and leave nothing on the ground.
  Debris chunks are irregular, 0.2–0.7 m, fly their whole arc, land and settle.
- Every moment is `one_shot` and frees itself with `queue_free` once its smoke is gone (≤ 6.5 s).
  Setting `emitting = false` is not enough; the particles stay in frame. A handover clears all of
  them: smoke over ground the next player never scouted would show where the target stood.
- Scorch under wrecks is stamped into a **scar map**, one texture over the board that the ground shader reads, masked by the viewer's `seen`. Not `Decal` nodes: the Mobile renderer applies at most 8 decals per mesh and the Compatibility renderer none, and the ground is one mesh. Not quads over the ground: they z-fight on slopes and cost a draw call each.

Off the table on mobile Vulkan: volumetric smoke, raymarching, GPU particle collision against the
SDF, and more than one effect sampling `screen_texture` at a time.

3D asset generation, poly budgets and the GLB pipeline are covered by the **`asset-manager`
skill** — read it before generating anything, and do not duplicate its guidance here.
