#!/usr/bin/env python3
"""Author the River Niagara systems through the editor's MCP Niagara toolset (run OUTSIDE the editor,
with the editor up on port 8011; fx_materials.py must have run first):

    python3 Tools/ue/fx_niagara.py [rain] [wreck]

NS_Rain       light-moderate rain (brief 3c): streaks ~3 m long, 5 cm wide, alpha 0.22, falling
              9.5 m/s and drifting 3.4 m/s downwind, i.e. ~20 deg slant; a 260 x 230 m box over the
              board. Density: the owner found ~850 visible streaks at the default zoom a bit dense
              (Memroot preference), so the spawn rate aims at ~600-700 on screen at z12.
NS_WreckFire  burning wreck: Flame02 flames anchored at three hull points (each on its own
              flipbook clock, shorter-lived than one loop), detaching tongues, sparks, and a
              force-driven plume of billow-tile puffs (M_WreckSmoke): buoyancy, drag, the rain's
              wind (Godot lean 0.365) and engine curl noise. Warm-up 14 s so a still never shows
              a young column. Check motion with fx_motion.py, not with stills.
WIND_CM_S is the one wind vector (rain, smoke; the foliage sway in materials.py uses its direction).
Every system is rebuilt from a template on each run (the old asset is deleted first).
"""
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mcp_tools import tool  # noqa: E402

NS = "NiagaraToolsets.NiagaraToolset_System."
FOUNTAIN = "/Niagara/DefaultAssets/Templates/Emitters/Fountain.Fountain"
TEMPLATE_SYSTEM = "/Niagara/DefaultAssets/Templates/Systems/MinimalLightweight.MinimalLightweight"
LINEAR_FORCE = "/Niagara/Modules/Spawn/Velocity/LinearForce.LinearForce"
CURL_FORCE = "/Niagara/Modules/Update/Forces/V2/CurlNoiseForce.CurlNoiseForce"
DRAG = "/Niagara/Modules/Update/Forces/Drag.Drag"
SOLVER = "/Niagara/Modules/Solvers/SolveForcesAndVelocity.SolveForcesAndVelocity"
LEVEL_ACTORS = {"NS_WreckFire": ("Wreck_Fire",), "NS_Rain": ("River_Rain", "Rain")}
SMOKE_LEAN = 0.365      # Godot WreckLayer: lean = wind 0.25 * 1.46 per unit of height
FORCE_MODULES = ("LinearForce", "CurlNoiseForce", "Drag")
WIND_CM_S = (240.0, -240.0)     # 3.4 m/s toward the north-east: reads as a sideways lean from the yaw-45 camera
T = {
    "float": {"refPath": "/Script/Niagara.NiagaraFloat"},
    "pos": {"refPath": "/Script/Niagara.NiagaraPosition"},
    "v3": {"refPath": "/Script/CoreUObject.Vector3f"},
    "v2": {"refPath": "/Script/CoreUObject.Vector2f"},
    "color": {"refPath": "/Script/CoreUObject.LinearColor"},
    "hlsl": {"refPath": "/Script/NiagaraEditor.NiagaraExt_StackInputData_HlslExpression"},
    "bool": {"refPath": "/Script/Niagara.NiagaraBool"},
}
PARTICLE_TYPES = {"Position": "pos", "Velocity": "v3", "SpriteSize": "v2", "Color": "color",
                  "SubImageIndex": "float", "SpriteRotation": "float"}


def py(code):
    here = os.path.dirname(os.path.abspath(__file__))
    out = subprocess.run([sys.executable, os.path.join(os.path.dirname(here), "mcp_call.py"), "py", "-c", code],
                         capture_output=True, text=True, timeout=300)
    return out.stdout.strip()


