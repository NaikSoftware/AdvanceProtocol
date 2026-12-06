# What the board shows, and when

The detail behind §3.13 of CLAUDE.md — the movement zones, the fire radius, and unit inspection.

[back to CLAUDE.md](../../CLAUDE.md)

Two overlays answer two different questions, and they are deliberately not shown the same way.

**The movement zones are always on** ([§3.2](../rules/movement-and-terrain.md)), for the selected unit only, recomputed after every
action. **Drawn as two nested contours, not as filled tiles.** A fill would hide the terrain and
the battle scars underneath, and those are both the atmosphere budget ([§8](../art-direction.md)) and real information —
the map is supposed to tell you where the fighting has been. Contours are also cheaper on a phone
screen and do not fight the fog, which is itself a darkening of tiles.

The contour is a thin, half-transparent line painted **on the ground only**: buildings, fences and
units in front of it hide it, as they would hide paint on the ground. Trees do not: where the line
lies under the forest canopy, the crowns show it through themselves in the same colour and width,
so a zone inside a forest stays readable. A crown fading over a shown unit does not, and no crown
draws the line where a shown unit stands between it and the ground: the unit hides the line there,
as it hides paint on the ground. It is a path hint, not the loudest thing in the frame. On a bridge
it lies on the deck, not on the riverbed under it. The ring (below) always lies under the contours.

The reference draws these zones the same way, as contours, and splits them on exactly the same
test (`remaining_ap >= fire_cost`). It colours them green and red; this project keeps gold and red
from §3.2, because red/green is the most common colour-vision deficiency and the two zones are the
primary UI of the game.

**The fire radius is on demand: press and hold a unit to see its reach, release to hide it.** Not
always on — it would sit on top of both movement zones as a third overlay on a phone screen.
Movement is what you are choosing continuously; range is a question you ask occasionally. The
reference makes the same split, with range bound to hold-a-key; a long press is that key on a
touch screen. **A tap never shows a ring** — a tap selects, aims, moves and turns; the hold only
looks, and changes nothing: no selection, no move, no turn, no preview.

**The ring is a geometric circle, not a contour of tiles** — as in the reference, one outline of
radius `range` tiles centred on the middle of the unit's tile. It is the weapon's reach as the
rule states it (§3.1, Euclidean). Which units can actually be hit inside it is what the **marks**
say: a mark lying on the ground under each marked unit. The circle is cheap to read at a glance and
does not compete with the two movement contours, which stay tile-shaped. Like the contours, it shows
through the forest canopy, also past the board edge, where the ring continues on the ground.

**A mark is a ring with four short ticks, painted on the ground of the unit's tile.** The ring has a
radius of 0.44 tile around the tile centre; the ticks point inward along the grid axes and stop at
two thirds of the radius, so nothing reaches the hull. The line is about 0.055 tile wide, measured
across the screen, so the near and far arcs are as thick as the sides, over a dark half-transparent
edge that keeps it readable on pale grass and on asphalt alike. The edge stops 0.4925 tile from the
centre along each axis at every zoom, so it never reaches the tile edge where the movement contours
run. A peek mark takes the colour of the
gun ring; the target of a pending shot or drone strike is orange (`ff7a4a`). A unit carries one
ring: a previewed target that is also peek-marked shows the orange one. The mark lies on the ground
like the contours: the hull covers its far arc, buildings and fences in front of it hide it, it
never floats and never covers the HP bar. On a bridge it lies on the deck. The crowns over it show
it as they show the contours, except where the ray from a crown to the mark passes through a shown
unit above the ground: the hull hides the far arc there too. A crown fading over the unit draws the
marks and nothing else, so they stay whole under it rather than showing only through gaps in the
leaves; the hull still hides what lies behind it there.

**The drone marks lie on the ground the same way, with the same line and edge.** A unit the peeked
squad's drone can reach carries a violet (`a46be0`, the drone ring's colour) square whose sides run
along the grid axes, so it reads as a diamond on screen. The square has a half-side of 0.44 tile and
circumscribes the ring: its sides touch the ring where the ticks start, and its corners stand well
outside it. A smaller square would sit under the hull, and a larger one would reach the tile edge,
where the movement contours run. A unit in both peek lists carries the ring and the square, with the
ring drawn over the square where they touch. While a drone is armed, a unit it may not strike
carries a red (`d23c3c`) cross instead of the orange ring: two lines through the tile centre along
the grid axes, 0.30 tile each way, which read as an X on screen. Squares on two neighbouring units
run side by side about 0.12 tile apart.

