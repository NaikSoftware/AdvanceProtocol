#!/usr/bin/env python3
"""Author the River Niagara systems through the editor's MCP Niagara toolset (run OUTSIDE the editor,
with the editor up on port 8011; fx_materials.py must have run first):

    python3 Tools/ue/fx_niagara.py [rain] [wreck]

NS_Rain       light-moderate rain (brief 3c): streaks ~3 m long, 5 cm wide, alpha 0.22, falling
              9.5 m/s and drifting 3.4 m/s downwind, i.e. ~20 deg slant; a 260 x 230 m box over the
              board. Density: the owner found ~850 visible streaks at the default zoom a bit dense
              (Memroot preference), so the spawn rate aims at ~600-700 on screen at z12.
NS_WreckFire  burning wreck: Flame02 flipbook tongues (16 x 4) plus a lit smoke column of
              smoke_column puffs rising ~4.5 -> 2 m/s (buoyancy) and drifting on the same wind,
              3 -> 8 m wide, ~24 m tall, ~20 deg lean (brief 4 #15, gate F1). Warm-up 14 s so a
              still never shows a young column.
WIND_CM_S is the one wind vector (rain, smoke; the foliage sway in materials.py uses its direction).
Every system is rebuilt from a template on each run (the old asset is deleted first).
"""
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mcp_tools import tool  # noqa: E402