class System:
    def __init__(self, name):
        self.name = name
        self.path = "/Game/FX/%s.%s" % (name, name)
        py("import unreal\nunreal.EditorAssetLibrary.delete_asset('/Game/FX/%s') if "
           "unreal.EditorAssetLibrary.does_asset_exist('/Game/FX/%s') else None\n'ok'" % (name, name))
        tool(NS + "CreateNiagaraSystem", {"assetName": name, "assetPath": "/Game/FX",
                                          "templateSystem": {"refPath": TEMPLATE_SYSTEM}})
        self.ref = {"refPath": self.path}
        tool(NS + "RemoveEmitter", {"emitterRef": {"system": self.ref, "emitterName": "Minimal"}}, check=False)

    def emitter(self, name):
        tool(NS + "AddEmitter", {"system": self.ref, "templateEmitter": {"refPath": FOUNTAIN}, "emitterName": name})
        for sc, m in (("ParticleSpawnScript", "AddVelocity"), ("ParticleSpawnScript", "ShapeLocation"),
                      ("ParticleUpdateScript", "GravityForce"), ("ParticleUpdateScript", "Drag"),
                      ("ParticleUpdateScript", "ScaleColor")):
            tool(NS + "RemoveModule", {"moduleRef": self._ref(name, sc, m)})
        return name

    def _ref(self, em, sc=None, mod=None, inputs=None, renderer=None):
        d = {"system": self.ref, "emitterName": em}
        if sc:
            d["scriptName"] = sc
        if mod:
            d["moduleName"] = mod
        if inputs:
            d["inputNameStack"] = inputs
        if renderer is not None:
            d["rendererIndex"] = renderer
        return d

    def set_input(self, em, sc, mod, name, struct, value):
        r = tool(NS + "SetStackInputData", {"stackInputRef": self._ref(em, sc, mod, [name]),
                                            "inputData": {"struct": T[struct], "value": value}})
        return r

    def floats(self, em, sc, mod, **vals):
        for k, v in vals.items():
            self.set_input(em, sc, mod, k.replace("_", " "), "float", {"value": float(v)})

    def set_params(self, em, sc, exprs):
        """One SetParameters module in script sc; exprs: {"Position": "<hlsl>", ...} (Particles.*)."""
        params = [{"variable": {"name": "Particles." + k, "type": {"classStructOrEnum": T[PARTICLE_TYPES[k]]}}}
                  for k in exprs]
        mod = tool(NS + "AddSetParametersModule", {"moduleLocationRef": self._ref(em, sc), "parameters": params})
        for k, e in exprs.items():
            self.set_input(em, sc, mod["moduleName"], "Particles." + k, "hlsl", {"hlslExpression": e})
        return mod["moduleName"]

    def forces(self, em, curl=None, drag=None, force=None):
        """Engine force modules in particle update (CurlNoiseForce V2, Drag, LinearForce), then the
        solver: forces only act if they run before SolveForcesAndVelocity, and AddModule appends,
        so the template's solver is removed and added again last. curl = (strength, frequency)."""
        sc = "ParticleUpdateScript"
        tool(NS + "RemoveModule", {"moduleRef": self._ref(em, sc, "SolveForcesAndVelocity")}, check=False)
        if force is not None:
            mod = self.add_module(em, sc, LINEAR_FORCE)
            self.set_input(em, sc, mod, "Force", "v3", {"x": force[0], "y": force[1], "z": force[2]})
        if curl is not None:
            mod = self.add_module(em, sc, CURL_FORCE)
            self.floats(em, sc, mod, Noise_Strength=curl[0], Noise_Frequency=curl[1])
            self.set_input(em, sc, mod, "Pan Noise", "bool", {"value": True})
            # The field drifts through the plume so its eddies evolve instead of standing still
            # (a fixed field bends every puff the same way: a frozen column shape).
            self.set_input(em, sc, mod, "Pan Noise Field", "v3", {"x": 0.05, "y": -0.03, "z": 0.2})
        if drag is not None:
            mod = self.add_module(em, sc, DRAG)
            self.floats(em, sc, mod, Drag=drag)
        self.add_module(em, sc, SOLVER)

    def add_module(self, em, sc, path):
        r = tool(NS + "AddModule", {"moduleLocationRef": self._ref(em, sc), "moduleAsset": {"refPath": path}})
        return r["moduleName"]

    def renderer(self, em, **props):
        tool(NS + "SetRendererData", {"rendererRef": self._ref(em, renderer=0),
                                      "rendererData": {"propertyValues": json.dumps(props)}})

    def system_data(self, **props):
        tool(NS + "SetSystemData", {"system": self.ref, "systemData": {"propertyValues": json.dumps(props)}})

    def recompile_update_parameters(self):
        """Toggle the particle-update SetParameters modules off and on. Observed: the expressions
        set last on an update module did not run (the smoke sat unmoving at the hull while
        GetSystemCompileState said UpToDate) until a later edit of that module. Spawn modules
        are left alone: toggling them too lost both emitters."""
        for em in tool(NS + "GetSystemSummary", {"system": self.ref})["emitters"]:
            topo = tool(NS + "GetEmitterTopology", {"emitterRef": {"system": self.ref, "emitterName": em["emitterName"]}})
            for m in (topo.get("particleUpdateScript") or {}).get("modules", []):
                # Force modules added through AddModule share the trap: the first build of the
                # smoke had every puff vanish (forces not compiled) until they were toggled too.
                if m["bIsSetParametersModule"] or m["moduleName"] in FORCE_MODULES:
                    ref = self._ref(em["emitterName"], "ParticleUpdateScript", m["moduleName"])
                    tool(NS + "SetModuleEnabled", {"moduleRef": ref, "bEnabled": False})
                    tool(NS + "SetModuleEnabled", {"moduleRef": ref, "bEnabled": True})

    def finish(self):
        # Twice, with a compile wait between: one round left the forces out of the VM on some
        # builds (smoke frozen low), a second toggle has always brought them in.
        for _ in range(2):
            self.recompile_update_parameters()
            tool(NS + "GetSystemCompileState", {"system": self.ref})
        st = tool(NS + "GetSystemCompileState", {"system": self.ref})
        bad = [(s["emitterName"], s["scriptName"], s["errorSummary"]) for s in st["scripts"] if s["errorSummary"]]
        if st.get("bHasErrors") or bad:
            raise RuntimeError("%s compile errors: %s" % (self.name, bad))
        print(py("import unreal\nunreal.EditorAssetLibrary.save_asset('/Game/FX/%s')" % self.name) or "saved",
              self.name)
        # Deleting the old asset cleared every level component that used it: point them back.
        print(py("import unreal as u\nfx = u.load_asset('/Game/FX/%s')\nn = 0\n"
                 "for a in u.get_editor_subsystem(u.EditorActorSubsystem).get_all_level_actors():\n"
                 "    if isinstance(a, u.NiagaraActor) and a.get_actor_label() in %r:\n"
                 "        c = a.get_editor_property('niagara_component')\n"
                 "        c.set_asset(fx); c.reset_system(); c.activate(True); n += 1\n"
                 "'relinked %%d' %% n" % (self.name, LEVEL_ACTORS.get(self.name, ()))))