**The ring is a thin line with a light gradient just inside it, and it does not move.** The line
is solid and opaque, thin (never under about 1.5 px on screen), exactly at the rule radius — the
edge the player decides by. Inside it a light gradient of fixed width (about 0.6 tile, not scaled
with the radius) fades smoothly to nothing, so the hint of the reach sits at the edge and most of
the disk, and the ground under it, stays untouched. Nothing is drawn outside the radius, and nothing
animates. Gun and drone rings look alike; the drone ring stays distinct by its violet colour and
its larger radius. The crowns over the ring show the same line and gradient. **Where a mark lies on
the ring, the mark wins:** the ring's line and gradient stop at the mark's outer edge, so the line
never runs through a mark or across the hull as a chord.

**Any visible unit can be inspected, including an enemy's.** This is the feature worth porting.
Holding an enemy shows *its* range and which of **your** units stand inside it. With retaliation
([§3.3.1](../rules/combat.md)) that is not a convenience, it is the information the central decision of a turn rests on:
firing on a healthy target inside its range invites a full-strength answer, and you cannot judge
that without seeing the answer's reach. Fog still applies — a unit standing on ground you have
never scouted cannot be inspected ([§3.5](../rules/vision-and-fog.md)). Note that this is a weaker
bar than it sounds: once the ground has been scouted, the enemy on it stays inspectable whether or
not anyone of yours is still watching.

**The ring belongs to the unit under the finger, whatever is selected** — as in the reference,
where the peek draws for the unit under the cursor and falls back to the selected unit over empty
ground. Holding an enemy while your unit is selected shows that enemy's ring and marks; the
selection, its movement zones and any pending preview stay as they were. Holding empty ground
shows the selected unit's ring, and nothing when nothing is selected.

**Forecast the answer against your front, not your current facing.** Firing turns the shooter onto
its target first, so retaliation always lands frontally. Quoting a side or rear figure here would be
wrong in the one place the number decides whether to open fire at all.

The sector shown for **your own** shot stays honest — the target has not turned yet. What is new is
that it is the last time that sector is free: a target that survives ends up facing you, answer or
not, so the next shot from the same side finds its front. The UI must not leave a player thinking a
flank keeps paying. The survivor's turn is animated, not snapped, on the watching player's screen —
it is the only thing that explains, in the moment, why the flank stopped working.

**Own unit and enemy unit are gated differently, and this is a deliberate departure from the
reference.**

| inspecting | ring | marked units |
| --- | --- | --- |
| your own | always, even at 0 AP | enemies it can fire on **right now** — range, visibility and AP all checked |
| an enemy | always | your units inside its range circle — **no vision check, AP deliberately not checked**; drone marks: your vehicles inside drone range and seen by **that squad alone** |

**The drone strike counts as reach, for both rows.** It is a separate action with its own range,
its own list of legal targets and its own ammunition ([§3.9](../rules/units.md)), so it gets its
own ring and its own marks rather than being folded into the ordinary shot — showing a firing
mark where no ordinary shot exists would be a lie about a different action.

For an inspected **enemy** assault squad that still has drones, the forecast must include them.
Leaving them out under-reports the single most dangerous action in the game, and does so precisely
for the units it endangers: a squad shown as a range-3 threat actually reaches 5, ignores armour
entirely, and by [§3.3.1](../rules/combat.md) shoots without reply. A squad with no drones left is
forecast at its ordinary range and no further.

**Gating the forecast on ammunition reveals nothing, because the drone count is public** — shown
on any visible unit to every player, not only its owner ([§3.9](../rules/units.md)). The forecast
is reading a number already on screen.

That rule was written down precisely because of this overlay. An earlier version of this document
asserted the same conclusion by *interpreting* §3.9's "visible on the unit at all times" as
meaning public to everyone, which it did not say. In a two-player match the distinction is idle —
you witnessed every strike your opponent made, because it landed on you. In a three-player match
it is not: player 1 can spend a drone on player 2 behind the handover gate, and had the count been
private, the disappearing drone ring would have reported to player 0 an action they never saw.
That is the same shape as the AP residue this document refuses to show, so it could not be
answered the opposite way by assertion. Making the count genuinely public resolves it rather than
trading one flaw for another — and the matchup triangle wants it anyway, since screening a drone
squad with infantry is a response to a threat that has to be known to be live.

