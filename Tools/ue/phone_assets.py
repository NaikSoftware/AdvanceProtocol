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
             "never_stream": True,
             # ASTC at the project default packs the 5 cm texels in large blocks: every sharp edge
             # (the wet patch on the road by the wreck) stair-stepped in 6-8 px blocks at zoom 6.
             "compression_quality": unreal.TextureCompressionQuality.TCQ_HIGHEST}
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


def import_river_reflection():
    """T_PhoneRiverReflection (phone_ground_ao.mirror_colour): the river's baked mirror, two
    projection lengths, coverage and sqrt luma each, all linear. M_RiverWaterBody samples it, so it is imported before that
    material is built (in the editor) as well as with the ground textures."""
    p = os.path.join(GROUND_PNG, "T_PhoneRiverReflection.png")
    if os.path.exists(p):
        import_png(p, "T_PhoneRiverReflection", False, "TC_DEFAULT")   # packed data, linear (s58)


def build_ground():
    src = {k: os.path.join(GROUND_PNG, "T_PhoneGround_%s.png" % k) for k in ("CA", "N")}
    src["D"] = os.path.join(GROUND_PNG, "T_PhoneRiverDepth.png")
    if not all(os.path.exists(p) for p in src.values()):
        log("no baked ground textures in %s (run phone_ground_stitch.py, phone_ground_ao.py): "
            "phone keeps M_RiverLandscape" % GROUND_PNG)
        return None
    for t in ("T_PhoneGround_C", "T_PhoneGround_N"):
        tx = uu.load(DIR + "/" + t)
        if tx is not None and tx.get_editor_property("compression_quality") != unreal.TextureCompressionQuality.TCQ_HIGHEST:
            uu.set_props(tx, {"compression_quality": unreal.TextureCompressionQuality.TCQ_HIGHEST}, None, t)
            uu.save(tx)
    # Any of the three missing re-imports all three, so they always come from one bake.
    if os.environ.get("PHONE_REIMPORT_GROUND") == "1" or any(
            uu.load(DIR + "/" + t) is None for t in ("T_PhoneGround_C", "T_PhoneGround_N", "T_PhoneRiverDepth")):
        # CA: base colour, sky occlusion in alpha (phone_ground_ao.py).
        import_png(src["CA"], "T_PhoneGround_C", True, "TC_DEFAULT")
        import_png(src["N"], "T_PhoneGround_N", False, "TC_NORMALMAP")
        import_png(src["D"], "T_PhoneRiverDepth", False, "TC_DEFAULT")   # R depth, G water shade
        import_river_reflection()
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
    # from that tint, matte everywhere else. 0.55, not 0.3: at 0.3 the phone sun's highlight
    # (specular_scale 0.3) lit a pale speckled patch on the road below the z6 wreck, L68 against
    # the road's 50 (s51: gone with the sun off; albedo, decals and point lights ruled out).
    gl = custom(mat, GLOSS_HLSL, [("C", (out["C"], "RGB")),
                                  ("RM", node(mat, unreal.MaterialExpressionScalarParameter, -900, 300, parameter_name="RoughMatte", default_value=0.8)),
                                  ("RG", node(mat, unreal.MaterialExpressionScalarParameter, -900, 400, parameter_name="RoughGloss", default_value=0.55))],
                otype="CMOT_FLOAT1", x=-300, y=300, desc="GlossFromTint")
    MEL.connect_material_property(gl, "", unreal.MaterialProperty.MP_ROUGHNESS)
    # The glossy asphalt mirrored the bright overcast sky through the default specular 0.5 and read
    # pale and speckled (critic s22: L118 against the desktop's wet asphalt L59): on the cool-tint
    # mask the specular drops (as the desktop puddles, PuddleSpecular) and the albedo darkens.
    kw = custom(mat, "return saturate((C.b / max(C.r, 0.004) - 0.75) * 3.0);", [("C", (out["C"], "RGB"))],
                otype="CMOT_FLOAT1", x=-450, y=450, desc="WetMask")
    spl = node(mat, unreal.MaterialExpressionLinearInterpolate, -250, 450, const_a=0.5)
    link(node(mat, unreal.MaterialExpressionScalarParameter, -450, 520, parameter_name="WetSpecular", default_value=0.21), spl, "B")
    link(kw, spl, "Alpha")
    MEL.connect_material_property(spl, "", unreal.MaterialProperty.MP_SPECULAR)
    # The asphalt by the wreck is baked twice as light as the rest of the road (albedo luminance
    # p50 0.0104-0.0125 against 0.0069) and read as dry concrete, L78 against the desktop's 53
    # (critic s48): on the wet mask the albedo is capped at the road's own level.
    abl = custom(mat, "float l = dot(C, float3(0.3, 0.59, 0.11));\n"
                      "return lerp(1.0, A * min(1.0, Cap / max(l, 1e-4)), K);", [
        ("C", (out["C"], "RGB")), ("K", kw),
        ("A", node(mat, unreal.MaterialExpressionScalarParameter, -450, 600, parameter_name="WetAlbedo", default_value=1.0)),
        ("Cap", node(mat, unreal.MaterialExpressionScalarParameter, -450, 650, parameter_name="WetAlbedoCap", default_value=0.0075))],
        otype="CMOT_FLOAT1", x=-250, y=600, desc="WetAlbedoCap")
    bc = node(mat, unreal.MaterialExpressionMultiply, -100, -300)
    link(out["C"], bc, "A", "RGB")
    link(abl, bc, "B")
    MEL.connect_material_property(bc, "", unreal.MaterialProperty.MP_BASE_COLOR)
    # Rain on the puddles and the wet asphalt (the same cool-tint mask as the gloss): expanding
    # ring glints, so the rain reads on the ground too, not only in the air.
    import fx_materials
    pr = custom(mat, PUDDLE_RAIN_HLSL, [
        ("C", (out["C"], "RGB")), ("WP", wp), ("T", node(mat, unreal.MaterialExpressionTime, -900, 600, ignore_pause=True)),
        ("Amount", node(mat, unreal.MaterialExpressionScalarParameter, -900, 700, parameter_name="PuddleRain", default_value=0.16)),
        ("Exposure", node(mat, unreal.MaterialExpressionScalarParameter, -900, 800, parameter_name="ExposureInv",
                          default_value=fx_materials.SCENE_EXPOSURE_INV))],
        x=-300, y=600, desc="PuddleRain")
    # Wet asphalt mirrors the overcast sky: the specular cut to 0.21 for the speckle (critic s30)
    # took that with it and the road went near black (s45: z6 L32 against the desktop's 46, z20
    # 26 against 61). The sheen comes back as a flat sky-grey lift on the wet mask, which carries
    # no normal noise and so no speckle.
    # Only on the dark asphalt (baked albedo luminance <= 0.01, the road's p75): the lighter wet
    # patches already read pale, and with the sheen the one by the wreck read as dry concrete
    # (critic s47: L67-86 against the desktop's 55-60).
    # Owner (s54): the road "does not shine (not wet) and is too black" (road p50 34-41 against the
    # desktop's 49-53, which lightens toward the horizon at z6: 65 in the top rows). The sheen up
    # 0.18 -> 0.30 (0.42 read 58-65, s56) and a sky-fresnel rise with the view's grazing angle (V.z, 1 looking straight
    # down). The sun's pale patch by the wreck stays away: this is the sky, flat, no highlight.
    sheen = custom(mat, "float l = dot(C, float3(0.3, 0.59, 0.11));\n"
                        "float f = 1.0 + F * (1.0 - saturate(V.z)) * (1.0 - saturate(V.z));\n"
                        "return P + float3(0.105, 0.135, 0.150) * E * S * f * K * saturate(1.0 - (l - 0.01) / 0.015);", [
        ("P", pr), ("K", kw), ("C", (out["C"], "RGB")),
        ("V", node(mat, unreal.MaterialExpressionCameraVectorWS, -450, 1000)),
        ("F", node(mat, unreal.MaterialExpressionScalarParameter, -450, 1050, parameter_name="WetSkyFresnel", default_value=1.5)),
        ("S", node(mat, unreal.MaterialExpressionScalarParameter, -450, 900, parameter_name="WetSkySheen", default_value=0.30)),
        ("E", node(mat, unreal.MaterialExpressionScalarParameter, -450, 950, parameter_name="SheenExposureInv",
                   default_value=fx_materials.SCENE_EXPOSURE_INV))], x=-150, y=700, desc="WetSkySheen")
    MEL.connect_material_property(sheen, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    if os.environ.get("PHONE_DIAG") == "1":
        # Diagnostic only: 3 m bands across the view (x + y = const), cycling 0 as built,
        # 1 without the detail normal, 2 without specular, 3 fully rough.
        band = custom(mat, "return floor(frac((WP.x + WP.y) / 1200.0) * 4.0);", [("WP", wp)],
                      otype="CMOT_FLOAT1", x=-450, y=1100, desc="DiagBand")
        MEL.connect_material_property(custom(mat, "return (B > 0.5 && B < 1.5) ? N : M;",
                                             [("B", band), ("N", (out["N"], "RGB")), ("M", nrm)], x=-150, y=1100,
                                             desc="DiagNormal"), "", unreal.MaterialProperty.MP_NORMAL)
        MEL.connect_material_property(custom(mat, "return (B > 1.5 && B < 2.5) ? 0.0 : S;",
                                             [("B", band), ("S", spl)], otype="CMOT_FLOAT1", x=-150, y=1200,
                                             desc="DiagSpec"), "", unreal.MaterialProperty.MP_SPECULAR)
        MEL.connect_material_property(custom(mat, "return B > 2.5 ? 1.0 : R;",
                                             [("B", band), ("R", gl)], otype="CMOT_FLOAT1", x=-150, y=1300,
                                             desc="DiagRough"), "", unreal.MaterialProperty.MP_ROUGHNESS)
    finish(mat)
    log("M_PhoneLandscape built")
    return mat


# --------------------------------------------------------------------------- sky

def build_haze_floor():
    mat = new_material("M_PhoneHazeFloor")
    uu.set_props(mat, {"shading_model": unreal.MaterialShadingModel.MSM_UNLIT}, None, "M_PhoneHazeFloor")
    import fx_materials
    c = custom(mat, "return float3(0.105, 0.135, 0.150) * E;",
               [("E", node(mat, unreal.MaterialExpressionScalarParameter, -600, 0, parameter_name="HazeExposure",
                           default_value=fx_materials.SCENE_EXPOSURE_INV))], desc="Haze")
    MEL.connect_material_property(c, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    return mat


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
    # The board camera never looks above the horizon (pitch <= -38, top edge <= -21 deg), and the
    # blend toward the atmosphere still left the zoom-20 corner black on the phone (critic s12-s18):
    # the haze grey everywhere.
    sky = custom(mat, "float3 h = float3(0.105, 0.135, 0.150) * E;\n"
                      "return h + 0.0 * (L + C);",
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
// ~4 m swell and ~1 m chop (critic s12: the calmed river was a featureless slab), plus a slow
// 10 m undulation; low amplitude so it does not turn back into foil.
float2 a = Texture2DSample(NA, NASampler, UV * float2(0.25, 0.25) + float2(-T * 0.040, 0.0)).xy * 2.0 - 1.0;
float2 b = Texture2DSample(NB, NBSampler, UV * float2(1.00, 1.05) + float2(-T * 0.090, 0.21)).xy * 2.0 - 1.0;
float2 c = Texture2DSample(NB, NBSampler, UV * float2(0.09, 0.11) + float2(-T * 0.022, 0.57)).xy * 2.0 - 1.0;
""" + rain_rings("UV * 1.6", "T", "rn") + r"""
return normalize(float3((a * 0.6 + b * 0.3 + c * 0.25) * S + rn * Rain, 1.0));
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
    t = node(g, unreal.MaterialExpressionTime, -1400, 120, ignore_pause=True)
    na = tex_object(g, "/Game/FX/Textures/T_water_normal_a", 300)
    nb = tex_object(g, "/Game/FX/Textures/T_water_normal_b", 450)
    # Ripples, rings, glint and Fresnel cut back after the critic (s7): 7x the desktop ripple
    # contrast read as foil. Deep colour from the desktop water (river_water.py).
    s = node(g, unreal.MaterialExpressionScalarParameter, -1200, 600, parameter_name="RippleStrength", default_value=0.13)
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
        ("Bank", vp("BankColor", (0.045, 0.038, 0.024), -800)),
        ("FoamCol", vp("FoamColor", (0.20, 0.19, 0.16), -700)),
        ("Foam", sp("Foam", 0.55, -650))], x=-400, y=-500, desc="WaterBody")
    cam = node(g, unreal.MaterialExpressionCameraVectorWS, -700, 400)
    refl = custom(g, WATER_REFL_HLSL, [
        ("D", (dtex, "R")), ("G", gcol), ("TW", tw), ("V", cam),
        # Olive-grey like the desktop river (critic: "grey hammered metal"), not the blue sky.
        ("SkyHorizon", vp("SkyHorizon", (0.29, 0.29, 0.25), 500)),
        ("SkyZenith", vp("SkyZenith", (0.44, 0.45, 0.41), 600)),
        ("FresnelBoost", sp("FresnelBoost", 1.4, 700)),
        ("FresnelBase", sp("FresnelBase", 0.06, 750)),
        ("Glint", sp("Glint", 0.12, 800)),
        ("Exposure", sp("ReflExposure", exp_inv, 850))], x=-400, y=300, desc="SkyReflection")
    # Baked shade on the water (bridges, banks, crowns; T_PhoneRiverDepth G): both the body and the
    # sky it reflects, since under a deck the water mirrors the deck's dark underside.
    ws = custom(g, "return lerp(1.0, S, K);", [("S", (dtex, "G")), ("K", sp("WaterShade", 0.75, 900))],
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
# simulated its particles on the phone but drew nothing, and a camera-following lattice (every
# quad parked at the origin and placed by world position offset alone) drew nothing either.
#
# So the drops are real geometry: RAIN_DROPS streak quads scattered over the board at their own
# places, from the ground to RAIN_TOP, each already the size of a drop, so the mesh draws even
# with no offset at all. World position offset only animates them the Godot way: in each
# RAIN_CYCLE a drop flashes once for RAIN_LIFE (sin of its age), at a place jittered by the cycle,
# falling at RAIN_FALL, its streak the path over RAIN_EXPOSURE, RAIN_QUAD_PX wide on screen and
# turned to the camera. Drops are ranked; only rank < (6/zoom)^2 draw, with the zoom read from the
# camera's height, so the screen density stays the same from zoom 6 to 20 as in Godot. Drops
# nearer the camera than 1.5-4 tiles fade out (Godot's near fade).
# Godot constants, tiles of 8 m: RAIN_FALL 5.6 x (zoom/6)^1.28 tiles/s, RAIN_EXPOSURE 0.033 s,
# RAIN_CYCLE 0.25 s, RAIN_LIFE 0.2 s, wind 0.25 across the fall, quad_px 3 with a soft 1.25 px
# line, tint (0.66, 0.69, 0.72). Beyond Godot: each drop has its own length (x0.75-1.35) and
# brightness (x0.6-1.5), and far drops are dimmer and thinner than near ones.
RAIN_DROPS = int(os.environ.get("PHONE_RAIN_DROPS", "9000"))
RAIN_BOX = (-800.0, 21200.0, -800.0, 18000.0)   # x0, x1, y0, y1: the board plus a margin
RAIN_TOP = 2400.0                   # cm over the ground: below the zoom-6 camera (36 m)
RAIN_SNAP = (20.0, 200.0)           # drop centres on a 20 cm grid in x/y and 200 cm in z
RAIN_SIDE = (0.7071, -0.7071)       # the camera's right at yaw -135: quads are built facing it
RAIN_DEBUG = float(os.environ.get("PHONE_RAIN_DEBUG", "0"))   # 1: every drop drawn, still

RAIN_HALF_W = 3.0                       # the drop quad's half width in the mesh (cm), for the soft edge

RAIN_BODY = r"""
const float TILE = 800.0;
struct Hs { float h(float3 p) { p = frac(p * 0.1031); p += dot(p, p.zyx + 31.32); return frac((p.x + p.y) * p.z); } };
Hs hs;
#define H(p) hs.h(p)
// The quad's own snap cell only seeds the hashes and tells the corner: the drop itself is placed
// in the camera's frustum, at a random screen point and depth, so the count, length and speed on
// screen stay the same at every zoom (the Godot rule the owner approved, rain v3) and the far,
// upper third of the view gets no more drops than the near one (critic s30: 722 against 65).
float3 c = float3(round(WP.x / 20.0) * 20.0, round(WP.y / 20.0) * 20.0, round(WP.z / 200.0) * 200.0);
float2 cr = float2(sign(dot(WP.xy - c.xy, float2(0.7071, -0.7071))), sign(WP.z - c.z)) * 0.5 + 0.5;
// Hashes without sin(): the classic frac(sin(x) * 43758.5453) on coordinates in the tens of
// thousands loses all its bits in a phone's sin(), and only a few percent of the drops ever
// drew (s32-s37: ~2000 stroke pixels where ~40000 were due). hash13 is Dave Hoskins' "hash
// without sine" on the drop's cell index.
float3 ci = float3(c.xy / 20.0, c.z / 200.0);
float h1 = H(ci);
float h2 = H(ci + 17.31);
float rank = H(ci + 41.73);
float camh = max(Cam.z - G, 100.0);
float zoom = clamp(6.0 * pow(camh / 3600.0, 0.8), 6.0, 20.0);
// The camera's axes from the rig, not from the view transform: a View -> World transform of
// the axes gave nothing on the phone's vertex shader (s31: no drop drawn at all). Yaw is fixed at
// -135; the pitch eases with height as phone_flyover.rig does (-38 at 36 m, -45.3 at 86 m, -55 at
// 168 m), and the vertical field of view is 42 degrees at the phone's 2.226 aspect.
float pd = camh < 8641.0 ? lerp(38.0, 45.3, saturate((camh - 3604.0) / 5037.0))
                         : lerp(45.3, 55.0, saturate((camh - 8641.0) / 8186.0));
float pr = radians(pd);
float3 Fwd = float3(-0.7071 * cos(pr), -0.7071 * cos(pr), -sin(pr));
float3 Right = float3(0.7071, -0.7071, 0.0);
float3 Up = float3(-0.7071 * sin(pr), -0.7071 * sin(pr), cos(pr));
float2 Tan = float2(0.384 * 2.226, 0.384);
float3 outp = c;     // hidden: the quad collapses onto its centre and draws nothing
float vis = 0.0;
if (Dbg > 0.5) {
    // Probe: every base quad drawn, bobbing 1 m with Time like the debug cubes.
    outp = WP + float3(0.0, 0.0, sin(T * 3.0) * 100.0); vis = 1.0;
} else if (rank >= RankLo && rank < RankLo + Density) {
    float ph = T / 0.25 + h1;
    float k = floor(ph);
    float age = frac(ph) * 0.25;
    float3 ck = ci + float3(0.0, 0.0, k * 7.0);
    float j1 = H(ck + 3.17);
    float j2 = H(ck + 9.41);
    float j3 = H(ck + 23.9);
    float2 sc = float2(j1, j2) * 2.2 - 1.1;
    float3 dir = normalize(Fwd + sc.x * Tan.x * Right + sc.y * Tan.y * Up);
    float tg = camh / max(-dir.z, 0.05);
    // world fall speed grows with zoom as the camera distance does: constant on screen
    float fall = 5.6 * pow(zoom / 6.0, 1.28) * TILE;          // cm/s
    float3 vel = float3(Wind.x * 0.25 * fall, Wind.y * 0.25 * fall, -fall);
    float3 head = Cam + dir * tg * lerp(0.3, 0.9, j3) + vel * age;
    // world-space motion blur of 33 ms (Godot rain v3): the streak's length and its speed stay in
    // the same ratio at every zoom
    float3 tail = head - vel * 0.033 * lerp(0.8, 1.2, h2);
    // Near the camera a 33 ms streak ran past 40 device px and read as a stick (critic s45):
    // clamped to 26 render px (~40 device px) on screen.
    float lpx = length(head - tail) / max(dot(head - Cam, Fwd) * 2.0 * Tan.y / 720.0, 0.01);
    tail = head + (tail - head) * min(1.0, 26.0 / max(lpx, 0.01));
    if (age < 0.2 && dot(head - Cam, Fwd) > 100.0) {
        vis = 1.0;
        float3 p = lerp(tail, head, cr.y);
        float dist = dot(p - Cam, Fwd);
        // one render pixel at this depth: the phone renders 720 rows (HighResShot 1600x720) and
        // upscales to the 1080 of the screen; sizing by 1080 left the strokes under 2 render px
        // wide, and they rasterised as broken dashes (s39: 161 strokes, p50 8 device px long)
        float pix = dist * 2.0 * Tan.y / 720.0;
        float3 side = normalize(cross(head - tail, p - Cam));
        outp = p + side * (cr.x - 0.5) * Px * pix;
    }
}
"""


def build_rain_material(name="M_PhoneRainT", blend=unreal.BlendMode.BLEND_TRANSLUCENT, dbg=None, probe=False,
                        depth_test=None, rank_lo=0.0, tint=(0.45, 0.47, 0.50), alpha=0.14):
    """Translucent, the Godot look (alpha ~0.08, 1 px soft, 20-30 px strokes), in a fresh asset each
    build. The old M_PhoneRain, reused and only cleared of its expressions, drew nothing translucent
    on the phone (s27/s28), nor did a fresh one with the depth test on (s33); with the depth test
    off it draws (s32, magenta probe). PHONE_RAIN_DEPTH=1 turns the test back on (a probe); blend
    OPAQUE (PHONE_RAIN_OPAQUE=1) keeps the fallback: a one-pixel line
    a little lighter than the ground behind it."""
    dbg = RAIN_DEBUG if dbg is None else dbg
    if depth_test is None:
        # s33: the same fresh translucent material with the depth test on drew nothing again; the
        # drops all stand in front of the ground, so the test buys little.
        depth_test = os.environ.get("PHONE_RAIN_DEPTH", "0") == "1"
    if uu.load(DIR + "/" + name) is not None:
        # a fresh asset, so no flag of an earlier version survives (Codex: write_only_alpha)
        unreal.EditorAssetLibrary.delete_asset(DIR + "/" + name)
    mat = new_material(name)
    props = {"blend_mode": blend, "shading_model": unreal.MaterialShadingModel.MSM_UNLIT, "two_sided": True,
             "write_only_alpha": False, "enable_mobile_separate_translucency": False,
             "float_precision_mode": unreal.MaterialFloatPrecisionMode.MFPM_FULL}
    if probe or not depth_test:
        props["disable_depth_test"] = True
    uu.set_props(mat, props, None, name)
    import fx_materials
    # Everything in the mesh's local space, which is world space here (the actor stands unscaled at
    # the origin): the absolute World Position in the phone's vertex shader is not the one the
    # offset is added to, and every drop of a world-space version landed off screen.
    wp = node(mat, unreal.MaterialExpressionLocalPosition, -1200, 100)
    camw = node(mat, unreal.MaterialExpressionCameraPositionWS, -1400, 200)
    cam = node(mat, unreal.MaterialExpressionTransformPosition, -1200, 200,
               transform_source_type=unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_WORLD,
               transform_type=unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_LOCAL)
    link(camw, cam)
    tm = node(mat, unreal.MaterialExpressionTime, -1200, 300, ignore_pause=True)
    sp = lambda n, v, y: node(mat, unreal.MaterialExpressionScalarParameter, -1200, y, parameter_name=n, default_value=v)
    # 3 render px with the opacity tent below: ~1.5 px of visible stroke with soft edges
    px = sp("QuadPx", 1.0 if blend == unreal.BlendMode.BLEND_OPAQUE else 3.0, 500)
    ins = [("WP", wp), ("Cam", cam), ("T", tm), ("Px", px), ("G", sp("GroundZ", 0.0, 600)),
           ("Top", sp("Top", RAIN_TOP, 650)), ("Density", sp("Density", 0.10, 680)), ("RankLo", sp("RankLo", rank_lo, 690)),
           ("Wind", node(mat, unreal.MaterialExpressionVectorParameter, -1200, 700, parameter_name="WindDir",
                         default_value=unreal.LinearColor(0.7071, -0.7071, 0.0, 0.0))),
           ("Dbg", sp("DebugAllDrops", dbg, 800))]
    wpo = custom(mat, RAIN_BODY + "return outp - WP;", ins, x=-500, y=300, desc="RainDrop")
    MEL.connect_material_property(wpo, "", unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)
    # A flat opacity: a streak shaped from the quad's UVs (s34) drew next to nothing on the phone,
    # where the flat-opacity probe of s32 drew; why is not known. A quad 1-1.5 px wide rasterises
    # as a broken, dotted line (s36 opacity ladder: even opacity 1 read faint), and a flat 2 px
    # one has hard edges that break into "stitches" (critic s45). So the quad is wider and the
    # opacity falls off across it: a tent on the distance from the centreline, taken from the
    # position before the offset (the actor stands at the origin, so world = local), which the
    # pixel shader gets in full precision (half floats lose the 20 cm cell at 20000 cm).
    op = sp("Alpha", alpha, 900)
    if os.environ.get("PHONE_RAIN_FLAT") != "1" and blend != unreal.BlendMode.BLEND_OPAQUE:
        wp0 = node(mat, unreal.MaterialExpressionWorldPosition, -900, 900,
                   world_position_shader_offset=unreal.WorldPositionIncludedOffsets.WPT_EXCLUDE_ALL_SHADER_OFFSETS)
        op = custom(mat, (
            "float2 c = round(P.xy / 20.0) * 20.0;\n"
            "float u = dot(P.xy - c, float2(0.7071, -0.7071)) / %.1f;\n"
            "return A * saturate(1.0 - abs(u));") % RAIN_HALF_W,
            [("P", wp0), ("A", op)], x=-300, y=900, desc="RainSoftEdge", otype="CMOT_FLOAT1")
    if probe:
        op = node(mat, unreal.MaterialExpressionConstant, -100, 0, r=1.0)
    if blend != unreal.BlendMode.BLEND_OPAQUE:
        MEL.connect_material_property(op, "", unreal.MaterialProperty.MP_OPACITY)
    # Opaque, so the streak carries the colour of what lies behind it, a few L lighter: the ground
    # bake where the view ray through this pixel meets the ground (or the river's grey where the
    # river mask says water), fading to the haze grey under the edge fog. A constant grey read as
    # dark dashes over the bright water and the facades (critic s30: -42 L), Godot's tint as lilac.
    camp = node(mat, unreal.MaterialExpressionCameraPositionWS, -900, 400)
    wpp = node(mat, unreal.MaterialExpressionWorldPosition, -900, 300)
    gt = node(mat, unreal.MaterialExpressionTextureObject, -900, 500, texture=uu.load(DIR + "/T_PhoneGround_C"))
    dt = node(mat, unreal.MaterialExpressionTextureObject, -900, 600, texture=uu.load(DIR + "/T_PhoneRiverDepth"))
    import river_common as _rc
    bx0, by0, bx1, by1 = _rc.BOARD_EXTENT_CM
    em = custom(mat, (
        "float3 d = normalize(P - C);\n"
        "float3 h = C + d * ((C.z - G) / max(-d.z, 0.05));\n"
        "float2 uv = saturate(float2((h.y + 10000.0) / 40000.0, (30000.0 - h.x) / 40000.0));\n"
        "float3 g = Texture2DSample(Gr, GrSampler, uv).rgb * K;\n"
        "float w = saturate(Texture2DSample(Dp, DpSampler, uv).r * 20.0);\n"
        "float3 col = lerp(g, Wc, w);\n"
        "float2 o = max(float2(%.1f, %.1f) - h.xy, h.xy - float2(%.1f, %.1f));\n"
        "float fog = smoothstep(1.0 * 800.0, 7.0 * 800.0, length(max(o, 0.0))) * 0.9;\n"
        "return lerp(col, float3(0.105, 0.135, 0.150) * Hz, fog) * E;") % (bx0, by0, bx1, by1),
        [("P", wpp), ("C", camp), ("G", sp("GroundZ", 0.0, 600)), ("Gr", gt), ("Dp", dt),
         ("K", sp("GroundLift", 2.9, 1000)),
         ("Wc", node(mat, unreal.MaterialExpressionVectorParameter, -900, 700, parameter_name="WaterColour",
                     default_value=unreal.LinearColor(0.27, 0.30, 0.31, 0.0))),
         ("Hz", sp("HazeLift", 1.08, 1050)),
         ("E", sp("RainExposure", fx_materials.SCENE_EXPOSURE_INV, 1100))], x=-100, y=200, desc="RainColour")
    if blend != unreal.BlendMode.BLEND_OPAQUE:
        # light, neutral grey; at alpha 0.09 a stroke lifts the meadow ~15 L and the water less
        em = custom(mat, "return float3(%.3f, %.3f, %.3f) * B * E;" % tint,
                    [("B", sp("Brightness", 1.0, 1150)),
                     ("E", sp("RainExposureT", fx_materials.SCENE_EXPOSURE_INV, 1200))], x=-100, y=300, desc="RainGrey")
    if probe:
        em = custom(mat, "return float3(1.0, 0.0, 1.0) * E;",
                    [("E", sp("ProbeExposure", fx_materials.SCENE_EXPOSURE_INV, 1150))], x=-100, y=300, desc="Magenta")
    MEL.connect_material_property(em, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    return mat


def build_rain_mesh(mat):
    """The drop quads as an OBJ, imported: StaticMeshDescription.set_vertex_instance_uv left the
    built mesh with no UVs (a second channel crashed the editor), its tangents came out zero, and
    no translucent material on it drew anything, while opaque ones did."""
    import random
    rnd = random.Random(7)
    x0, x1, y0, y1 = RAIN_BOX
    sx, sz = RAIN_SNAP
    hw, hl = RAIN_HALF_W, 75.0          # half width along RAIN_SIDE, half length in z
    nx, ny = RAIN_SIDE[1], -RAIN_SIDE[0]   # horizontal normal, to the camera side
    used = set()
    lines = ["# SM_PhoneRain drop quads, UE cm, z up (phone_assets.build_rain_mesh)",
             "vt 0 0", "vt 1 0", "vt 1 1", "vt 0 1"]
    n = 0
    while n < RAIN_DROPS:
        cx = round(rnd.uniform(x0, x1) / sx) * sx
        cy = round(rnd.uniform(y0, y1) / sx) * sx
        cz = round(rnd.uniform(0.0, RAIN_TOP) / sz) * sz
        if (cx, cy, cz) in used:
            continue
        used.add((cx, cy, cz))
        for (u, v) in ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)):
            d = (u - 0.5) * 2.0 * hw
            # the OBJ importer flips y (right-handed files): write -y
            lines.append("v %.2f %.2f %.2f" % (cx + RAIN_SIDE[0] * d, -(cy + RAIN_SIDE[1] * d), cz + (v - 0.5) * 2.0 * hl))
        n += 1
    lines.append("vn %.4f %.4f 0" % (-nx, ny))
    for i in range(n):
        b0 = 4 * i + 1
        lines.append("f %d/1/1 %d/2/1 %d/3/1 %d/4/1" % (b0, b0 + 1, b0 + 2, b0 + 3))
    out = os.path.join(os.path.dirname(GROUND_PNG), "phone_rain.obj")
    with open(out, "w") as f:
        f.write("\n".join(lines) + "\n")
    task = unreal.AssetImportTask()
    task.set_editor_property("filename", out)
    task.set_editor_property("destination_path", DIR)
    task.set_editor_property("destination_name", "SM_PhoneRain")
    task.set_editor_property("replace_existing", True)
    task.set_editor_property("automated", True)
    task.set_editor_property("save", False)
    unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
    sm = uu.load(DIR + "/SM_PhoneRain")
    # Drops wander 8 m per cycle and slide a little down their streak: grow the bounds to match.
    sm.set_editor_property("positive_bounds_extension", unreal.Vector(1000.0, 1000.0, 0.0))
    sm.set_editor_property("negative_bounds_extension", unreal.Vector(1000.0, 1000.0, 1500.0))
    # The OBJ import leaves the mesh with no material slot at all, and set_material(0) on it does
    # nothing: from s8 to s23 the phone drew the bare quads with the default surface material,
    # still and lilac-grey, and no change to M_PhoneRain ever reached the screen.
    sm.set_editor_property("static_materials", [unreal.StaticMaterial(material_interface=mat,
                                                                     material_slot_name="Rain")])
    sm.set_material(0, mat)
    if sm.get_material(0) != mat:
        raise RuntimeError("SM_PhoneRain: material slot not set")
    uu.save(sm)
    bb = sm.get_bounding_box()
    log("SM_PhoneRain: %d drops, bounds %s .. %s, %d tris" % (n, bb.min, bb.max, sm.get_num_triangles(0)))
    return sm


def build_time_debug():
    """Rain-motion probe (PHONE_TIME_DEBUG=1): three unlit cubes bobbing 1 m on Z with sin(Time):
    Time with Ignore Pause on, off, and Time through a Custom node on LocalPosition as the rain
    does. A cube that stands still in a real-speed recording shows which path is frozen."""
    out = []
    for name, ign, via_custom in (("M_DbgTimeIgnore", True, False), ("M_DbgTimePause", False, False),
                                  ("M_DbgTimeCustom", True, True)):
        mat = new_material(name)
        uu.set_props(mat, {"shading_model": unreal.MaterialShadingModel.MSM_UNLIT}, None, name)
        tm = node(mat, unreal.MaterialExpressionTime, -900, 0, ignore_pause=ign)
        if via_custom:
            lp = node(mat, unreal.MaterialExpressionLocalPosition, -900, 200)
            w = custom(mat, "return float3(0, 0, sin(T * 3.0) * 100.0) + LP * 0.0;", [("T", tm), ("LP", lp)], desc="Bob")
        else:
            w = custom(mat, "return float3(0, 0, sin(T * 3.0) * 100.0);", [("T", tm)], desc="Bob")
        MEL.connect_material_property(w, "", unreal.MaterialProperty.MP_WORLD_POSITION_OFFSET)
        col = node(mat, unreal.MaterialExpressionConstant3Vector, -400, 300,
                   constant=unreal.LinearColor(*((5, 0, 0) if not via_custom and ign else (0, 5, 0) if not ign else (0, 0, 5)), 1))
        MEL.connect_material_property(col, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
        finish(mat)
        out.append(mat)
    return out


# The yard's lilacs, berry rows and elders (critic s51, D6): black cut-outs at z6, L32-35 against
# the desktop's pale twigs (42-44 in the box, the tops ~100). The yard slot's bare albedo is held
# at 0.55 for the bare cherries (materials.PHONE_BARE_ALBEDO), which these shrubs share; on the
# phone map (phone_map.py) they take this instance of it instead, lit like the meadow bushes and
# with less of the inner-crown shade in their sky term.
# At bare albedo 1.0 (s52) they overshot: tight boxes 66-69 against the desktop's 42-44 (critic
# s52), and grey: half the albedo and a slight olive cast (blue down).
# s53 read as one flat olive blob (critic s53: p10 34 against the desktop's 16, R-B 9 against 4,
# the shrub at z6 (760,122) 65 against 47): a dark core under the lit top (inner albedo and the
# inner sky term down; the vertex-colour R gradient runs bottom to top) and less olive.
# At inner 0.3 / sky 0.45 (s54p) the core went too dark: p50 32 against the desktop's 42-44.
PHONE_YARD_SHRUB = {"PhoneBareAlbedo": 0.5, "PhoneBareInner": 0.45, "PhoneBareTop": 1.0, "PhoneCrownInner": 0.6}
PHONE_YARD_SHRUB_TINT = (1.0, 0.98, 0.9)
YARD_SHRUB_KEYS = ("yard_lilac", "yard_berry", "yard_elder")


def yard_shrub_material(parent):
    """MI_PhoneYardShrub over the yard slot's instance; updated in place, never deleted."""
    mi = uu.load(DIR + "/MI_PhoneYardShrub")
    if mi is None:
        mi, _ = uu.create_asset("MI_PhoneYardShrub", DIR, unreal.MaterialInstanceConstant,
                                unreal.MaterialInstanceConstantFactoryNew())
    MEL.set_material_instance_parent(mi, parent)
    for k, v in PHONE_YARD_SHRUB.items():
        MEL.set_material_instance_scalar_parameter_value(mi, k, v)
    MEL.set_material_instance_vector_parameter_value(mi, "FoliageTint", unreal.LinearColor(*PHONE_YARD_SHRUB_TINT, 1.0))
    MEL.update_material_instance(mi)
    uu.save(mi)
    log("yard shrubs: %s over %s" % (mi.get_name(), parent.get_name()))
    return mi


# Bridges past the board edge (the far west truss, critic s52: dotted, p5-p95 spread 6 against the
# desktop's 14 in the full haze): instances of their slots at half the edge fog
# (materials.phone_edge_fog PhoneEdgeFogScale), on the phone map only. Half the fog alone left the
# pale chords as light dots over the haze (s53a); the desktop reads them as dark lines, so the
# albedo drops too (PhonePropAlbedo, prop_detail, 0.92 elsewhere).
FAR_PROP_EDGE_FOG = 0.5
FAR_PROP_ALBEDO = 0.6     # 0.35 (s53) read only dark, never lighter than the fog (critic s53)
FAR_PROP_DECK_ALBEDO = 0.35   # the deck stays dark under the lighter chords (critic s54)
FAR_PROP_SATURATION = 0.25    # the chords read cream at z20 against the desktop's neutral grey (critic s54)


# Owner (s54): the bridges on the board read too light. z6 centre bridge: the parapets' inner faces
# 71 against the desktop's 55, the near faces 90 against 87, the deck equal (68 / 67). Lumen keeps
# the inner faces in the sky's shade; here the parapets and abutments take x0.85, the deck as it is.
BRIDGE_ALBEDO = 0.92 * 0.85      # M_PropDetail's PhonePropAlbedo default is 0.92
BRIDGE_INNER_SHADE = 0.5          # the parapets' inner faces: 66 against the desktop's 55 (s56); 0.2 gave 62.6


def bridge_material(src):
    """MI_PhoneBridge_<src> over an on-board bridge slot (not the deck); updated in place."""
    if any(k in src.get_name().lower() for k in ("asphalt", "deck")):
        return src
    name = "MI_PhoneBridge_" + src.get_name()
    mi = uu.load(DIR + "/" + name)
    if mi is None:
        mi, _ = uu.create_asset(name, DIR, unreal.MaterialInstanceConstant, unreal.MaterialInstanceConstantFactoryNew())
    MEL.set_material_instance_parent(mi, src)
    MEL.set_material_instance_scalar_parameter_value(mi, "PhonePropAlbedo", BRIDGE_ALBEDO)
    MEL.set_material_instance_scalar_parameter_value(mi, "PhoneInnerShade", BRIDGE_INNER_SHADE)
    MEL.update_material_instance(mi)
    uu.save(mi)
    return mi


def far_prop_material(src):
    """MI_PhoneFar_<src> over a prop slot's instance; updated in place, never deleted."""
    name = "MI_PhoneFar_" + src.get_name()
    mi = uu.load(DIR + "/" + name)
    if mi is None:
        mi, _ = uu.create_asset(name, DIR, unreal.MaterialInstanceConstant, unreal.MaterialInstanceConstantFactoryNew())
    MEL.set_material_instance_parent(mi, src)
    MEL.set_material_instance_scalar_parameter_value(mi, "PhoneEdgeFogScale", FAR_PROP_EDGE_FOG)
    deck = any(k in src.get_name().lower() for k in ("asphalt", "deck"))
    MEL.set_material_instance_scalar_parameter_value(mi, "PhonePropAlbedo", FAR_PROP_DECK_ALBEDO if deck else FAR_PROP_ALBEDO)
    MEL.set_material_instance_scalar_parameter_value(mi, "PhonePropSaturation", FAR_PROP_SATURATION)
    MEL.update_material_instance(mi)
    uu.save(mi)
    return mi


def build_all():
    res = {"ground": build_ground(), "sky": build_sky(), "haze_floor": build_haze_floor(),
           "water_mat": build_water_material()}
    res["river"] = build_river_mesh()
    res["rain"] = build_rain_mesh(build_rain_material() if os.environ.get("PHONE_RAIN_OPAQUE") != "1"
                                  else build_rain_material("M_PhoneRain", unreal.BlendMode.BLEND_OPAQUE))
    if os.environ.get("PHONE_RAIN_PROBE") == "1":
        # Codex probes 1+2: a fresh translucent material, depth test off, magenta at opacity 1.
        res["rain_probe"] = build_rain_material("M_PhoneRainProbeT", unreal.BlendMode.BLEND_TRANSLUCENT, 0.0, True)
    if os.environ.get("PHONE_RAIN_ALPHA_PROBE") == "1":
        # Opacity ladder on separate drop sets: green at 0.3, red at 1.0 (the grey rain stays 0.08).
        res["rain_ladder"] = [
            build_rain_material("M_PhoneRainA30", rank_lo=0.1, tint=(0.0, 0.6, 0.0), alpha=0.3),
            build_rain_material("M_PhoneRainA100", rank_lo=0.2, tint=(0.6, 0.0, 0.0), alpha=1.0)]
    if os.environ.get("PHONE_TIME_DEBUG") == "1":
        res["time_debug"] = build_time_debug()
    return res