def build_rain():
    s = System("NS_Rain")
    e = s.emitter("Rain")
    s.floats(e, "EmitterUpdateScript", "SpawnRate", SpawnRate=1000.0)
    s.floats(e, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=3.0, Lifetime_Max=3.4)
    s.set_input(e, "ParticleSpawnScript", "InitializeParticle", "Color", "color",
                {"r": 0.75, "g": 0.8, "b": 0.86, "a": 0.15})
    wx, wy = WIND_CM_S
    s.set_params(e, "ParticleSpawnScript", {
        # The box follows the actor (placed over the board centre), 3-30 m above the ground.
        "Position": "Engine.Owner.Position + float3((rand(1.0f)-0.5f)*26000.0f, (rand(1.0f)-0.5f)*23000.0f,"
                    " 300.0f + rand(1.0f)*2700.0f)",
        "Velocity": "float3(%.1ff, %.1ff, -950.0f) * (0.9f + 0.2f*rand(1.0f))" % (wx, wy),
        # 1.5-2.1 m, alpha 0.15: 2.6-3.6 m streaks at 0.22 read as long white scratches at z6 (gate).
        "SpriteSize": "float2(4.0f, 150.0f + rand(60.0f))",
    })
    s.renderer(e, Material={"refPath": "/Game/FX/M_RainStreak.M_RainStreak"}, Alignment="VelocityAligned",
               FacingMode="FaceCamera", bCastShadows=False)
    s.finish()


def _ss(e0, e1, x):
    """smoothstep spelled out (the CPU VM has no smoothstep intrinsic)."""
    k = "saturate((%s - %.4ff) / %.4ff)" % (x, e0, e1 - e0)
    return "(%s * %s * (3.0f - 2.0f * %s))" % (k, k, k)