The drone's marks obey the action's own rules, not the ordinary shot's: vehicle classes only, so
the observer's infantry is never marked as a drone target. **Two different gates are in play here
and they must not be confused.** Whether a unit can be *inspected at all* is decided by `seen`; the
drone marks drawn inside an inspected **enemy** squad's ring are computed from that squad's own
vision diamond, because the forecast may not read its owner's network (below). For **your own**
squad the ring answers the same question as the gun's — what can I hit right now — so ammunition gates it too: a
squad out of drones has no drone ring.

**The drone is where the forecast understates the most, and the UI copy should say so.** A strike
needs the *owner's* vision like any other shot, so a squad whose network sees a tank outside its
own diamond genuinely can hit it — and the forecast, computed from that one squad alone, will not
mark it. The gap between forecast and reality is therefore widest on exactly the action that
ignores armour and out-reaches everything. Under-reporting is still the right
trade against leaking where the spotters are, but the player must be told that the drone ring is
the squad's *unaided* reach, not its real one.

The reference gates both on the shooter's current AP. For an enemy that leaks state: AP is only
refilled at the start of its owner's turn, so "this unit is spent" is the residue of actions you
may not have witnessed — it retaliated on someone else's turn, behind the handover gate. It is
also the less useful reading. What you want from an enemy is the **threat forecast** — who does
this thing hit when its turn comes — and it will have full AP by then regardless. So an enemy's
marks answer "who is in danger", and your own unit's marks answer "what can I shoot now".

**An enemy's marks are computed from that unit alone, never from its owner's vision.** The
owner's network is hidden, and drawing marks from it would reveal that an unseen spotter exists.
So the forecast uses only the inspected unit's position and its public stats, which is information
the player could work out by hand.

**The gun marks cover the whole range circle, with no vision check at all.** Return fire needs no
vision — a hit reveals the shooter ([§3.3.1](../rules/combat.md)) — so the enemy answers every unit
of yours inside its circle. Marks trimmed to its vision diamond would be looser than the rule, and
would mark as safe exactly the units that get shot back. Outside the circle there is never an
answer; inside it there is one whenever the unit has the AP for it — the marks ignore AP and
`has_fired` (above), so a spent unit stays marked. On the enemy's own turn it can also move before
it fires. **A ring with gun marks only carries no floor caption**: the marks read no vision, so
there is no hidden network for the caption to warn about.

**The drone marks are a floor, not a ceiling, and the UI must say so** — the floor caption is shown
exactly when a drone ring is. The drone never answers; it
strikes only on its owner's turn, against ground its owner has scouted
([§3.5](../rules/vision-and-fog.md)). Its marks are measured with that squad's own vision diamond,
because that is all the forecast may read. The squad's *real* reach is the drone circle
intersected with its owner's `seen` grid — a grid that only grows — so a vehicle not marked can
still be struck, and increasingly so as the match runs. The UI copy must not promise more than
"these are certainly in danger".

Both computations belong in `core/` and neither may be re-derived in the view — the ring's radius
included, which `core/` hands over alongside the marks. **What may be fired on is the range circle
intersected with the observer's `seen` grid** ([§3.5](../rules/vision-and-fog.md)) —
*not* a circle intersected with a vision diamond, which is what this paragraph used to say and what
a renderer would most plausibly guess. The diamond appears in exactly one place here: the drone marks
inside an enemy squad's ring, which are deliberately computed from that squad alone. A second
implementation of either geometry in the renderer is exactly the drift this document exists to
prevent.

**The movement zones are drawn from the fog-filtered occupancy plus the mines you know of — your
own and the enemy mines found so far — and the broken forest you already know of, which is also
what the move is planned against** ([§3.2](../rules/movement-and-terrain.md),
[§3.11](../rules/vision-and-fog.md)). The overlay and the order agree by construction: what you
are shown as reachable is exactly what the game will attempt.

That matters more than it looks. Had the zones been drawn from the true occupancy — every live
unit, including invisible ones — an unseen enemy would punch a unit-shaped hole in the gold
contour and give away its position. Had the *order* been planned against the true occupancy
instead, the route would silently detour around it, which leaks the same fact in a subtler and
harder-to-notice way. Broken forest is the same case: drawn from the true state, a light
vehicle's gold contour would reach into a path an unseen tank had just cut and show where it went.

So the zones are, like the enemy forecast above, a **best case**: a path shown as open can turn
out to be blocked by something you had not seen, and the move stops on the tile before it. That is
the honest failure, and it is the trade this whole section makes — a player may be surprised by
what they could not know, but never informed by it.
