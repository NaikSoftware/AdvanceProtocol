"""Phone-only assets for /Game/Maps/River_Phone (called from phone_map.py, headless; River and its
desktop assets are never touched). Everything lives under /Game/Phone.

  ground   T_PhoneGround_{C,N,RSA} (phone_ground_bake.py + phone_ground_stitch.py) and
           M_PhoneLandscape: three board-sized texture samples instead of M_RiverLandscape's
           11-layer blend. On the Pixel, hiding the landscape took the GPU frame from 35 to 12 ms.
  sky      SM sky dome with M_PhoneSky (unlit, IsSky, SkyAtmosphere view luminance): on mobile the
           SkyAtmosphere draws no sky pixels without one (bMobileMissingSkyMaterial), the sky
           corner of the frame stayed grey.
  river    SM_PhoneRiver, one ribbon mesh along river_spline.json at the water body's surface
           (z - 40 cm, full width, the terrain makes the shoreline), and M_PhoneWater, opaque and
           glossy: on mobile the WaterBodyRiver's single-layer-water material falls back to the
           translucent pass and draws nothing visible.
"""
import json
import math
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)
import ue_util as uu  # noqa: E402

MEL = unreal.MaterialEditingLibrary
DIR = "/Game/Phone"
GROUND_PNG = os.path.join(os.path.dirname(_HERE), "out", "phone_ground")
BOARD = (-10000.0, -10000.0, 40000.0)    # landscape X0, Y0, size (cm); phone_ground_bake.py
WATER_DROP_CM = 40.0                     # build_level.WATER_DROP_CM


def log(msg):
    unreal.log("[phone_assets] " + msg)


# --------------------------------------------------------------------------- helpers

def new_material(name):
    path = DIR + "/" + name
    mat = uu.load(path)
    if mat is None:
        uu.ensure_dir(DIR)
        mat = uu.asset_tools().create_asset(name, DIR, unreal.Material, unreal.MaterialFactoryNew())
    MEL.delete_all_material_expressions(mat)
    return mat


def node(mat, cls, x=-600, y=0, **props):
    e = MEL.create_material_expression(mat, cls, x, y)
    for k, v in props.items():
        e.set_editor_property(k, v)
    return e


def link(a, b, inp="", out=""):
    if not MEL.connect_material_expressions(a, out, b, inp):
        raise RuntimeError("link %s.%s -> %s.%s failed" % (a.get_name(), out, b.get_name(), inp))


def custom(mat, code, ins, otype="CMOT_FLOAT3", x=-200, y=0, desc="Custom"):
    e = node(mat, unreal.MaterialExpressionCustom, x, y, code=code, description=desc,
             output_type=getattr(unreal.CustomMaterialOutputType, otype))
    cis = []
    for n, _ in ins:
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", n)
        cis.append(ci)
    e.set_editor_property("inputs", cis)
    for n, src in ins:
        if isinstance(src, tuple):
            link(src[0], e, n, src[1])
        else:
            link(src, e, n)
    return e


def tex_object(mat, path, y):
    t = uu.load(path)
    if t is None:
        raise RuntimeError("missing texture " + path)
    return node(mat, unreal.MaterialExpressionTextureObject, -900, y, texture=t)


def finish(mat):
    MEL.recompile_material(mat)
    uu.save(mat)


def import_png(src, name, srgb, comp, max_size=0):
    task = unreal.AssetImportTask()
    task.set_editor_property("filename", src)
    task.set_editor_property("destination_path", DIR)
    task.set_editor_property("destination_name", name)
    task.set_editor_property("replace_existing", True)
    task.set_editor_property("automated", True)
    task.set_editor_property("save", False)
    uu.asset_tools().import_asset_tasks([task])
    tex = unreal.load_asset(DIR + "/" + name)
    if tex is None:
        raise RuntimeError("import failed: %s" % src)
    props = {"srgb": srgb, "compression_settings": getattr(unreal.TextureCompressionSettings, comp),
             "virtual_texture_streaming": False, "lod_group": unreal.TextureGroup.TEXTUREGROUP_WORLD,
             "address_x": unreal.TextureAddress.TA_CLAMP, "address_y": unreal.TextureAddress.TA_CLAMP,
             # The landscape samples it at world-position UVs, so the streamer cannot see its texel
             # density and kept a low mip on the phone (a blurred board): keep every mip resident.
             "never_stream": True}
    if max_size:
        props["max_texture_size"] = max_size
    uu.set_props(tex, props, None, name)
    uu.save(tex)
    return tex


