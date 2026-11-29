# Performance

## Budget

On a mid-range phone at 60 fps the battle screen stays under about **100 draw calls** and
**150 000 triangles** (CLAUDE.md section 8). The count includes the sun shadow pass and the
interface canvas.

## Measuring

`tools/battle_budget.tscn` loads the real battle screen on a map, puts the camera on a cell at a
given zoom and prints one line per view:

```
BUDGET <map> <cell> z<zoom> dc=<draw calls> tris=<triangles> shadow_dc=<shadow pass> canvas_dc=<interface>
```

```bash
godot --path . --position 6000,0 res://tools/battle_budget.tscn -- <out_dir> crossroads@13,11@20
godot --path . --position 6000,0 res://tools/battle_budget.tscn -- <out_dir> --diag --only=prop_ crossroads@20,16@20
```

- It needs a window (not `--headless`); the window is placed off screen. A view is `<map>@x,y@zoom`;
  with no `@` it shoots the board centre at maximum and minimum zoom.
- The number is the **median of nine frames taken once the camera is still**, and after the
  start-up effect warm-up has removed itself (it draws about 25 extra calls for the first second).
  The fog clock is stopped so frames repeat.
- `--diag` hides each node group in turn and prints what it costs (`DIAG ... dc= tris= surfs= inst= vis=`).
  The base is re-measured before every group; differences of 2 to 3 calls are noise, so trust only
  larger ones. `--only=<substring>` limits it to matching groups.
- **Measure one launch at a time.** Two Godot windows at once shift the count by up to 10.

## Current numbers

Two players with six units each. Draw calls / triangles (thousands), view centred on cell (13, 11):

| map | z8 | z12 | z20 |
| --- | --- | --- | --- |
| crossroads | 61 / 107.1 | 66 / 106.5 | 74 / 112.3 |
| river | 58 / 131.9 | 60 / 136.2 | 72 / 156.3 |
| ridge | 49 / 96.7 | 52 / 97.4 | 70 / 131.1 |

Densest views: the corner with the most buildings at z20, and the cell where the units stand at z12
and z20 (crossroads (21, 18), river (19, 20), ridge (20, 18)):

| map | (20, 16) z20 | units z12 | units z20 |
| --- | --- | --- | --- |
| crossroads | 94 / 158.3 | 91 / 175.5 | 94 / 158.3 |
| river | 82 / 180.6 | 75 / 184.6 | 82 / 180.6 |
| ridge | 77 / 144.6 | 76 / 162.0 | 79 / 146.0 |

Unit LODs take 18 to 24 thousand triangles off the views where the units stand and leave draw calls
unchanged. Draw calls are under the budget everywhere; triangles are over it on most views with
units in them, because a level stops at the atlas seams. GPU frame time on the desktop test card
(`--gpu`, 1600 × 900) does not move with unit LODs, not even with levels twice as deep: about 18.0 ms
on river (19, 20) at z12 and z20 and 15.0 ms on crossroads (21, 18) at z20, before and after, within
0.3 ms of run-to-run spread. That card is not limited by triangles in these views; the saving is
aimed at phone GPUs, where vertex work and the shadow pass cost more.

## Main cost groups

- Ground, water and roads: a handful of calls, but the largest share of triangles (the adaptive
  ground mesh is 12 to 22 thousand per map).
- Forest and vegetation: one merged mesh per atlas.
- Props: one call per model (a MultiMesh each), plus one for a house's second surface; houses and
  sheds that cast a sun shadow cost a second call in the shadow pass.
- Small shared layers (contact shadows, garden beds, grime, rubble floors, small boxes,
  transformers, wires): one call each.
- Effects: smoke, fire and wreck layers.
- Interface: 9 canvas calls.

## Rules that keep the frame under budget

- **Never add a MultiMesh per model for something that can share a material.** Models that share a
  texture atlas share a node; the yard fences are five kinds in one node, the kind carried in the
  instance custom data.
- **Foliage goes through `FoliageBatch`**: all instances of one atlas are merged into one mesh and
  per-instance data lives in a small texture, so a fade over a unit is a texture write, not a
  rebuild.
- **Only buildings cast sun shadows.** Props, vegetation and ruins do not; a MultiMesh casts by
  default, so switch it off.
- **A new layer must be measured**, with `--diag`, on the densest corner at z20, not only at the
  board centre.
- **Units draw fewer triangles where they are small on screen.** Unit models carry coarser levels
  (`UnitSilhouettes.LOD_LEVELS`), picked by Godot's mesh LOD from the unit's size in pixels, in the
  shadow pass too: from a tile spanning about 91 pixels on screen, which is zoom 10 at the centre of
  a 900-pixel-high frame; a taller screen switches later and the far rows earlier. A level keeps
  57–83 % of the triangles: no deeper than the atlas seams, the running gear and every visible part
  allow, and a model that would lose any of them keeps the full mesh. A new unit
  mesh producer must pass the levels on (`_merge_arrays`), not rebuild the surface from
  `surface_get_arrays()`, which drops them.
