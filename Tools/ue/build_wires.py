"""Power-line wires between the 10 kV poles (placements.json "wires": pairs of item indices).

Godot draws them (prop_layer.gd span_wire_pairs): between two 10 kV poles three bare wires run
phase to phase, insulator to insulator, without crossing in plan, sagging WIRE_SAG_RATIO of the
span at mid-span (a parabola is indistinguishable from the catenary at that sag). Here each wire
is WIRE_SEGMENTS spline-mesh pieces of the engine cylinder, 4 cm thick. Godot draws them as
1 px lines at every zoom; a true 1-2.5 cm cable is a tenth of a pixel from the z12 camera
(~10 cm per pixel) and vanished entirely, so the thickness is chosen for the picture, not the cable.

Run inside the open editor after build_level.py (which respawns the poles):
    python3 Tools/ue/run_in_editor.py build_wires.py
"""
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import river_common as rc  # noqa: E402
import ue_util as uu       # noqa: E402

log = uu.make_log("build_wires")
# Insulator tops of infra_pole_concrete_10kv in mesh space (cm), read from the mesh vertices:
# the top-centre insulator and the two ends of the crossarm.
INSULATORS = [(0.0, 0.0, 1070.0), (-85.0, 0.0, 1015.0), (85.0, 0.0, 1015.0)]
WIRE_SAG_RATIO = 0.012        # Godot prop_layer.gd
WIRE_SEGMENTS = 4             # spline pieces bend, so 4 follow the parabola (Godot: 8 straight lines)
WIRE_DIAM_CM = 4.0
LABEL = "PowerWires"
CYL = "/Engine/BasicShapes/Cylinder"
MAT = "/Game/Materials/M_Wire"


def wire_material():
    import materials
    materials.log = log
    mat = materials.new_material("M_Wire")
    g = materials.Graph(mat)
    # Wet weathered aluminium. Godot WIRE_COLOR_WET (0.36) is drawn at alpha 0.55 on 10 kV lines,
    # a faint line; 0.3 with metallic read as bold white lines in the mobile-like frame.
    g.out(g.vector("WireColor", (0.14, 0.14, 0.135), "Wire"), "MP_BASE_COLOR")
    g.out(g.const(0.5), "MP_ROUGHNESS")
    g.out(g.const(0.0), "MP_METALLIC")
    materials.compile_or_raise(mat)
    return mat


def pole_actors():
    out = []
    for a in uu.actor_sub().get_all_level_actors():
        c = a.get_component_by_class(unreal.StaticMeshComponent)
        if c and c.static_mesh and "pole_concrete_10kv" in c.static_mesh.get_name():
            out.append(a)
    return out


def attach_points(actor):
    t = actor.get_actor_transform()
    return [t.transform_location(unreal.Vector(*p)) for p in INSULATORS]


def phase_pairs(wa, wb):
    """Insulator pairs that do not cross in plan; of those the shortest (Godot span_wire_pairs)."""
    import itertools
    best, cost = None, 1e30
    for perm in itertools.permutations(range(3)):
        segs = [(wa[i], wb[perm[i]]) for i in range(3)]
        if any(_cross(segs[i], segs[j]) for i in range(3) for j in range(i + 1, 3)):
            continue
        c = sum((a - b).length() for a, b in segs)
        if c < cost:
            best, cost = segs, c
    return best or [(wa[i], wb[i]) for i in range(3)]


def _cross(s, t):
    def orient(p, q, r):
        return (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
    a, b = s
    c, d = t
    return orient(a, b, c) * orient(a, b, d) < 0 and orient(c, d, a) * orient(c, d, b) < 0


def wire_points(pa, pb):
    """(point, tangent per segment length) along the sagging span."""
    sag = WIRE_SAG_RATIO * ((pb.x - pa.x) ** 2 + (pb.y - pa.y) ** 2) ** 0.5
    pts = []
    d = pb - pa
    for i in range(WIRE_SEGMENTS + 1):
        t = i / WIRE_SEGMENTS
        p = pa + d * t
        dz = -sag * 4.0 * (1.0 - 2.0 * t)          # d/dt of the sag term
        tan = unreal.Vector(d.x, d.y, d.z + dz) * (1.0 / WIRE_SEGMENTS)
        pts.append((unreal.Vector(p.x, p.y, p.z - sag * 4.0 * t * (1.0 - t)), tan))
    return pts


def main():
    for a in uu.actor_sub().get_all_level_actors():
        if a.get_actor_label() == LABEL:
            uu.actor_sub().destroy_actor(a)
    pl = rc.load_placements()
    items = pl["items"]
    poles = pole_actors()
    if not poles:
        raise RuntimeError("no 10 kV pole actors in the level (run build_level.py)")

    def actor_for(idx):
        it = items[idx]
        best = min(poles, key=lambda a: (a.get_actor_location().x - it["x_cm"]) ** 2 + (a.get_actor_location().y - it["y_cm"]) ** 2)
        d = ((best.get_actor_location().x - it["x_cm"]) ** 2 + (best.get_actor_location().y - it["y_cm"]) ** 2) ** 0.5
        return best if d < 50.0 else None

    mesh = unreal.load_asset(CYL)
    mat = wire_material()
    actor = uu.spawn(unreal.StaticMeshActor, (0, 0, 0), label=LABEL, folder="River/Props")
    n = 0
    s = WIRE_DIAM_CM / 100.0
    for ia, ib in pl.get("wires", []):
        a, b = actor_for(ia), actor_for(ib)
        if a is None or b is None:
            log.warn("wire %d-%d: pole actor not found" % (ia, ib))
            continue
        for pa, pb in phase_pairs(attach_points(a), attach_points(b)):
            pts = wire_points(pa, pb)
            for i in range(WIRE_SEGMENTS):
                (p0, t0), (p1, t1) = pts[i], pts[i + 1]
                sm = uu.add_component(actor, unreal.SplineMeshComponent, log)
                sm.set_static_mesh(mesh)
                sm.set_material(0, mat)
                sm.set_forward_axis(unreal.SplineMeshAxis.Z, False)
                sm.set_start_and_end(p0, t0, p1, t1, False)
                sm.set_start_scale(unreal.Vector2D(s, s), False)
                sm.set_end_scale(unreal.Vector2D(s, s), True)
                sm.set_collision_enabled(unreal.CollisionEnabled.NO_COLLISION)
                sm.set_editor_property("cast_shadow", False)
                n += 1
    log.info("power wires: %d spans, %d segments" % (len(pl.get("wires", [])), n))
    uu.level_sub().save_current_level()


try:
    main()
finally:
    log.close()
