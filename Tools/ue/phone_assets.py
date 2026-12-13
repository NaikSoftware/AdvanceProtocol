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


# --------------------------------------------------------------------------- ground

GROUND_HLSL = r"""
float2 uv = float2((WP.y - B.y) / B.z, (B.x + B.z - WP.x) / B.z);
return float3(uv, 0);
"""


GLOSS_HLSL = r"""
float k = saturate((C.b / max(C.r, 0.004) - 0.75) * 3.0);
return lerp(RM, RG, k);
"""


def build_ground():
    src = {k: os.path.join(GROUND_PNG, "T_PhoneGround_%s.png" % k) for k in ("C", "N")}
    if not all(os.path.exists(p) for p in src.values()):
        log("no baked ground textures in %s: phone keeps M_RiverLandscape" % GROUND_PNG)
        return None
    if os.environ.get("PHONE_REIMPORT_GROUND") == "1" or uu.load(DIR + "/T_PhoneGround_C") is None:
        import_png(src["C"], "T_PhoneGround_C", True, "TC_DEFAULT")
        import_png(src["N"], "T_PhoneGround_N", False, "TC_NORMALMAP")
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
    MEL.connect_material_property(out["N"], "RGB", unreal.MaterialProperty.MP_NORMAL)
    # Roughness is not baked (a SceneCapture has no source for it). Asphalt and puddles are the
    # only cool-toned ground (blue >= red; meadow, plough and mud are ochre, blue/red 0.3-0.5),
    # and on the desktop they read grey only through their sky sheen: give them their gloss back
    # from that tint, matte everywhere else.
    gl = custom(mat, GLOSS_HLSL, [("C", (out["C"], "RGB")),
                                  ("RM", node(mat, unreal.MaterialExpressionScalarParameter, -900, 300, parameter_name="RoughMatte", default_value=0.8)),
                                  ("RG", node(mat, unreal.MaterialExpressionScalarParameter, -900, 400, parameter_name="RoughGloss", default_value=0.3))],
                otype="CMOT_FLOAT1", x=-300, y=300, desc="GlossFromTint")
    MEL.connect_material_property(gl, "", unreal.MaterialProperty.MP_ROUGHNESS)
    finish(mat)
    log("M_PhoneLandscape built")
    return mat


# --------------------------------------------------------------------------- sky

def build_sky():
    mat = new_material("M_PhoneSky")
    uu.set_props(mat, {"shading_model": unreal.MaterialShadingModel.MSM_UNLIT, "is_sky": True,
                       "two_sided": True}, None, "M_PhoneSky")
    lum = node(mat, unreal.MaterialExpressionSkyAtmosphereViewLuminance, -600, 0)
    MEL.connect_material_property(lum, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)
    finish(mat)
    return mat


# --------------------------------------------------------------------------- river

SWELL_HLSL = r"""
float2 a = Texture2DSample(NA, NASampler, WP / 700.0 + T * float2(0.021, -0.013)).xy * 2.0 - 1.0;
float2 b = Texture2DSample(NB, NBSampler, WP / 470.0 + T * float2(-0.017, 0.024)).xy * 2.0 - 1.0;
return normalize(float3((a + b) * S, 1.0));
"""


def build_water_material():
    mat = new_material("M_PhoneWater")
    # World-space normal and two-sided: the ribbon is flat, its mesh has no authored normals or
    # tangents, and the winding cannot make it vanish.
    uu.set_props(mat, {"tangent_space_normal": False, "two_sided": True}, None, "M_PhoneWater")
    g = mat
    wp3 = node(g, unreal.MaterialExpressionWorldPosition, -1400, 0)
    wp = node(g, unreal.MaterialExpressionComponentMask, -1200, 0, r=True, g=True)
    link(wp3, wp)
    t = node(g, unreal.MaterialExpressionTime, -1200, 150)
    na = tex_object(g, "/Game/FX/Textures/T_water_normal_a", 300)
    nb = tex_object(g, "/Game/FX/Textures/T_water_normal_b", 450)
    s = node(g, unreal.MaterialExpressionScalarParameter, -1200, 600, parameter_name="SwellStrength", default_value=0.11)
    n = custom(g, SWELL_HLSL, [("WP", wp), ("T", t), ("NA", na), ("NB", nb), ("S", s)], desc="Swell")
    col = node(g, unreal.MaterialExpressionVectorParameter, -600, -300, parameter_name="WaterColor",
               default_value=unreal.LinearColor(0.045, 0.05, 0.045, 1))
    r = node(g, unreal.MaterialExpressionScalarParameter, -600, -150, parameter_name="Roughness", default_value=0.12)
    sp = node(g, unreal.MaterialExpressionScalarParameter, -600, -50, parameter_name="Specular", default_value=0.5)
    MEL.connect_material_property(col, "", unreal.MaterialProperty.MP_BASE_COLOR)
    MEL.connect_material_property(r, "", unreal.MaterialProperty.MP_ROUGHNESS)
    MEL.connect_material_property(sp, "", unreal.MaterialProperty.MP_SPECULAR)
    MEL.connect_material_property(n, "", unreal.MaterialProperty.MP_NORMAL)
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
    for i, p in enumerate(dense):
        a, b = dense[max(i - 1, 0)], dense[min(i + 1, len(dense) - 1)]
        tx, ty = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tx, ty) or 1.0
        nx, ny = -ty / ln, tx / ln
        row = []
        for k in range(across + 1):
            f = k / float(across) - 0.5
            row.append((p[0] + nx * f * p[3], p[1] + ny * f * p[3], p[2]))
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
        for (x, y, z) in r:
            v = smd.create_vertex()
            smd.set_vertex_position(v, unreal.Vector(x, y, z))
            vr.append(v)
        vid.append(vr)
    ntri = 0
    for i in range(len(rows) - 1):
        for k in range(len(rows[i]) - 1):
            quad = [vid[i][k], vid[i + 1][k], vid[i + 1][k + 1], vid[i][k + 1]]
            for tri in ((0, 1, 2), (0, 2, 3)):
                vis = []
                for q in tri:
                    vi = smd.create_vertex_instance(quad[q])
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


def build_all():
    res = {"ground": build_ground(), "sky": build_sky(), "water_mat": build_water_material()}
    res["river"] = build_river_mesh()
    return res