def _frac(x):
    return "(%s - floor(%s))" % (x, x)


# Per-particle seeds: the fractional parts of the particle's random Lifetime. Custom attributes
# and Particles.Velocity read in update expressions froze particles on this build (Memroot), and
# Lifetime is set once by InitializeParticle, so it is a stable per-particle random source.
SD = _frac("Particles.Lifetime * 53.17f")
SD2 = _frac("Particles.Lifetime * 97.31f")
SD3 = _frac("Particles.Lifetime * 31.79f")


def wreck_anchors():
    """Fire roots on the hull, as offsets from Wreck_Fire (cm): two on the engine deck, one at the
    turret hatch (WoT-style wreck fire: a low wide mass from 2-3 hull points). Tank-local points
    (X across, Y along with the rear at +Y, Z up from the hull origin) measured with line traces on
    the medium_tank mesh: rear deck top ~155 cm, turret roof ~190-205 cm."""
    import river_common as rc
    w = rc.WRECK
    amap = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state", "asset_map.json")))
    yaw = math.radians(w["yaw_deg"] + amap.get("yaw_offsets", {}).get(w["asset"], amap.get("yaw_offsets", {}).get("_default", 90.0)))
    c, s_ = math.cos(yaw), math.sin(yaw)
    out = []
    for lx, ly, lz in ((-45.0, 215.0, 150.0), (50.0, 140.0, 150.0), (-30.0, -40.0, 195.0)):
        out.append((lx * c - ly * s_, lx * s_ + ly * c, lz - 12.0))     # tank sits 12 cm below the FX actor
    return out


def _anchor_expr(anchors, seed):
    """Engine.Owner.Position + one of the three anchors picked by seed (40 % / 35 % / 25 %)."""
    wa = "saturate((0.40f - %s) * 10000.0f)" % seed
    wc = "saturate((%s - 0.75f) * 10000.0f)" % seed
    wb = "(1.0f - %s - %s)" % (wa, wc)
    terms = " + ".join("float3(%.1ff, %.1ff, %.1ff) * %s" % (a[0], a[1], a[2], wt)
                       for a, wt in zip(anchors, (wa, wb, wc)))
    return "Engine.Owner.Position + %s" % terms, wc


