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
        import_png(src["D"], "T_PhoneRiverDepth", False, "TC_GRAYSCALE")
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
    s = node(g, unreal.MaterialExpressionScalarParameter, -1200, 600, parameter_name="RippleStrength", default_value=0.22)
    rain = node(g, unreal.MaterialExpressionScalarParameter, -1200, 700, parameter_name="RainRings", default_value=0.9)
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
                sampler_type=unreal.MaterialSamplerType.SAMPLERTYPE_LINEAR_GRAYSCALE)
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
        ("Deep", vp("DeepColor", (0.020, 0.024, 0.018), -900)),
        ("Bank", vp("BankColor", (0.060, 0.050, 0.030), -800)),
        ("FoamCol", vp("FoamColor", (0.20, 0.19, 0.16), -700)),
        ("Foam", sp("Foam", 0.55, -650))], x=-400, y=-500, desc="WaterBody")
    cam = node(g, unreal.MaterialExpressionCameraVectorWS, -700, 400)
    refl = custom(g, WATER_REFL_HLSL, [
        ("D", (dtex, "R")), ("G", gcol), ("TW", tw), ("V", cam),
        ("SkyHorizon", vp("SkyHorizon", (0.30, 0.31, 0.31), 500)),
        ("SkyZenith", vp("SkyZenith", (0.52, 0.55, 0.58), 600)),
        ("FresnelBoost", sp("FresnelBoost", 2.2, 700)),
        ("FresnelBase", sp("FresnelBase", 0.10, 750)),
        ("Glint", sp("Glint", 0.25, 800)),
        ("Exposure", sp("ReflExposure", exp_inv, 850))], x=-400, y=300, desc="SkyReflection")
    MEL.connect_material_property(body, "", unreal.MaterialProperty.MP_BASE_COLOR)
    MEL.connect_material_property(refl, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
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

# Rain as one static mesh of falling streak cards over the board. NS_RainPhone (Niagara, CPU
# sprites) simulated its 5.8k particles on the phone (fx.Niagara.DumpComponents) but drew nothing
# at any width or brightness, while the wreck's Niagara fire did draw. A mesh draws everywhere:
# each card is a vertical quad turned to the fixed camera yaw, and the material drops it through
# RAIN_H with world position offset, each card at its own phase (UV1), so the whole volume falls
# for one draw call. Sized from real rain on a phone frame: ~2.4 m streaks, ~18 cm wide (2 px).
RAIN_CARDS = int(os.environ.get("PHONE_RAIN_CARDS", "12000"))
RAIN_H = 2500.0                     # cm of fall, above the ground
RAIN_BOX = (-800.0, 21200.0, -800.0, 18000.0)   # x0, x1, y0, y1: the board plus a margin
RAIN_W, RAIN_LEN = 18.0, 240.0
RAIN_SPEED = 950.0                  # cm/s, fx_niagara's rain

RAIN_HLSL = r"""
float f = frac(T * Speed / H + P.x);
return float3(Wind.x * f, Wind.y * f, -f * H);
"""


def build_rain_material():
    mat = new_material("M_PhoneRain")
    uu.set_props(mat, {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                       "shading_model": unreal.MaterialShadingModel.MSM_UNLIT, "two_sided": True},
                 None, "M_PhoneRain")
    import fx_materials
    uv0 = node(mat, unreal.MaterialExpressionTextureCoordinate, -900, 0, coordinate_index=0)
    uv1 = node(mat, unreal.MaterialExpressionTextureCoordinate, -900, 200, coordinate_index=1)
    tm = node(mat, unreal.MaterialExpressionTime, -900, 300)
    wpo = custom(mat, RAIN_HLSL,
                 [("T", tm), ("P", uv1),
                  ("Speed", node(mat, unreal.MaterialExpressionScalarParameter, -900, 400, parameter_name="Speed", default_value=RAIN_SPEED)),
                  ("H", node(mat, unreal.MaterialExpressionScalarParameter, -900, 500, parameter_name="Height", default_value=RAIN_H)),
                  ("Wind", node(mat, unreal.MaterialExpressionVectorParameter, -900, 600, parameter_name="Wind",
                                default_value=unreal.LinearColor(-260.0, 260.0, 0.0, 0.0)))],
                 x=-300, y=400, desc="RainFall")
    MEL.connect_material_property(wpo, "", unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)
    op = custom(mat, "float a = 1.0 - abs(UV.x * 2.0 - 1.0);\n"
                     "float b = saturate(UV.y * (1.0 - UV.y) * 4.0);\n"
                     "return a * b * A;",
                [("UV", uv0), ("A", node(mat, unreal.MaterialExpressionScalarParameter, -900, 800, parameter_name="Alpha", default_value=0.32))],
                otype="CMOT_FLOAT1", x=-300, y=0, desc="StreakShape")
    MEL.connect_material_property(op, "", unreal.MaterialProperty.MP_OPACITY)
    em = custom(mat, "return float3(0.80, 0.84, 0.88) * B * E;",
                [("B", node(mat, unreal.MaterialExpressionScalarParameter, -900, 900, parameter_name="Brightness", default_value=0.9)),
                 ("E", node(mat, unreal.MaterialExpressionScalarParameter, -900, 1000, parameter_name="RainExposure",
                            default_value=fx_materials.SCENE_EXPOSURE_INV))], x=-300, y=200, desc="RainColour")
    MEL.connect_material_property(em, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    return mat


def build_rain_mesh(mat):
    import random
    rnd = random.Random(7)
    path = DIR + "/SM_PhoneRain"
    sm = uu.load(path)
    if sm is None:
        uu.ensure_dir(DIR)
        sm = uu.asset_tools().create_asset("SM_PhoneRain", DIR, unreal.StaticMesh, None)
    smd = unreal.StaticMesh.create_static_mesh_description(sm)
    pg = smd.create_polygon_group()
    yaw = math.radians(-135.0)                   # the camera's yaw: cards face it
    wx, wy = -math.sin(yaw) * RAIN_W * 0.5, math.cos(yaw) * RAIN_W * 0.5
    x0, x1, y0, y1 = RAIN_BOX
    for _ in range(RAIN_CARDS):
        cx, cy = rnd.uniform(x0, x1), rnd.uniform(y0, y1)
        z0 = RAIN_H + rnd.uniform(0.0, 300.0)
        ln = RAIN_LEN * rnd.uniform(0.7, 1.2)
        ph = rnd.random()
        corners = ((cx - wx, cy - wy, z0, 0.0, 1.0), (cx + wx, cy + wy, z0, 1.0, 1.0),
                   (cx + wx, cy + wy, z0 + ln, 1.0, 0.0), (cx - wx, cy - wy, z0 + ln, 0.0, 0.0))
        vs = []
        for (x, y, z, u, v) in corners:
            vt = smd.create_vertex()
            smd.set_vertex_position(vt, unreal.Vector(x, y, z))
            vs.append((vt, u, v))
        for tri in ((0, 1, 2), (0, 2, 3)):
            vis = []
            for q in tri:
                vi = smd.create_vertex_instance(vs[q][0])
                smd.set_vertex_instance_uv(vi, unreal.Vector2D(vs[q][1], vs[q][2]), 0)
                smd.set_vertex_instance_uv(vi, unreal.Vector2D(ph, 0.0), 1)
                vis.append(vi)
            smd.create_triangle(pg, vis)
    sm.build_from_static_mesh_descriptions([smd], False, True)
    # The cards fall up to RAIN_H through world position offset: grow the bounds to match.
    sm.set_editor_property("negative_bounds_extension", unreal.Vector(0.0, 0.0, RAIN_H + 400.0))
    mats = sm.get_editor_property("static_materials")
    if mats:
        mats[0].set_editor_property("material_interface", mat)
        sm.set_editor_property("static_materials", mats)
    uu.save(sm)
    log("SM_PhoneRain: %d cards" % RAIN_CARDS)
    return sm


def build_all():
    res = {"ground": build_ground(), "sky": build_sky(), "water_mat": build_water_material()}
    res["river"] = build_river_mesh()
    res["rain"] = build_rain_mesh(build_rain_material())
    return res