# Rain hitting water: each ~60 cm cell (two offset layers) drops one ring that grows to ~28 cm and
# fades, at a random phase. Gives the ring's slope (a 2D normal tilt) in OUT, so it shows as moving
# glints in the sky reflection. Pasted into the river and ground custom nodes (a Custom node
# cannot declare a function).
def rain_rings(p, t, out):
    return r"""
float2 OUT = 0;
[unroll] for (int L = 0; L < 2; L++)
{
    float2 rp = (P) + L * float2(0.37, 0.61);
    float2 rc = floor(rp);
    float rh = frac(sin(dot(rc, float2(12.9898, 78.233)) + L * 3.1) * 43758.5453);
    float ph = frac((T) * 0.85 + rh);
    float2 ro = (float2(frac(rh * 7.13), frac(rh * 3.71)) - 0.5) * 0.5;
    float2 dv = frac(rp) - 0.5 - ro;
    float rr = length(dv);
    float rx = (rr - ph * 0.45) / 0.035;
    OUT += dv / max(rr, 1e-3) * exp(-rx * rx) * (1.0 - ph) * (1.0 - ph);
}
""".replace("OUT", out).replace("(P)", "(" + p + ")").replace("(T)", "(" + t + ")")


# --------------------------------------------------------------------------- ground

GROUND_HLSL = r"""
float2 uv = float2((WP.y - B.y) / B.z, (B.x + B.z - WP.x) / B.z);
return float3(uv, 0);
"""


GLOSS_HLSL = r"""
float k = saturate((C.b / max(C.r, 0.004) - 0.75) * 3.0);
return lerp(RM, RG, k);
"""


PUDDLE_RAIN_HLSL = r"""
float k = saturate((C.b / max(C.r, 0.004) - 0.75) * 3.0);
if (k < 0.01) return 0;
""" + rain_rings("WP.xy / 62.0", "T", "rn") + r"""
float b = saturate(rn.x * 0.7 - rn.y * 0.7) + 0.35 * length(rn);
return float3(0.78, 0.82, 0.86) * (b * k * Amount * Exposure);
"""