NS = "NiagaraToolsets.NiagaraToolset_System."
FOUNTAIN = "/Niagara/DefaultAssets/Templates/Emitters/Fountain.Fountain"
TEMPLATE_SYSTEM = "/Niagara/DefaultAssets/Templates/Systems/MinimalLightweight.MinimalLightweight"
WIND_CM_S = (240.0, -240.0)     # 3.4 m/s toward the north-east: reads as a sideways lean from the yaw-45 camera
T = {
    "float": {"refPath": "/Script/Niagara.NiagaraFloat"},
    "pos": {"refPath": "/Script/Niagara.NiagaraPosition"},
    "v3": {"refPath": "/Script/CoreUObject.Vector3f"},
    "v2": {"refPath": "/Script/CoreUObject.Vector2f"},
    "color": {"refPath": "/Script/CoreUObject.LinearColor"},
    "hlsl": {"refPath": "/Script/NiagaraEditor.NiagaraExt_StackInputData_HlslExpression"},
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
                if m["bIsSetParametersModule"]:
                    ref = self._ref(em["emitterName"], "ParticleUpdateScript", m["moduleName"])
                    tool(NS + "SetModuleEnabled", {"moduleRef": ref, "bEnabled": False})
                    tool(NS + "SetModuleEnabled", {"moduleRef": ref, "bEnabled": True})

    def finish(self):
        self.recompile_update_parameters()
        st = tool(NS + "GetSystemCompileState", {"system": self.ref})
        bad = [(s["emitterName"], s["scriptName"], s["errorSummary"]) for s in st["scripts"] if s["errorSummary"]]
        if st.get("bHasErrors") or bad:
            raise RuntimeError("%s compile errors: %s" % (self.name, bad))
        print(py("import unreal\nunreal.EditorAssetLibrary.save_asset('/Game/FX/%s')" % self.name) or "saved",
              self.name)


def build_rain():
    s = System("NS_Rain")
    e = s.emitter("Rain")
    s.floats(e, "EmitterUpdateScript", "SpawnRate", SpawnRate=1000.0)
    s.floats(e, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=3.0, Lifetime_Max=3.4)
    s.set_input(e, "ParticleSpawnScript", "InitializeParticle", "Color", "color",
                {"r": 0.75, "g": 0.8, "b": 0.86, "a": 0.22})
    wx, wy = WIND_CM_S
    s.set_params(e, "ParticleSpawnScript", {
        # The box follows the actor (placed over the board centre), 3-30 m above the ground.
        "Position": "Engine.Owner.Position + float3((rand(1.0f)-0.5f)*26000.0f, (rand(1.0f)-0.5f)*23000.0f,"
                    " 300.0f + rand(1.0f)*2700.0f)",
        "Velocity": "float3(%.1ff, %.1ff, -950.0f) * (0.9f + 0.2f*rand(1.0f))" % (wx, wy),
        "SpriteSize": "float2(5.0f, 260.0f + rand(100.0f))",
    })
    s.renderer(e, Material={"refPath": "/Game/FX/M_RainStreak.M_RainStreak"}, Alignment="VelocityAligned",
               FacingMode="FaceCamera", bCastShadows=False)
    s.finish()


def build_wreck():
    s = System("NS_WreckFire")
    wx, wy = WIND_CM_S
    # Flames 1.5-3 m from the hull (brief 4 #15).
    f = s.emitter("Fire")
    s.floats(f, "EmitterUpdateScript", "SpawnRate", SpawnRate=16.0)
    s.floats(f, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=0.9, Lifetime_Max=1.4)
    s.set_params(f, "ParticleSpawnScript", {
        "Position": "Engine.Owner.Position + float3((rand(1.0f)-0.5f)*220.0f, (rand(1.0f)-0.5f)*140.0f,"
                    " 150.0f + rand(60.0f))",
        "Velocity": "float3(%.1ff, %.1ff, 110.0f + rand(60.0f)) * 0.35f" % (wx, wy),
        "SpriteSize": "float2(110.0f, 220.0f) * (0.8f + 0.5f*rand(1.0f))",
        "SpriteRotation": "(rand(1.0f)-0.5f)*16.0f",
    })
    s.set_params(f, "ParticleUpdateScript", {
        "SubImageIndex": "Particles.NormalizedAge * 63.99f",
        "Color": "float4(1.0f, 1.0f, 1.0f, saturate(Particles.NormalizedAge*8.0f) * saturate((1.0f-Particles.NormalizedAge)*2.5f))",
    })
    s.renderer(f, Material={"refPath": "/Game/FX/M_WreckFire.M_WreckFire"}, SubImageSize={"x": 16, "y": 4},
               bCastShadows=False, SortMode="ViewDepth")
    # Smoke column (gate F1): rises from the flames at ~4.5 m/s, buoyancy dying off with age, so
    # it tops out ~24 m up; widens 3 -> 8 m; drifts downwind on the rain's wind vector (WIND_CM_S),
    # the drift growing with height, so the column leans ~20 deg off vertical, never toward a camera.
    # Visible puff ~0.65 of a flipbook cell, so sprite = visible / 0.65. Per-puff alpha falls with
    # age as overlap grows (spacing shrinks while sprites widen): ~0.75 accumulated at the base,
    # <= 0.35 at the top. A lean/sideways drift of 0.3 x wind and a 7 s life give ~7 m of lean.
    k = s.emitter("Smoke")
    s.floats(k, "EmitterUpdateScript", "SpawnRate", SpawnRate=4.0)
    s.floats(k, "ParticleSpawnScript", "InitializeParticle", Lifetime_Min=6.5, Lifetime_Max=7.5)
    s.set_params(k, "ParticleSpawnScript", {
        "Position": "Engine.Owner.Position + float3((rand(1.0f)-0.5f)*120.0f, (rand(1.0f)-0.5f)*120.0f, 260.0f)",
        "Velocity": "float3(0.0f, 0.0f, 450.0f)",
        "SpriteSize": "float2(460.0f, 460.0f)",
        "SubImageIndex": "2.0f",
        "SpriteRotation": "rand(360.0f)",
    })
    s.set_params(k, "ParticleUpdateScript", {
        # Buoyancy: the rise slows from 4.5 to ~2 m/s; the wind takes the puff as it climbs.
        "Velocity": "float3(%.1ff, %.1ff, 0.0f) * (0.6f * Particles.NormalizedAge)"
                    " + float3(0.0f, 0.0f, 450.0f * (1.0f - 0.55f * Particles.NormalizedAge))" % (wx, wy),
        # Size grows 3 -> 8 m in M_WreckSmoke (world position offset by age).
        # The flipbook thins with age by itself (dense roll -> wisps).
        "SubImageIndex": "2.0f + Particles.NormalizedAge * 58.0f",
        "Color": "float4(0.5f, 0.5f, 0.51f, saturate(Particles.NormalizedAge * 10.0f)"
                 " * 0.5f * pow(saturate(1.0f - Particles.NormalizedAge), 3.5f))",
    })
    s.renderer(k, Material={"refPath": "/Game/FX/M_WreckSmoke.M_WreckSmoke"}, SubImageSize={"x": 8, "y": 8},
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