def build_wreck():
    """Burning wreck, after the owner's rulings (Memroot): the fire burns fast and chaotically with
    an opaque bright core as a low wide mass from 2-3 hull points, tongues rising and detaching at a
    steady pace, sparks; the smoke is one continuous, fairly transparent, churning plume attached to
    the flame tips. Nothing may pulse or loop on a short visible period: every flame plays Flame02
    at its own rate (20-32 fps, one loop 2.0-3.2 s, each flame living less than one loop) from its own phase with frames
    crossfaded, lifetimes and spawn points are random, and the smoke has no flipbook at all (puffs
    sample a baked billow tile, M_WreckSmoke) and moves by forces: buoyancy, drag, the rain's wind
    and engine curl noise, so neighbouring puffs part ways instead of following one path."""
    s = System("NS_WreckFire")
    wx, wy = WIND_CM_S
    wl = (wx * wx + wy * wy) ** 0.5
    n = (wx / wl, wy / wl)
    anchors = wreck_anchors()
    t = "Particles.NormalizedAge"

    # -- flame body: long-lived flames anchored on the hull, each playing the loop on its own clock.
    f = s.emitter("Fire")
    # Each flame lives shorter than one loop of its flipbook (1.3-2.1 s against 2.0-3.2 s), so no
    # flame ever repeats itself: with lives longer than a loop the fire box's luminance carried a
    # ~2.1 s autocorrelation hump (fx_motion.py), the loops of the ensemble beating together.
    s.floats(f, "EmitterUpdateScript", "SpawnRate", SpawnRate=14.0)
    s.floats(f, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=1.3, Lifetime_Max=2.1)
    pos, hatch = _anchor_expr(anchors, SD)
    width = "((135.0f + 85.0f * %s) * (1.0f - 0.3f * %s))" % (SD2, hatch)
    frame = "%s * 63.99f" % _frac("%s + Particles.Age * (20.0f + 12.0f * %s) / 64.0f" % (SD3, SD2))
    s.set_params(f, "ParticleSpawnScript", {
        "Position": pos + " + float3((rand(1.0f)-0.5f)*50.0f, (rand(1.0f)-0.5f)*50.0f, 0.0f)",
        "SpriteSize": "float2(1.0f, 2.0f) * %s" % width,
        "SpriteRotation": "(rand(1.0f)-0.5f)*10.0f",
        "SubImageIndex": frame,
    })
    s.set_params(f, "ParticleUpdateScript", {
        "SpriteSize": "float2(1.0f, 2.0f) * %s * (0.9f + 0.2f * %s)" % (width, t),
        "SubImageIndex": frame,
        "Color": "float4(1.0f, 1.0f, 1.0f, saturate(Particles.Age / 0.3f)"
                 " * saturate((Particles.Lifetime - Particles.Age) / 0.55f))",
    })
    s.renderer(f, Material={"refPath": "/Game/FX/M_WreckFire.M_WreckFire"}, SubImageSize={"x": 16, "y": 4},
               PivotInUVSpace={"x": 0.5, "y": 0.8}, bCastShadows=False, SortMode="ViewDepth")

    # -- tongues: flame pieces breaking off the top of the mass and rising away at ~2 m/s.
    g = s.emitter("Tongues")
    s.floats(g, "EmitterUpdateScript", "SpawnRate", SpawnRate=7.0)
    s.floats(g, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=0.55, Lifetime_Max=0.95)
    pos, hatch = _anchor_expr(anchors, SD)
    gw = "((45.0f + 30.0f * %s) * (1.0f - 0.3f * %s))" % (SD2, hatch)
    gframe = "%s * 63.99f" % _frac("%s + Particles.Age * (24.0f + 6.0f * %s) / 64.0f" % (SD3, SD2))
    s.set_params(g, "ParticleSpawnScript", {
        "Position": pos + " + float3((rand(1.0f)-0.5f)*80.0f, (rand(1.0f)-0.5f)*80.0f, 150.0f + rand(60.0f))",
        "Velocity": "float3(%.1ff, %.1ff, 0.0f) * 0.25f + float3((rand(1.0f)-0.5f)*40.0f, (rand(1.0f)-0.5f)*40.0f,"
                    " 170.0f + rand(80.0f))" % (wx, wy),
        "SpriteSize": "float2(1.0f, 3.0f) * %s" % gw,
        "SubImageIndex": gframe,
    })
    s.set_params(g, "ParticleUpdateScript", {
        # Stretched as it rises and thinned at the top: a tongue licking up, never a round blob.
        "SpriteSize": "float2(1.0f - 0.6f * %s, 3.0f + 1.5f * %s) * %s" % (t, t, gw),
        "SubImageIndex": gframe,
        "Color": "float4(1.0f, 0.85f, 0.75f, 0.7f * saturate(Particles.Age / 0.15f) * pow(saturate(1.0f - %s), 1.5f))" % t,
    })
    s.renderer(g, Material={"refPath": "/Game/FX/M_WreckFire.M_WreckFire"}, SubImageSize={"x": 16, "y": 4},
               bCastShadows=False, SortMode="ViewDepth")

    # -- sparks: embers thrown up out of the fire, swirled by curl noise.
    k = s.emitter("Sparks")
    s.floats(k, "EmitterUpdateScript", "SpawnRate", SpawnRate=6.0)
    s.floats(k, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=0.8, Lifetime_Max=1.9)
    pos, _ = _anchor_expr(anchors, SD)
    s.set_params(k, "ParticleSpawnScript", {
        "Position": pos + " + float3((rand(1.0f)-0.5f)*90.0f, (rand(1.0f)-0.5f)*90.0f, 60.0f + rand(100.0f))",
        "Velocity": "float3(%.1ff, %.1ff, 0.0f) * 0.35f + float3((rand(1.0f)-0.5f)*160.0f, (rand(1.0f)-0.5f)*160.0f,"
                    " 260.0f + rand(220.0f))" % (wx, wy),
        # 2-3 cm embers; the velocity-aligned sprite streaks them to ~8-12 cm.
        "SpriteSize": "float2(2.5f, 10.0f) * (0.7f + 0.6f * rand(1.0f))",
    })
    s.forces(k, curl=(450.0, 0.9), drag=0.8, force=(0.0, 0.0, -60.0))
    s.set_params(k, "ParticleUpdateScript", {
        # Blackbody cooling: yellow-white -> orange -> dull red as the ember flies.
        "Color": "float4(1.0f, lerp(0.55f, 0.12f, %s), lerp(0.18f, 0.02f, %s), pow(saturate(1.0f - %s), 1.3f))" % (t, t, t),
    })
    s.renderer(k, Material={"refPath": "/Game/FX/M_WreckSpark.M_WreckSpark"}, Alignment="VelocityAligned",
               bCastShadows=False)

    # -- smoke: one plume born at the flame tips. Many soft puffs, each fairly transparent, so the
    # density is the overlap; buoyancy 90 cm/s2 against drag 0.35 rises at ~2.6 m/s, the wind term
    # (drag x 73 cm/s along WIND_CM_S) leans it 0.365 per unit height as in Godot's WreckLayer and
    # the same way as the rain; curl noise churns it. Width 2 -> ~12 m, darkest at the base, the
    # puffs fray (erosion) and fade over the upper part of their life so the top thins to wisps.
    m = s.emitter("Smoke")
    s.floats(m, "EmitterUpdateScript", "SpawnRate", SpawnRate=10.0)
    s.floats(m, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=8.0, Lifetime_Max=12.0)
    pos, _ = _anchor_expr(anchors, SD)
    s.set_params(m, "ParticleSpawnScript", {
        "Position": pos + " + float3((rand(1.0f)-0.5f)*100.0f, (rand(1.0f)-0.5f)*100.0f, 120.0f + rand(80.0f))",
        "Velocity": "float3((rand(1.0f)-0.5f)*60.0f, (rand(1.0f)-0.5f)*60.0f, 220.0f + rand(120.0f))",
        "SpriteSize": "float2(200.0f, 200.0f)",
        "SpriteRotation": "rand(360.0f)",
    })
    drag, buoy = 0.35, 90.0
    lean_cm_s = SMOKE_LEAN * buoy / drag      # horizontal / vertical terminal speed = Godot's lean
    s.forces(m, curl=(110.0, 0.35), drag=drag,
             force=(n[0] * drag * lean_cm_s, n[1] * drag * lean_cm_s, buoy))
    w = "((180.0f + 750.0f * pow(%s, 0.6f)) * (0.75f + 0.5f * %s))" % (t, SD)
    s.set_params(m, "ParticleUpdateScript", {
        "SpriteSize": "float2(1.0f, 1.0f) * %s" % w,
        "SpriteRotation": "%s * 360.0f + (%s - 0.5f) * 30.0f * Particles.Age" % (SD, SD2),
        # R seed, G brightness, B erosion, A opacity (M_WreckSmoke reads them as such).
        # Burning fuel and rubber: a near-black column (target L* 10-25) that only greys a
        # little where it thins aloft. At 0.22-0.55 it read as white steam from z12, brighter
        # than the meadow; the tail now fades out over the middle of the life instead of the
        # last three quarters, so no detached pale puffs drift off over the yards.
        # G: height in the plume, dark brown-grey at the flames -> lit grey aloft (M_WreckSmoke
        # lerps BaseTint -> TopTint by it). B: erosion, so the downwind tail frays into wisps.
        # A: each puff fairly thin (0.36), so the column is dense only where many overlap near
        # the fire and the ground shows through it a tile downwind; it fades over the last 70 %%.
        "Color": "float4(%s, %s, 0.12f + 0.75f * pow(%s, 1.2f),"
                 " 0.36f * (0.8f + 0.4f * %s) * %s * (1.0f - %s))"
                 % (SD, _ss(0.05, 0.7, t), t, SD2, _ss(0.0, 0.015, t), _ss(0.3, 1.0, t)),
    })
    s.renderer(m, Material={"refPath": "/Game/FX/M_WreckSmoke.M_WreckSmoke"},
               bCastShadows=False, SortMode="ViewDepth")
    s.system_data(WarmupTime=14.0)
    s.system_data(WarmupTickDelta=1.0 / 15.0)        # editable only once WarmupTime > 0
    s.finish()


if __name__ == "__main__":
    which = set(sys.argv[1:]) or {"rain", "wreck"}
    if "rain" in which:
        build_rain()
    if "wreck" in which:
        build_wreck()