def build_ground():
    src = {k: os.path.join(GROUND_PNG, "T_PhoneGround_%s.png" % k) for k in ("CA", "N")}
    src["D"] = os.path.join(GROUND_PNG, "T_PhoneRiverDepth.png")
    if not all(os.path.exists(p) for p in src.values()):
        log("no baked ground textures in %s (run phone_ground_stitch.py, phone_ground_ao.py): "
            "phone keeps M_RiverLandscape" % GROUND_PNG)
        return None
    if os.environ.get("PHONE_REIMPORT_GROUND") == "1" or uu.load(DIR + "/T_PhoneRiverDepth") is None:
        # CA: base colour, sky occlusion in alpha (phone_ground_ao.py).
        import_png(src["CA"], "T_PhoneGround_C", True, "TC_DEFAULT")
        import_png(src["N"], "T_PhoneGround_N", False, "TC_NORMALMAP")
        import_png(src["D"], "T_PhoneRiverDepth", False, "TC_DEFAULT")   # R depth, G water shade
    mat = new_material("M_PhoneLandscape")
    mat.set_editor_property("tangent_space_normal", False)    # the bake holds world normals
    wp = node(mat, unreal.MaterialExpressionWorldPosition, -1400, 0)
    b = node(mat, unreal.MaterialExpressionConstant3Vector, -1400, 150,
             constant=unreal.LinearColor(BOARD[0], BOARD[1], BOARD[2], 0))
    uv3 = custom(mat, GROUND_HLSL, [("WP", wp), ("B", b)], x=-1100, desc="BoardUV")
    uv = node(mat, unreal.MaterialExpressionComponentMask, -950, 0, r=True, g=True)
    link(uv3, uv)
    out = {}
    for k, y, st in (("C", -300, "SAMPLERTYPE_COLOR"), ("N", 0, "SAMPLERTYPE_NORMAL")):
        s = node(mat, unreal.MaterialExpressionTextureSample, -600, y, texture=uu.load(DIR + "/T_PhoneGround_" + k),
                 sampler_type=getattr(unreal.MaterialSamplerType, st))
        link(uv, s, "UVs")
        out[k] = s
    MEL.connect_material_property(out["C"], "RGB", unreal.MaterialProperty.MP_BASE_COLOR)
    # Baked sky occlusion (houses, crowns, fences, ditches): on mobile the AO pin scales the sky
    # light only, so the sun and its CSM shadows are not darkened twice.
    MEL.connect_material_property(out["C"], "A", unreal.MaterialProperty.MP_AMBIENT_OCCLUSION)
    # Close-up relief: a tiling withered-grass normal (2.5 m) over the baked board normal, so the
    # sun has grain to catch between the baked 10 cm texels; the mips fade it out with distance.
    dt = node(mat, unreal.MaterialExpressionTextureSample, -600, 150,
              texture=uu.load("/Game/Textures/withered_grass/T_withered_grass_normal_gl"),
              sampler_type=unreal.MaterialSamplerType.SAMPLERTYPE_NORMAL)
    duv = custom(mat, "return WP.xy / 250.0;", [("WP", wp)], otype="CMOT_FLOAT2", x=-900, y=150, desc="DetailUV")
    link(duv, dt, "UVs")
    nrm = custom(mat, "return normalize(N + float3(Dn.xy * S, 0.0));",
                 [("N", (out["N"], "RGB")), ("Dn", (dt, "RGB")),
                  ("S", node(mat, unreal.MaterialExpressionScalarParameter, -900, 250, parameter_name="DetailNormal", default_value=0.55))],
                 x=-300, y=0, desc="DetailNormal")
    MEL.connect_material_property(nrm, "", unreal.MaterialProperty.MP_NORMAL)
    # Roughness is not baked (a SceneCapture has no source for it). Asphalt and puddles are the
    # only cool-toned ground (blue >= red; meadow, plough and mud are ochre, blue/red 0.3-0.5),
    # and on the desktop they read grey only through their sky sheen: give them their gloss back
    # from that tint, matte everywhere else.
    gl = custom(mat, GLOSS_HLSL, [("C", (out["C"], "RGB")),
                                  ("RM", node(mat, unreal.MaterialExpressionScalarParameter, -900, 300, parameter_name="RoughMatte", default_value=0.8)),
                                  ("RG", node(mat, unreal.MaterialExpressionScalarParameter, -900, 400, parameter_name="RoughGloss", default_value=0.3))],
                otype="CMOT_FLOAT1", x=-300, y=300, desc="GlossFromTint")
    MEL.connect_material_property(gl, "", unreal.MaterialProperty.MP_ROUGHNESS)
    # Rain on the puddles and the wet asphalt (the same cool-tint mask as the gloss): expanding
    # ring glints, so the rain reads on the ground too, not only in the air.
    import fx_materials
    pr = custom(mat, PUDDLE_RAIN_HLSL, [
        ("C", (out["C"], "RGB")), ("WP", wp), ("T", node(mat, unreal.MaterialExpressionTime, -900, 600)),
        ("Amount", node(mat, unreal.MaterialExpressionScalarParameter, -900, 700, parameter_name="PuddleRain", default_value=0.16)),
        ("Exposure", node(mat, unreal.MaterialExpressionScalarParameter, -900, 800, parameter_name="ExposureInv",
                          default_value=fx_materials.SCENE_EXPOSURE_INV))],
        x=-300, y=600, desc="PuddleRain")
    MEL.connect_material_property(pr, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    log("M_PhoneLandscape built")
    return mat


# --------------------------------------------------------------------------- sky

def build_sky():
    mat = new_material("M_PhoneSky")
    uu.set_props(mat, {"shading_model": unreal.MaterialShadingModel.MSM_UNLIT, "is_sky": True,
                       "two_sided": True}, None, "M_PhoneSky")
    lum = node(mat, unreal.MaterialExpressionSkyAtmosphereViewLuminance, -600, 0)
    # Below the horizon the atmosphere is black. The zoom-20 fly-over near a board corner looks
    # past the landscape and haze skirt, and the frame corner went black: fill it with the haze grey
    # the height fog shows there (~(100, 112, 116) on screen), fading in over 3 degrees.
    cam = node(mat, unreal.MaterialExpressionCameraVectorWS, -800, 200)
    import fx_materials
    sky = custom(mat, "float3 h = float3(0.105, 0.135, 0.150) * E;\n"
                      "return lerp(h, L, saturate(-C.z * 20.0 + 0.5));",
                 [("L", lum), ("C", cam),
                  ("E", node(mat, unreal.MaterialExpressionScalarParameter, -800, 300, parameter_name="HazeExposure",
                             default_value=fx_materials.SCENE_EXPOSURE_INV))], desc="SkyOrHaze")
    MEL.connect_material_property(sky, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    return mat


# --------------------------------------------------------------------------- river

# Ripples run downstream in the ribbon's own UV space (U = metres along the river, V = metres
# across), so they follow every bend without a flow map, and the tangent frame UE builds from those
# UVs turns the normal into world space. Two normal maps at different scales and speeds.
RIPPLE_HLSL = r"""
float2 a = Texture2DSample(NA, NASampler, UV * float2(0.16, 0.16) + float2(-T * 0.045, 0.0)).xy * 2.0 - 1.0;
float2 b = Texture2DSample(NB, NBSampler, UV * float2(0.31, 0.34) + float2(-T * 0.071, 0.21)).xy * 2.0 - 1.0;
float2 c = Texture2DSample(NB, NBSampler, UV * float2(0.09, 0.11) + float2(-T * 0.022, 0.57)).xy * 2.0 - 1.0;
""" + rain_rings("UV * 1.6", "T", "rn") + r"""
return normalize(float3((a * 0.55 + b * 0.35 + c * 0.45) * S + rn * Rain, 1.0));
"""

# Everything the river shows, in one place. D: water depth 0..1 of DEPTH_RANGE (T_PhoneRiverDepth),
# G: ground colour with sky occlusion in alpha (T_PhoneGround_C, the same texel as the bank),
# N: the ripple normal in tangent space, TW: its world-space twin, V: direction to the camera.
# Returns base colour in xyz; the emissive sky reflection is the second custom node.
WATER_BODY_HLSL = r"""
float d = saturate(D * 2.0);                  // 0 at the bank, 1 from 1 m down
float sh = 1.0 - smoothstep(0.0, 0.55, d);    // shallows weight
float3 deep = Deep, bank = Bank;
float3 body = lerp(deep, bank, sh * sh);
// Thin water over the bed: the bank's own soil shows through, soaked and dark.
float thin = 1.0 - smoothstep(0.0, 0.10, d);
body = lerp(body, G.rgb * 0.45, thin * 0.8);
// Foam / wet scum line hugging the waterline, broken by the ripple pattern.
float wl = smoothstep(0.012, 0.05, d) * (1.0 - smoothstep(0.05, 0.13, d));
float brk = saturate(0.5 + 2.5 * (N.x * 0.7 + N.y * 0.7));
body = lerp(body, FoamCol, wl * brk * Foam);
return body;
"""

WATER_REFL_HLSL = r"""
float d = saturate(D * 2.0);
float3 n = normalize(TW);
float3 v = normalize(V);
float3 r = reflect(-v, n);
// Overcast sky: bright, slightly cool near the zenith, greyer toward the horizon.
float up = saturate(r.z);
float3 sky = lerp(SkyHorizon, SkyZenith, sqrt(up));
float ndv = saturate(dot(n, v));
float f = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
f = saturate(f * FresnelBoost + FresnelBase);
// Banks, reeds and bridges stand between this water and the sky: the ground's sky occlusion
// darkens the reflection beside them, and the shallows reflect less than open water.
float occ = lerp(0.35, 1.0, G.a);
float open = lerp(0.55, 1.0, smoothstep(0.0, 0.35, d));
// A little sparkle where the ripples tilt toward the sky's bright part.
float glint = pow(saturate(dot(r, normalize(float3(-0.3, -0.2, 1.0)))), 24.0) * Glint;
return (sky * f * occ * open + glint * SkyZenith) * Exposure;
"""


def build_water_material():
    mat = new_material("M_PhoneWater")
    # Two-sided only as a guard: a wrong winding must not make the river vanish.
    uu.set_props(mat, {"tangent_space_normal": True, "two_sided": True}, None, "M_PhoneWater")
    g = mat
    import fx_materials
    exp_inv = fx_materials.SCENE_EXPOSURE_INV
    tc = node(g, unreal.MaterialExpressionTextureCoordinate, -1400, 0)
    t = node(g, unreal.MaterialExpressionTime, -1400, 120)
    na = tex_object(g, "/Game/FX/Textures/T_water_normal_a", 300)
    nb = tex_object(g, "/Game/FX/Textures/T_water_normal_b", 450)
    # Ripples, rings, glint and Fresnel cut back after the critic (s7): 7x the desktop ripple
    # contrast read as foil. Deep colour from the desktop water (river_water.py).
    s = node(g, unreal.MaterialExpressionScalarParameter, -1200, 600, parameter_name="RippleStrength", default_value=0.06)
    rain = node(g, unreal.MaterialExpressionScalarParameter, -1200, 700, parameter_name="RainRings", default_value=0.35)
    n = custom(g, RIPPLE_HLSL, [("UV", tc), ("T", t), ("NA", na), ("NB", nb), ("S", s), ("Rain", rain)], x=-900, desc="Ripples")
    # The ribbon is flat: its world normal is the tangent one turned about Z, and the sky
    # gradient and Fresnel do not care about that turn. (A Tangent->World Transform node here gave
    # a broken vector on the phone: the whole river came out flat white.)
    tw = n
    # Board UV of this pixel (as the ground), for the depth map and the bank texel.
    wp = node(g, unreal.MaterialExpressionWorldPosition, -1600, -400)
    b = node(g, unreal.MaterialExpressionConstant3Vector, -1600, -250,
             constant=unreal.LinearColor(BOARD[0], BOARD[1], BOARD[2], 0))
    uv3 = custom(g, GROUND_HLSL, [("WP", wp), ("B", b)], x=-1400, y=-400, desc="BoardUV")
    buv = node(g, unreal.MaterialExpressionComponentMask, -1250, -400, r=True, g=True)
    link(uv3, buv)
    dtex = node(g, unreal.MaterialExpressionTextureSample, -1000, -500, texture=uu.load(DIR + "/T_PhoneRiverDepth"),
                sampler_type=unreal.MaterialSamplerType.SAMPLERTYPE_LINEAR_COLOR)
    link(buv, dtex, "UVs")
    gtex = node(g, unreal.MaterialExpressionTextureSample, -1000, -300, texture=uu.load(DIR + "/T_PhoneGround_C"),
                sampler_type=unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
    link(buv, gtex, "UVs")
    gcol = node(g, unreal.MaterialExpressionAppendVector, -800, -300)
    link(gtex, gcol, "A", "RGB")
    link(gtex, gcol, "B", "A")

    def vp(name, c, y):
        return node(g, unreal.MaterialExpressionVectorParameter, -900, y, parameter_name=name,
                    default_value=unreal.LinearColor(c[0], c[1], c[2], 1))

    def sp(name, v, y):
        return node(g, unreal.MaterialExpressionScalarParameter, -900, y, parameter_name=name, default_value=v)
    body = custom(g, WATER_BODY_HLSL, [
        ("D", (dtex, "R")), ("G", gcol), ("N", n),
        ("Deep", vp("DeepColor", (0.052, 0.055, 0.045), -900)),
        ("Bank", vp("BankColor", (0.060, 0.050, 0.030), -800)),
        ("FoamCol", vp("FoamColor", (0.20, 0.19, 0.16), -700)),
        ("Foam", sp("Foam", 0.55, -650))], x=-400, y=-500, desc="WaterBody")
    cam = node(g, unreal.MaterialExpressionCameraVectorWS, -700, 400)
    refl = custom(g, WATER_REFL_HLSL, [
        ("D", (dtex, "R")), ("G", gcol), ("TW", tw), ("V", cam),
        # Olive-grey like the desktop river (critic: "grey hammered metal"), not the blue sky.
        ("SkyHorizon", vp("SkyHorizon", (0.29, 0.29, 0.25), 500)),
        ("SkyZenith", vp("SkyZenith", (0.44, 0.45, 0.41), 600)),
        ("FresnelBoost", sp("FresnelBoost", 1.4, 700)),
        ("FresnelBase", sp("FresnelBase", 0.10, 750)),
        ("Glint", sp("Glint", 0.06, 800)),
        ("Exposure", sp("ReflExposure", exp_inv, 850))], x=-400, y=300, desc="SkyReflection")
    # Baked shade on the water (bridges, banks, crowns; T_PhoneRiverDepth G): both the body and the
    # sky it reflects, since under a deck the water mirrors the deck's dark underside.
    ws = custom(g, "return lerp(1.0, S, K);", [("S", (dtex, "G")), ("K", sp("WaterShade", 1.0, 900))],
                otype="CMOT_FLOAT1", x=-200, y=0, desc="WaterShade")
    body_s = node(g, unreal.MaterialExpressionMultiply, -100, -500)
    link(body, body_s, "A"); link(ws, body_s, "B")
    refl_s = node(g, unreal.MaterialExpressionMultiply, -100, 300)
    link(refl, refl_s, "A"); link(ws, refl_s, "B")
    MEL.connect_material_property(body_s, "", unreal.MaterialProperty.MP_BASE_COLOR)
    MEL.connect_material_property(refl_s, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    MEL.connect_material_property(n, "", unreal.MaterialProperty.MP_NORMAL)
    MEL.connect_material_property(sp("Roughness", 0.35, -100), "", unreal.MaterialProperty.MP_ROUGHNESS)
    MEL.connect_material_property(sp("Specular", 0.25, 0), "", unreal.MaterialProperty.MP_SPECULAR)
    finish(mat)
    return mat


def _catmull(p0, p1, p2, p3, t):
    t2, t3 = t * t, t * t * t
    return tuple(0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2 +
                        (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t3) for k in range(len(p1)))


def river_strip(sub=2, across=6):
    import river_common as rc
    pts = rc.load_river_points()["points"]
    P = [(p["x_cm"], p["y_cm"], p["z_cm"] - WATER_DROP_CM, p["width_cm"]) for p in pts]
    dense = []
    for i in range(len(P) - 1):
        p0, p1, p2, p3 = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
        for s in range(sub):
            dense.append(_catmull(p0, p1, p2, p3, s / float(sub)))
    dense.append(P[-1])
    rows = []
    along = 0.0
    for i, p in enumerate(dense):
        a, b = dense[max(i - 1, 0)], dense[min(i + 1, len(dense) - 1)]
        tx, ty = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tx, ty) or 1.0
        nx, ny = -ty / ln, tx / ln
        if i:
            along += math.hypot(p[0] - dense[i - 1][0], p[1] - dense[i - 1][1])
        row = []
        for k in range(across + 1):
            f = k / float(across) - 0.5
            # UV in metres: U along the river (the flow), V across it.
            row.append((p[0] + nx * f * p[3], p[1] + ny * f * p[3], p[2], along / 100.0, f * p[3] / 100.0))
        rows.append(row)
    return rows


def build_river_mesh():
    rows = river_strip()
    path = DIR + "/SM_PhoneRiver"
    sm = uu.load(path)
    if sm is None:
        uu.ensure_dir(DIR)
        sm = uu.asset_tools().create_asset("SM_PhoneRiver", DIR, unreal.StaticMesh, None)
    smd = unreal.StaticMesh.create_static_mesh_description(sm)
    pg = smd.create_polygon_group()
    vid = []
    for r in rows:
        vr = []
        for (x, y, z, _u, _v) in r:
            v = smd.create_vertex()
            smd.set_vertex_position(v, unreal.Vector(x, y, z))
            vr.append(v)
        vid.append(vr)
    ntri = 0
    for i in range(len(rows) - 1):
        for k in range(len(rows[i]) - 1):
            quad = [vid[i][k], vid[i + 1][k], vid[i + 1][k + 1], vid[i][k + 1]]
            quv = [rows[i][k][3:], rows[i + 1][k][3:], rows[i + 1][k + 1][3:], rows[i][k + 1][3:]]
            for tri in ((0, 1, 2), (0, 2, 3)):
                vis = []
                for q in tri:
                    vi = smd.create_vertex_instance(quad[q])
                    smd.set_vertex_instance_uv(vi, unreal.Vector2D(quv[q][0], quv[q][1]), 0)
                    vis.append(vi)
                # winding: UE front faces are clockwise seen from the front (+Z here)
                smd.create_triangle(pg, [vis[0], vis[2], vis[1]] if os.environ.get("PHONE_RIVER_FLIP") else vis)
                ntri += 1
    sm.build_from_static_mesh_descriptions([smd], False, True)
    try:
        sm.set_material(0, uu.load(DIR + "/M_PhoneWater"))
    except Exception:  # noqa: BLE001
        mats = sm.get_editor_property("static_materials")
        if mats:
            mats[0].set_editor_property("material_interface", uu.load(DIR + "/M_PhoneWater"))
            sm.set_editor_property("static_materials", mats)
    uu.save(sm)
    log("SM_PhoneRiver: %d rows, %d triangles" % (len(rows), ntri))
    return sm


# --------------------------------------------------------------------------- rain

# The Godot River rain, ported (AdvanceProtocol game/battle/look/weather_rig.gd and
# shaders/rain.gdshader; the owner's pick over every Niagara and card attempt). NS_RainPhone
# simulated its particles on the phone but drew nothing.
#
# One static mesh of RAIN_GRID drop quads. All four corners of a quad sit within 3 cm of the
# drop's grid index x 10 cm, and the material moves them with world position offset: the grid
# stands over world cells of RAIN_CELL tiles around the camera's focus, at a power-of-two stride
# for the zoom, and each world cell owns one drop whose place in each RAIN_CYCLE depends only on
# the cell and the cycle, so panning keeps every drop where it is in the world. Cells are ranked,
# and only the lowest `keep` draw, so the screen density stays the same at every zoom. The streak
# is the drop's path over RAIN_EXPOSURE s, RAIN_QUAD_PX wide on screen. Godot constants, in
# tiles (8 m): RAIN_BOX (2, 0.85, 2) zooms, RAIN_FAR 1.0242, RAIN_FALL 5.6 x (zoom/6)^1.28,
# RAIN_EXPOSURE 0.033 s, RAIN_CYCLE 0.25 s, RAIN_LIFE 0.2 s, RAIN_LAYERS 8, River rain_amount 6272
# (28 x 8 x 28), wind 0.25 along the frame's right axis (here the smoke's wind direction),
# quad_px 3, tint (0.66, 0.69, 0.72, 0.08).
# Beyond Godot: each drop has its own length (x0.75-1.35) and brightness (x0.6-1.5).
RAIN_GRID = (28, 8, 28)
RAIN_GROUND_Z = 0.0
RAIN_DEBUG = float(os.environ.get("PHONE_RAIN_DEBUG", "0"))   # 1: every drop drawn, opaque-ish

RAIN_FUNCS = r"""
struct FRain {
    static float H2(float2 p) {
        float3 p3 = frac(float3(p.xyx) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return frac((p3.x + p3.y) * p3.z);
    }
    static float H3(float3 p3) {
        p3 = frac(p3 * 0.1031);
        p3 += dot(p3, p3.zyx + 31.32);
        return frac((p3.x + p3.y) * p3.z);
    }
    static float Rank(float3 wc) {
        float lvl = 0.0;
        for (int i = 1; i <= 5; i++) {
            float m = exp2((float)i);
            if (abs(wc.x - m * floor(wc.x / m)) > 0.5 || abs(wc.y - m * floor(wc.y / m)) > 0.5
                    || abs(wc.z - m * floor(wc.z / m)) > 0.5) break;
            lvl = (float)i;
        }
        float u = H3(wc);
        if (lvl >= 5.0) return u * pow(8.0, -5.0);
        return pow(8.0, -(lvl + 1.0)) * (1.0 + 7.0 * u);
    }
};
"""

RAIN_BODY = r"""
const float TILE = 800.0;
const float3 GRID = float3(28.0, 8.0, 28.0);
const float3 BOX = float3(2.0, 0.85, 2.0);
const float3 CELL = BOX * 6.0 / GRID;
float3 F = ResolvedView.ViewForward;
float tanY = 1.0 / ResolvedView.ViewToClip[1][1];
float tF = (Cam.z - G) / max(-F.z, 0.05);
float zoom = max(2.0 * tF * tanY / TILE, 1.0);
// Godot space, tiles: x = UE x, y = height over the ground, z = UE y.
float2 fo = (Cam.xy + F.xy * tF) / TILE;
float3 lo = float3(fo.x - 1.0242 * zoom, 0.0, fo.y - 1.0242 * zoom);
float3 bs = BOX * zoom;
float stride = 1.0;
for (int i = 0; i < 5; i++) {
    if ((GRID.x - 1.0) * CELL.x * stride < bs.x || (GRID.z - 1.0) * CELL.z * stride < bs.z
            || GRID.y * CELL.y * stride < bs.y) stride *= 2.0;
}
float3 org = float3(floor(lo.x / (CELL.x * stride)) * stride, 0.0, floor(lo.z / (CELL.z * stride)) * stride);
float mg = (GRID.x - 1.0) / GRID.x;
float keep = mg * mg * mg / 8.0 * pow(6.0 / zoom, 3.0);
float3 gi = float3(round(WP.x / 10.0), round(WP.z / 10.0), round(WP.y / 10.0));
// The quad corner from the vertex's offset off its drop's grid point (+-3 cm in x and z): the
// mesh's UVs came out zero from StaticMeshDescription.set_vertex_instance_uv.
float2 UV = saturate(float2(WP.x - gi.x * 10.0, WP.z - gi.y * 10.0) / 6.0 + 0.5);
float3 wc = org + gi * stride;
float3 hide = Cam - F * 50.0;   // behind the camera: the quad collapses and draws nothing
float3 outp = hide;
float vis = 0.0;
if (Dbg > 0.5 || FRain::Rank(wc) < keep) {
    float fall = 5.6 * pow(zoom / 6.0, 1.28);
    float3 vel = float3(Wind.x * 0.25 * fall, -fall, Wind.y * 0.25 * fall);
    float ph = T / 0.25 + FRain::H2(wc.xz * 0.731 + wc.y * 17.13);
    float k = floor(ph);
    float age = frac(ph) * 0.25;
    float3 r = float3(FRain::H2(wc.xz * 1.31 + wc.y * 7.7 + k),
                      FRain::H2(wc.zx * 1.73 + wc.y * 3.1 + k * 1.7),
                      FRain::H2(wc.xy * 1.51 + wc.z * 5.3 + k * 2.3));
    float var1 = FRain::H2(wc.xz * 2.17 + wc.y * 1.9 + k * 0.37);
    float3 hg = (wc + r) * CELL + vel * age;
    float3 tg = hg - vel * 0.033 * lerp(0.75, 1.35, var1);
    float3 head = float3(hg.x * TILE, hg.z * TILE, hg.y * TILE + G);
    float3 tail = float3(tg.x * TILE, tg.z * TILE, tg.y * TILE + G);
    float dist = length(Cam - head) / TILE;
    vis = (age < 0.2 ? sin(3.14159 * age / 0.2) : 0.0) * smoothstep(1.5, 4.0, dist)
          * lerp(0.6, 1.5, frac(var1 * 7.31));
    vis = max(vis, Dbg);
    if (vis > 0.0) {
        float3 p = lerp(tail, head, UV.y);
        float depth = max(dot(p - Cam, F), 1.0);
        float pix = 2.0 * depth * tanY / max(ResolvedView.ViewSizeAndInvSize.y, 1.0);
        float3 side = normalize(cross(head - tail, p - Cam));
        outp = p + side * (UV.x - 0.5) * Px * pix;
    } else {
        vis = 0.0;
    }
}
"""


def build_rain_material(name="M_PhoneRain"):
    mat = new_material(name)
    uu.set_props(mat, {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                       "shading_model": unreal.MaterialShadingModel.MSM_UNLIT, "two_sided": True},
                 None, "M_PhoneRain")
    import fx_materials
    # Absolute positions through a component mask, which demotes the large-world-coordinate
    # values to plain float (as prop_detail.py does); linked straight into the Custom node they
    # arrived in another space and every drop landed off screen.
    def demote(e, y):
        m = node(mat, unreal.MaterialExpressionComponentMask, -1000, y, r=True, g=True, b=True)
        link(e, m)
        return m
    wp = demote(node(mat, unreal.MaterialExpressionWorldPosition, -1200, 100), 100)
    cam = demote(node(mat, unreal.MaterialExpressionCameraPositionWS, -1200, 200), 200)
    tm = node(mat, unreal.MaterialExpressionTime, -1200, 300)
    px = node(mat, unreal.MaterialExpressionScalarParameter, -1200, 500, parameter_name="QuadPx", default_value=3.0)
    gz = node(mat, unreal.MaterialExpressionScalarParameter, -1200, 600, parameter_name="GroundZ", default_value=RAIN_GROUND_Z)
    wind = node(mat, unreal.MaterialExpressionVectorParameter, -1200, 700, parameter_name="WindDir",
                default_value=unreal.LinearColor(0.7071, -0.7071, 0.0, 0.0))
    dbg = node(mat, unreal.MaterialExpressionScalarParameter, -1200, 800, parameter_name="DebugAllDrops", default_value=RAIN_DEBUG)
    ins = [("WP", wp), ("Cam", cam), ("T", tm), ("Px", px), ("G", gz), ("Wind", wind), ("Dbg", dbg)]
    wpo = custom(mat, RAIN_FUNCS.replace("struct FRain", "struct FRainA").replace("FRain::", "FRainA::")
                 + RAIN_BODY.replace("FRain::", "FRainA::") + "return outp - WP;", ins, x=-500, y=300, desc="RainDrop")
    MEL.connect_material_property(wpo, "", unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)
    # The quad corner and the drop's visibility, to the pixel shader in one interpolator.
    visn = custom(mat, RAIN_FUNCS.replace("struct FRain", "struct FRainB").replace("FRain::", "FRainB::")
                  + RAIN_BODY.replace("FRain::", "FRainB::") + "return float3(UV, vis);", ins,
                  x=-500, y=600, desc="RainVis")
    interp = node(mat, unreal.MaterialExpressionVertexInterpolator, -300, 600)
    link(visn, interp, "VS")
    op = custom(mat, "float across = 1.0 - smoothstep(0.0, 1.25, abs(V.x - 0.5) * Px);\n"
                     "return A * across * sin(3.14159 * saturate(V.y)) * saturate(V.z);",
                [("Px", px), ("V", interp),
                 ("A", node(mat, unreal.MaterialExpressionScalarParameter, -900, 900, parameter_name="Alpha", default_value=0.6 if RAIN_DEBUG else 0.08))],
                otype="CMOT_FLOAT1", x=-100, y=0, desc="StreakShape")
    MEL.connect_material_property(op, "", unreal.MaterialProperty.MP_OPACITY)
    # Godot's tint (0.66, 0.69, 0.72) is sRGB on an unshaded surface: linear x the scene's exposure.
    em = custom(mat, "return float3(0.393, 0.434, 0.477) * B * E * max(V.z, 1.0);",
                [("B", node(mat, unreal.MaterialExpressionScalarParameter, -900, 1000, parameter_name="Brightness", default_value=1.0)),
                 ("V", interp),
                 ("E", node(mat, unreal.MaterialExpressionScalarParameter, -900, 1100, parameter_name="RainExposure",
                            default_value=fx_materials.SCENE_EXPOSURE_INV))], x=-100, y=200, desc="RainColour")
    MEL.connect_material_property(em, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    return mat


def build_rain_mesh(mat):
    path = DIR + "/SM_PhoneRain"
    sm = uu.load(path)
    if sm is None:
        uu.ensure_dir(DIR)
        sm = uu.asset_tools().create_asset("SM_PhoneRain", DIR, unreal.StaticMesh, None)
    smd = unreal.StaticMesh.create_static_mesh_description(sm)
    pg = smd.create_polygon_group()
    gx, gy, gz = RAIN_GRID
    n = 0
    for ix in range(gx):
        for iy in range(gy):          # layer (height)
            for iz in range(gz):
                cx, cy, cz = ix * 10.0, iz * 10.0, iy * 10.0
                vs = []
                for (u, v) in ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)):
                    vt = smd.create_vertex()
                    smd.set_vertex_position(vt, unreal.Vector(cx + (u - 0.5) * 6.0, cy, cz + (v - 0.5) * 6.0))
                    vs.append((vt, u, v))
                for tri in ((0, 1, 2), (0, 2, 3)):
                    vis = []
                    for q in tri:
                        vi = smd.create_vertex_instance(vs[q][0])
                        smd.set_vertex_instance_uv(vi, unreal.Vector2D(vs[q][1], vs[q][2]), 0)
                        vis.append(vi)
                    smd.create_triangle(pg, vis)
                n += 1
    sm.build_from_static_mesh_descriptions([smd], False, True)
    # The drops are moved anywhere over the board by world position offset: never cull the mesh.
    big = unreal.Vector(40000.0, 40000.0, 20000.0)
    sm.set_editor_property("positive_bounds_extension", big)
    sm.set_editor_property("negative_bounds_extension", big)
    mats = sm.get_editor_property("static_materials")
    if mats:
        mats[0].set_editor_property("material_interface", mat)
        sm.set_editor_property("static_materials", mats)
    uu.save(sm)
    log("SM_PhoneRain: %d drops" % n)
    return sm


def build_all():
    res = {"ground": build_ground(), "sky": build_sky(), "water_mat": build_water_material()}
    res["river"] = build_river_mesh()
    res["rain"] = build_rain_mesh(build_rain_material())
    return res
