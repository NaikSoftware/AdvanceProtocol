#!/usr/bin/env python3
"""Author the River Niagara systems through the editor's MCP Niagara toolset (run OUTSIDE the editor,
with the editor up on port 8011; fx_materials.py must have run first):

    python3 Tools/ue/fx_niagara.py [rain] [wreck]

NS_Rain       light-moderate rain (brief 3c): streaks ~3 m long, 5 cm wide, alpha 0.22, falling
              9.5 m/s and drifting 3.4 m/s downwind, i.e. ~20 deg slant; a 260 x 230 m box over the
              board. Density: the owner found ~850 visible streaks at the default zoom a bit dense
              (Memroot preference), so the spawn rate aims at ~600-700 on screen at z12.
NS_WreckFire  burning wreck: a port of the Godot wreck fire (AdvanceProtocol wreck_layer.gd), see
              build_wreck. Warm-up 14 s so a still never shows a young column.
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
SPAWN_BURST = "/Niagara/Modules/Emitter/SpawnBurst_Instantaneous.SpawnBurst_Instantaneous"
SOLVER = "/Niagara/Modules/Solvers/SolveForcesAndVelocity.SolveForcesAndVelocity"
LEVEL_ACTORS = {"NS_WreckFire": ("Wreck_Fire",), "NS_Rain": ("River_Rain", "Rain")}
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
    "int": {"refPath": "/Script/Niagara.NiagaraInt32"},
}
PARTICLE_TYPES = {"Position": "pos", "Velocity": "v3", "SpriteSize": "v2", "Color": "color",
                  "SubImageIndex": "float", "SpriteRotation": "float", "SpriteAlignment": "v3",
                  "LightRadius": "float"}


def py(code):
    here = os.path.dirname(os.path.abspath(__file__))
    out = subprocess.run([sys.executable, os.path.join(os.path.dirname(here), "mcp_call.py"), "py", "-c", code],
                         capture_output=True, text=True, timeout=300)
    return out.stdout.strip()


class System:
    def __init__(self, name):
        self.name = name
        self.path = "/Game/FX/%s.%s" % (name, name)
        if "_v" in name and "True" in py("import unreal\nstr(unreal.EditorAssetLibrary.does_asset_exist('/Game/FX/%s'))" % name):
            raise RuntimeError("%s exists: a versioned system is never deleted (it may be referenced)" % name)
        py("import unreal\nunreal.EditorAssetLibrary.delete_asset('/Game/FX/%s') if "
           "unreal.EditorAssetLibrary.does_asset_exist('/Game/FX/%s') else None\n'ok'" % (name, name))
        tool(NS + "CreateNiagaraSystem", {"assetName": name, "assetPath": "/Game/FX",
                                          "templateSystem": {"refPath": TEMPLATE_SYSTEM}})
        self.ref = {"refPath": self.path}
        self._update_params = []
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
        if sc == "ParticleUpdateScript":
            self._update_params.append((em, mod["moduleName"], exprs))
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
        """Observed: the expressions set on a particle-update SetParameters module did not run (the
        smoke sat at its spawn state, unmoving at the hull, while GetSystemCompileState said
        UpToDate) until a later edit of that module. Toggling the module off and on is NOT that
        edit: after the toggle the smoke update stayed dead; setting its inputs again after the
        build brought it to life. So every update expression is written a second time here.
        Force modules added through AddModule share the trap (the first build of the smoke had every
        puff vanish until they were toggled), and for them the toggle does work."""
        for em, mod, exprs in self._update_params:
            for k, e in exprs.items():
                self.set_input(em, "ParticleUpdateScript", mod, "Particles." + k, "hlsl", {"hlslExpression": e})
        for em in tool(NS + "GetSystemSummary", {"system": self.ref})["emitters"]:
            topo = tool(NS + "GetEmitterTopology", {"emitterRef": {"system": self.ref, "emitterName": em["emitterName"]}})
            for m in (topo.get("particleUpdateScript") or {}).get("modules", []):
                if m["moduleName"] in FORCE_MODULES:
                    ref = self._ref(em["emitterName"], "ParticleUpdateScript", m["moduleName"])
                    tool(NS + "SetModuleEnabled", {"moduleRef": ref, "bEnabled": False})
                    tool(NS + "SetModuleEnabled", {"moduleRef": ref, "bEnabled": True})

    def finish(self):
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


def build_rain(name="NS_Rain", rate=1000.0, alpha=0.15, width=4.0, length=(150.0, 60.0), bright=1.0):
    """NS_Rain for the desktop. NS_RainPhone (build_rain_phone) is the same rain for the phone build:
    the phone has no temporal AA, and a 4 cm streak is a tenth of a pixel at zoom 12 there, so it
    aliased away to nothing; its streaks are ~1.5 px wide instead."""
    s = System(name)
    e = s.emitter("Rain")
    s.floats(e, "EmitterUpdateScript", "SpawnRate", SpawnRate=rate)
    s.floats(e, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=3.0, Lifetime_Max=3.4)
    s.set_input(e, "ParticleSpawnScript", "InitializeParticle", "Color", "color",
                {"r": 0.75 * bright, "g": 0.8 * bright, "b": 0.86 * bright, "a": alpha})
    wx, wy = WIND_CM_S
    s.set_params(e, "ParticleSpawnScript", {
        # The box follows the actor (placed over the board centre), 3-30 m above the ground.
        "Position": "Engine.Owner.Position + float3((rand(1.0f)-0.5f)*26000.0f, (rand(1.0f)-0.5f)*23000.0f,"
                    " 300.0f + rand(1.0f)*2700.0f)",
        "Velocity": "float3(%.1ff, %.1ff, -950.0f) * (0.9f + 0.2f*rand(1.0f))" % (wx, wy),
        # 1.5-2.1 m, alpha 0.15: 2.6-3.6 m streaks at 0.22 read as long white scratches at z6 (gate).
        "SpriteSize": "float2(%.1ff, %.1ff + rand(%.1ff))" % (width, length[0], length[1]),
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


def _h1_py(x):
    """Godot fire.gdshader h1(): sin-free hash."""
    p = (x * 0.1031) % 1.0
    p *= p + 33.33
    p *= p + p
    return p % 1.0


def _h1(x):
    """h1() as a VM expression of the expression x."""
    p = _frac("(%s) * 0.1031f" % x)
    return _frac("2.0f * (%s * (%s + 33.33f)) * (%s * (%s + 33.33f))" % (p, p, p, p))


def _vnoise(x):
    """Godot fire.gdshader vnoise() (smooth value noise), unwrapped: the age it reads never wraps here."""
    i = "floor(%s)" % x
    f = "((%s) - floor(%s))" % (x, x)
    return "lerp(%s, %s, %s * %s * (3.0f - 2.0f * %s))" % (_h1(i), _h1(i + " + 1.0f"), f, f, f)


# Per-particle seed of a smoke puff: the fractional part of its random Lifetime (8.98-9.02 s).
# Custom attributes read in update expressions froze particles on this build (Memroot), and
# Lifetime is set once by InitializeParticle, so it is a stable per-particle random source.
SD = _frac("Particles.Lifetime * 53.17f")


# ---- the Godot wreck fire (AdvanceProtocol game/battle/wreck_layer.gd, USE_FLAME02), in cm.
# 1 tile = 8 m = 800 cm. Wreck: units_set2_medium_tank, hull 0.4083 x 0.1487 x 0.804 tiles.
TILE = 800.0
HULL_X = 0.4083 * TILE
HULL_Z = 0.804 * TILE
FLAME_W = 0.88 * HULL_X                 # FLAME_WIDTH_PER_HULL: 287 cm of flame
FIRE_FILL, FIRE_CELL_ASPECT, FIRE_BASE_V, FIRE_TIP_V = 0.55, 2.0, 0.92, 0.18
FLAME_MAX_H = 0.6 * TILE                # tongues fade out between 0.7 and 1.0 of this above the root
FLAME_SEEDS = (0.23, 0.64)              # Godot: hash(cell) % 89 / 89 + 0.41 * j
FLIPBOOK_FPS = 30.0
# Smoke column: 30 puffs, each 9 s from the flame tips to the top, 40 m high, 2.5 m -> 12 m wide
# (x 22/19: the cloud fills 19 m of the 22 m atlas cell), leaning 1.46 x wind (River 0.25).
PUFFS, PLUME_LIFE = 30, 9.0
COLUMN_HEIGHT = 40.0 * 100.0
SMOKE_CELL_PER_CLOUD = 22.0 / 19.0
COLUMN_BASE_W = 250.0 * SMOKE_CELL_PER_CLOUD
COLUMN_TOP_W = 1200.0 * SMOKE_CELL_PER_CLOUD
SMOKE_LEAN = 0.25 * 1.46
# The rise of the column's root above the flame roots: the flame tip, capped at 0.85 of FLAME_MAX_H.
SMOKE_RISE = min((FIRE_BASE_V - FIRE_TIP_V) * FIRE_CELL_ASPECT / FIRE_FILL * FLAME_W * 0.8, FLAME_MAX_H * 0.85)


# Where the vehicle burns, tank-local cm from Wreck_Fire (X across, Y along with the rear at +Y,
# Z up), and each flame's width as a share of the Godot flame (0.88 hull widths). Line traces on
# Wreck_Tank: turret roof 177-185 cm over local Y -175..+25 with the commander's hatch ~225 cm at
# (+25, -75), the engine deck ~140 cm over Y +75..+300. A burning tank in footage burns out of its
# open hatches and the engine deck; the Godot pair of full-width flames on the turret roof read
# here as one broad white block over the hull, so the main flame comes out of the turret ring by
# the hatch and a smaller one out of the engine grille.
FLAMES = (
    ((15.0, -70.0, 185.0), 0.8),        # turret ring by the open hatch: the main fire
    ((0.0, 200.0, 142.0), 0.62),        # engine deck grille
)


def wreck_roots():
    """FLAMES roots rotated into world axes, as offsets from Wreck_Fire (cm)."""
    import river_common as rc
    w = rc.WRECK
    amap = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state", "asset_map.json")))
    yaw = math.radians(w["yaw_deg"] + amap.get("yaw_offsets", {}).get(w["asset"], amap.get("yaw_offsets", {}).get("_default", 90.0)))
    c, s_ = math.cos(yaw), math.sin(yaw)
    return [(lx * c - ly * s_, lx * s_ + ly * c, lz) for (lx, ly, lz), _ in FLAMES]


# Godot light #e0702a in linear RGB; intensity calibrated on the River capture (hull glow, ground pool).
FIRE_LIGHT_RGB = (0.745, 0.162, 0.024)
FIRE_LIGHT_INTENSITY = 650.0
FIRE_LIGHT_RADIUS = 550.0
FLAME_VZ = 1.0       # sign picks which end of the card is up


def build_wreck(name="NS_WreckFire", flame=1.0, light_radius=FIRE_LIGHT_RADIUS, light_k=1.0, phone=False):
    """Burning wreck: a port of the Godot wreck fire the owner approved (wreck_layer.gd, fire.gdshader,
    the column shader), construction and numbers, driven by particle age only (no material time, so
    the sim-time MP4 shows true motion).
      Flame0/1  one persistent Flame02 flame per FLAMES root (turret ring by the hatch, engine deck),
                world-upright (turns about the vertical only), 0.8 and 0.62 of Godot's 287 cm flame,
                in a card twice as tall as wide whose cell base sits on the root; each plays the
                64-frame loop at 30 fps x its own tempo (0.8-1.2, steps of 1/16) from its own phase,
                frames crossfaded, width breathing +-10 % on smooth value noise at 4-6 cells/s.
      Smoke     30 puffs on 9 s paths from the flame tips (~400 cm above the roots) to 40 m: height
                t^0.7, width 2.9 -> 13.9 m (x1.6 at birth), wind lean 0.365, slow wander and roll,
                the JangaFX column atlas played by height, alpha 0.75 -> 0.4, gone by the top.
      Embers    Godot's ember emitter: ~7/s, 0.5-1.5 s, 1-5 m/s up in a 55 deg cone, cooling.
      Glow      a light-renderer particle over the fire: 7 m radius, #e0702a, 0.85-1.15 on slow noise
                (Godot's OmniLight flicker); it lights the hull and the ground around it.
    River is overcast (sky_clear 0): Godot draws no column shadow and no sun side on the smoke there."""
    s = System(name)
    wx, wy = WIND_CM_S
    wl = (wx * wx + wy * wy) ** 0.5
    lean = (wx / wl * SMOKE_LEAN, wy / wl * SMOKE_LEAN)
    roots = wreck_roots()
    # The main flame carries most of the fire: the column, light and embers sit nearer to it.
    centre = tuple(roots[0][i] * 0.65 + roots[1][i] * 0.35 for i in range(3))
    age = "Particles.Age"

    if phone:
        _phone_flames(s, roots, flame)
    for j, (root, sd, (_, scale)) in enumerate(zip(roots, FLAME_SEEDS, FLAMES) if not phone else ()):
        f = s.emitter("Flame%d" % j)
        tool(NS + "RemoveModule", {"moduleRef": s._ref(f, "EmitterUpdateScript", "SpawnRate")})
        mod = s.add_module(f, "EmitterUpdateScript", SPAWN_BURST)
        s.set_input(f, "EmitterUpdateScript", mod, "Spawn Count", "int", {"value": 1})
        # The template loops every 2 s and the burst fires on every loop: with immortal particles the
        # cards piled up (dozens after warm-up), each at its own phase, into one smeared opaque block.
        s.floats(f, "EmitterUpdateScript", "EmitterState", Loop_Duration=1.0e7)
        s.floats(f, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=1.0e7, Lifetime_Max=1.0e7)
        tempo = round((0.8 + 0.4 * _h1_py(sd * 17.0)) * 16.0) / 16.0
        wob = "(0.9f + 0.2f * %s)" % _vnoise("%s * %.4ff + %.4ff" % (age, 4.1 + 2.7 * sd, sd * 61.0))
        qw = "(%.3ff * %s)" % (FLAME_W * scale * flame / FIRE_FILL, wob)
        frame = "(%s * 64.0f)" % _frac("%s * %.6ff + %.4ff" % (age, FLIPBOOK_FPS * tempo / 64.0, sd))
        pos = "Engine.Owner.Position + float3(%.1ff, %.1ff, %.1ff)" % root
        size = "float2(%s, %s * %.1ff)" % (qw, qw, FIRE_CELL_ASPECT)
        color = "float4(%s, %s * %.1ff, 0.0f, 1.0f)" % (frame, qw, FIRE_CELL_ASPECT)
        # Velocity only orients the card (velocity-aligned = upright); the update overwrites Position
        # after the solver, so the flame never moves. Particles.SpriteAlignment with CustomAlignment
        # was not picked up (the card lay along the default X axis, a wide orange dome).
        s.set_params(f, "ParticleSpawnScript", {"Position": pos, "SpriteSize": size, "Color": color,
                                                "Velocity": "float3(0.0f, 0.0f, %.1ff)" % FLAME_VZ})
        s.set_params(f, "ParticleUpdateScript", {"Position": pos, "SpriteSize": size, "Color": color})
        # Upright: the card turns about the world vertical only (Godot: right = camera right in XZ).
        s.renderer(f, Material={"refPath": "/Game/FX/M_WreckFire.M_WreckFire"}, Alignment="VelocityAligned",
                   FacingMode="FaceCameraPosition", PivotInUVSpace={"x": 0.5, "y": FIRE_BASE_V},
                   bCastShadows=False, SortOrderHint=1)

    # -- smoke column: the puffs leave the flame tips evenly, 30 per 9 s, as the Godot slots k/30.
    m = s.emitter("Smoke")
    # Phone (critic s47: puffs came off detached, 20-40 px of clear air over the flames, some with
    # straight card edges): a denser, shorter-lived stream from the hull itself, 5 s, 0.7 x the
    # width growing x3 over its life, 25 m high, the atlas from a fuller frame.
    life, puffs, col_h = (5.0, 40, 2500.0) if phone else (PLUME_LIFE, PUFFS, COLUMN_HEIGHT)
    # Critic s48: a narrow grey ribbon against the desktop's broad black plume: 1.5x wider at the
    # root, rooted lower so the darkest part overlaps the flames.
    base_w, top_w = (COLUMN_BASE_W * 0.7 * 1.5, COLUMN_BASE_W * 0.7 * 3.0) if phone else (COLUMN_BASE_W, COLUMN_TOP_W)
    s.floats(m, "EmitterUpdateScript", "SpawnRate", SpawnRate=puffs / life)
    s.floats(m, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=life - 0.02, Lifetime_Max=life + 0.02)
    t = "Particles.NormalizedAge"
    birth = "(1.0f - %s)" % _ss(0.0, 0.08, t)
    h = "(pow(%s, 0.7f) * %.1ff)" % (t, col_h)
    w = "(lerp(%.1ff, %.1ff, sqrt(%s)) * (1.0f + 0.6f * %s))" % (base_w, top_w, t, birth)
    wan = "(%s * 0.3f * %s)" % (w, t)
    origin = (centre[0], centre[1], centre[2] + SMOKE_RISE * flame * (0.2 if phone else 1.0))
    pos = ("Engine.Owner.Position + float3(%.1ff, %.1ff, %.1ff)"
           " + float3(%.4ff * %s + sin(%s * 37.0f + %s * 0.35f) * %s, %.4ff * %s + cos(%s * 23.0f + %s * 0.27f) * %s, %s)"
           % (origin + (lean[0], h, SD, age, wan, lean[1], h, SD, age, wan, h)))
    alpha = ("(lerp(0.75f, 0.4f, %s) * (1.0f + 0.3f * %s) * (0.85f + 0.3f * %s) * %s * (1.0f - %s))"
             % (_ss(0.0, 0.25, t), birth, SD, _ss(0.0, 0.015, t), _ss(0.45, 1.0, t)))
    smoke = {
        "Position": pos,
        "SpriteSize": "float2(1.0f, 1.0f) * %s * (0.85f + 0.3f * %s)" % (w, SD),
        # Godot: roll = sd * 2 pi + round((sd - 0.5) * 0.4 / 0.01) * 0.01 * clock (rad); here degrees.
        "SpriteRotation": "(%s * 6.2832f + floor((%s - 0.5f) * 40.0f + 0.5f) * 0.01f * %s) * 57.2958f" % (SD, SD, age),
        # R seed, G puff age (the UV wobble's clock), B atlas frame (from frame 2: frames 0-1 are
        # nearly empty and left a gap between the flames and the column), A opacity.
        "Color": "float4(%s, %s, max(%s * 63.0f, %.1ff), %s)" % (SD, age, t, 14.0 if phone else 2.0, alpha),
    }
    s.set_params(m, "ParticleSpawnScript", smoke)
    s.set_params(m, "ParticleUpdateScript", smoke)
    s.renderer(m, Material={"refPath": "/Game/FX/M_WreckSmoke.M_WreckSmoke"}, FacingMode="FaceCameraPlane",
               bCastShadows=False, SortMode="ViewDepth", SortOrderHint=0)

    # -- embers: Godot _ember_emitter. 10 alive, 1.5 s with 65 % lifetime randomness, up in a 55 deg
    # cone at 0.15-0.6 tile/s from a 0.05-tile sphere at the fire centre, a faint (0.05 tile/s2)
    # drift, 3 cm hot dots cooling yellow -> orange -> dark red.
    k = s.emitter("Embers")
    s.floats(k, "EmitterUpdateScript", "SpawnRate", SpawnRate=7.0)
    s.floats(k, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=0.525, Lifetime_Max=1.5)
    c3 = "float3(%.1ff, %.1ff, %.1ff)" % centre
    s.set_params(k, "ParticleSpawnScript", {
        "Position": "Engine.Owner.Position + %s + float3(rand(80.0f) - 40.0f, rand(80.0f) - 40.0f, rand(80.0f) - 40.0f)" % c3,
        # Direction in a 55 deg cone about +Z, speed 120-480 cm/s.
        "Velocity": "normalize(float3(rand(2.0f) - 1.0f, rand(2.0f) - 1.0f, 1.0f)) * (120.0f + rand(360.0f))",
        "SpriteSize": "float2(1.0f, 1.0f) * (1.6f + rand(1.5f))",
    })
    s.forces(k, drag=0.2, force=(40.0, -40.0, 40.0))
    s.set_params(k, "ParticleUpdateScript", {
        "Color": "lerp(lerp(float4(1.0f, 0.85f, 0.45f, 1.0f), float4(1.0f, 0.5f, 0.15f, 0.8f), saturate(%s * 2.0f)),"
                 " float4(0.6f, 0.12f, 0.03f, 0.0f), saturate(%s * 2.0f - 1.0f))" % (t, t),
    })
    s.renderer(k, Material={"refPath": "/Game/FX/M_WreckSpark.M_WreckSpark"}, bCastShadows=False, SortOrderHint=2)

    # -- fire light: Godot's OmniLight (#e0702a, energy 2 x 0.85-1.15 smooth noise at 1.2 Hz), one
    # persistent particle with a light renderer, so the flicker runs on Niagara time like the flames
    # (a level PointLight cannot flicker, and does not advance in the sim-time MP4). Radius 7 m, not
    # Godot's 3.5: the light has to glow the hull and pool on the ground around it, as a burning
    # vehicle does in footage; at 3.5 m it only lit the turret roof.
    gl = s.emitter("Glow")
    tool(NS + "RemoveModule", {"moduleRef": s._ref(gl, "EmitterUpdateScript", "SpawnRate")})
    mod = s.add_module(gl, "EmitterUpdateScript", SPAWN_BURST)
    s.set_input(gl, "EmitterUpdateScript", mod, "Spawn Count", "int", {"value": 1})
    s.floats(gl, "EmitterUpdateScript", "EmitterState", Loop_Duration=1.0e7)
    s.floats(gl, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=1.0e7, Lifetime_Max=1.0e7)
    flick = "(0.85f + 0.3f * %s)" % _vnoise("%s * 1.2f + 13.0f" % age)
    glow = {"Position": "Engine.Owner.Position + float3(%.1ff, %.1ff, %.1ff)" % (centre[0], centre[1], centre[2] + 0.12 * TILE),
            "Color": "float4(%.3ff, %.3ff, %.3ff, 1.0f) * %.1ff * %s" % (FIRE_LIGHT_RGB + (FIRE_LIGHT_INTENSITY * light_k, flick)),
            "LightRadius": "%.1ff" % light_radius}
    s.set_params(gl, "ParticleSpawnScript", glow)
    s.set_params(gl, "ParticleUpdateScript", glow)
    tool(NS + "RemoveRenderer", {"rendererRef": s._ref(gl, renderer=0)})
    tool(NS + "AddRenderer", {"newRendererLocation": s._ref(gl), "rendererClass": {"refPath": "/Script/Niagara.NiagaraLightRendererProperties"}})
    s.renderer(gl, bUseInverseSquaredFalloff=False, bAffectsTranslucency=False)
    s.renderer(gl, defaultExponent=2.0)             # editable only once inverse-squared is off

    s.system_data(WarmupTime=14.0)
    s.system_data(WarmupTickDelta=1.0 / 15.0)        # editable only once WarmupTime > 0
    s.finish()


# Phone flames (critic s47: two static teardrop "candles" pulsing at ~0.3 s, where the desktop
# shows an irregular cluster of licks round the turret). Each site spawns short-lived Flame02
# cards continuously, each from a random frame, at its own size and lean, with a fade in and
# out: the cluster changes shape all the time and no card outlives one flipbook loop, so the
# ensemble does not beat (Memroot: lives shorter than a loop). Sites: the two roots, plus two
# beside the hatch flame, across the turret ring.
# Critic s48: two sites behind the turret filled the hull with one solid yellow-white block and hid
# the turret roof: the hatch flame stays, the other three burn out of the engine deck.
PHONE_FLAME_SITES = ((0, (0.0, 0.0), 1.0, 4.0), (1, (0.0, 0.0), 0.9, 3.0),
                     (1, (-50.0, -40.0), 0.7, 3.0), (1, (50.0, 40.0), 0.7, 3.0))
# The phone fire matches the CURRENT desktop NS_WreckFire (the Godot port, compare/unreal_v2), not
# the rejected Flame02 fire of compare/unreal: s48 (scale 0.7, alpha 1) drew 0.54x the desktop's
# flame area, s49 (0.55, 0.65) about 0.15x. Cards at 0.85 opacity, a little dimmer on ES3_1
# (M_WreckFire PhoneFireEmissive) so the core does not clip to white.
PHONE_FLAME_ALPHA = 0.85


def _phone_flames(s, roots, flame):
    nage = "Particles.NormalizedAge"
    sd1 = _frac("Particles.Lifetime * 53.17f")
    sd2 = _frac("Particles.Lifetime * 91.37f")
    sd3 = _frac("Particles.Lifetime * 27.71f")
    for j, (ri, (ox, oy), k, rate) in enumerate(PHONE_FLAME_SITES):
        root = roots[ri]
        scale = FLAMES[ri][1]
        f = s.emitter("FlameP%d" % j)
        s.floats(f, "EmitterUpdateScript", "SpawnRate", SpawnRate=rate)
        # 0.8-1.3 s: 24-39 frames of the 64-frame loop at 30 fps, never a whole loop
        s.floats(f, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=0.8, Lifetime_Max=1.3)
        qw = "(%.3ff * (0.7f + 0.6f * %s) * (0.95f + 0.1f * sin(Particles.Age * 7.0f + %s * 6.28f)))" % (
            FLAME_W * scale * flame * k / FIRE_FILL, sd2, sd1)
        frame = "(%s * 64.0f)" % _frac("Particles.Age * %.4ff + %s" % (FLIPBOOK_FPS / 64.0, sd1))
        # the CPU VM has no smoothstep(): _ss writes it out
        fade = "(%s * (1.0f - %s))" % (_ss(0.0, 0.15, nage), _ss(0.6, 1.0, nage))
        pos = ("Engine.Owner.Position + float3(%.1ff + (%s - 0.5f) * 30.0f, %.1ff + (%s - 0.5f) * 30.0f, %.1ff)"
               % (root[0] + ox, sd3, root[1] + oy, sd2, root[2]))
        size = "float2(%s, %s * %.1ff)" % (qw, qw, FIRE_CELL_ASPECT)
        color = "float4(%s, %s * %.1ff, 0.0f, %s * %.2ff)" % (frame, qw, FIRE_CELL_ASPECT, fade, PHONE_FLAME_ALPHA)
        # The lean: velocity only orients the velocity-aligned card, +-20 deg off the vertical.
        vel = "float3((%s - 0.5f) * 0.7f, (%s - 0.5f) * 0.7f, 1.0f) * %.1ff" % (sd2, sd3, FLAME_VZ)
        s.set_params(f, "ParticleSpawnScript", {"Position": pos, "SpriteSize": size, "Color": color, "Velocity": vel})
        s.set_params(f, "ParticleUpdateScript", {"Position": pos, "SpriteSize": size, "Color": color, "Velocity": vel})
        s.renderer(f, Material={"refPath": "/Game/FX/M_WreckFire.M_WreckFire"}, Alignment="VelocityAligned",
                   FacingMode="FaceCameraPosition", PivotInUVSpace={"x": 0.5, "y": FIRE_BASE_V},
                   bCastShadows=False, SortOrderHint=1)


def build_rain_phone():
    # The desktop streak (colour 0.8 x Brightness 90 under the 1/217 manual exposure) comes out
    # ~0.33 grey: Lumen's dim overcast ground sits below it. The phone's sunlit ground is about as
    # bright, so the same streak vanished into it (5.8k live particles, nothing on screen). x3
    # brings the streak to ~1.0, a white scratch over any ground.
    build_rain("NS_RainPhone", rate=1800.0, alpha=0.8, width=30.0, length=(260.0, 90.0), bright=3.0)


if __name__ == "__main__":
    which = set(sys.argv[1:]) or {"rain", "wreck"}
    if "rain" in which:
        build_rain()
    if "rain_phone" in which:
        build_rain_phone()
    if "wreck" in which:
        build_wreck()
    if "wreck_phone" in which:
        # Phone critic (round 5): at the phone's zoom the flame read twice too big over the hull,
        # and the hull wanted a warm flickering light about a tile across. Niagara lights cast no
        # shadow; phone_map.py links this copy on River_Phone only. At the desktop intensity the
        # phone showed no warm cast at all on the hull or the ground (s41).
        # Round 7: rebuilt at 0.7 x from the desktop structure, a flame cluster and a continuous
        # stream (phone=True); the light 0.7 tile, it washed the grass brown-orange wider than the
        # desktop at 1 tile x4.
        # Each build goes to a new NS_WreckFirePhone_v<N>: deleting the referenced system hung the
        # editor on a hidden dialog (round 7). phone_map.py takes the highest version.
        n = 1
        while py("import unreal\nstr(unreal.EditorAssetLibrary.does_asset_exist('/Game/FX/NS_WreckFirePhone_v%d'))" % n).strip().strip("'") == "True":
            n += 1
        # Flames 0.75, between two estimates of 0.7-1.0x the current desktop fire's area
        # (unreal_v2): 0.9 rendered 1.6x it on the desktop, and s48 at 0.7 drew 0.54x on the phone.
        # The hull was unlit, L30 against the desktop's 40: light x 4 (x 5 pooled orange over
        # the ground round the hull).
        build_wreck("NS_WreckFirePhone_v%d" % n, flame=0.75, light_radius=0.7 * TILE, light_k=4.0, phone=True)
