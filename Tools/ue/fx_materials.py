"""Materials and textures for the River atmosphere: rain streaks, wreck fire and smoke, scorch and
rut decals. Runs inside the editor (materials.ensure_all calls build_all; or run_in_editor.py).

Textures are read-only copies of the Godot repo's CC0 flipbooks (SourceAssets/godot_vfx, SOURCES.md):
  flame02.png       16 x 4 frames (Unity Labs Flame02, CC0), the wreck flame
  smoke_column.png  8 x 8 frames (JangaFX EmberGen Ground Explosion, CC0), the wreck smoke column
The wreck materials (M_WreckFire, M_WreckSmoke) are ports of the Godot wreck fire shaders.
RIVER_FX_ONLY=wreck rebuilds only them and the spark material.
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

MEL = unreal.MaterialEditingLibrary
FX_DIR = "/Game/FX"
FX_TEX_DIR = "/Game/FX/Textures"
# Read-only copies of the Godot repo's CC0 flipbooks (SourceAssets is not in git; SOURCES.md beside them).
VFX_SRC = os.path.join(os.path.dirname(os.path.dirname(_HERE)), "SourceAssets", "godot_vfx")
FLIPBOOKS = {"flame02": (16, 4), "smoke_column": (8, 8)}

log = None


def import_flipbooks():
    uu.ensure_dir(FX_TEX_DIR)
    out = {}
    for name in FLIPBOOKS:
        path = "%s/T_%s" % (FX_TEX_DIR, name)
        tex = uu.load(path)
        if tex is None:
            task = unreal.AssetImportTask()
            task.set_editor_property("filename", os.path.join(VFX_SRC, name + ".png"))
            task.set_editor_property("destination_path", FX_TEX_DIR)
            task.set_editor_property("destination_name", "T_" + name)
            task.set_editor_property("automated", True)
            task.set_editor_property("save", True)
            task.set_editor_property("replace_existing", True)
            unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
            tex = uu.load(path)
            if tex is None:
                raise RuntimeError("import of %s failed" % name)
            log.info("imported %s" % path)
        out[name] = tex
    return out


WATER_SRC = "/home/naik/Dev/AdvanceProtocol/assets/water"


def import_water_normals():
    """Godot's two water normal maps, for the river's scrolling swell (no periodic lattice)."""
    uu.ensure_dir(FX_TEX_DIR)
    for name in ("water_normal_a", "water_normal_b"):
        path = "%s/T_%s" % (FX_TEX_DIR, name)
        if uu.load(path) is not None:
            continue
        task = unreal.AssetImportTask()
        task.set_editor_property("filename", os.path.join(WATER_SRC, name + ".png"))
        task.set_editor_property("destination_path", FX_TEX_DIR)
        task.set_editor_property("destination_name", "T_" + name)
        task.set_editor_property("automated", True)
        task.set_editor_property("save", False)
        task.set_editor_property("replace_existing", True)
        unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
        tex = uu.load(path)
        if tex is None:
            raise RuntimeError("import of %s failed" % name)
        tex.set_editor_property("srgb", False)
        tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_NORMALMAP)
        tex.set_editor_property("flip_green_channel", True)     # Godot: OpenGL +Y
        uu.save(tex)
        log.info("imported %s" % path)


def _mat(name, props):
    mat, _ = uu.create_asset(name, FX_DIR, unreal.Material, unreal.MaterialFactoryNew())
    uu.set_props(mat, props, log, name)
    return mat


def build_rain_streak(g_cls):
    """Thin streak: particle colour (alpha 0.15-0.3, brief 3c), soft across, faded at both ends."""
    mat = _mat("M_RainStreak", {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                                "shading_model": unreal.MaterialShadingModel.MSM_UNLIT,
                                "used_with_niagara_sprites": True, "two_sided": True})
    g = g_cls(mat)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1200)
    tc = g.node(unreal.MaterialExpressionTextureCoordinate, -1400)
    u = g.mask(tc, r=True)
    v = g.mask(tc, g=True)
    across = g.sat(g.sub(1.0, g.mul(g.sub(g.mul(u, 2.0), 1.0), g.sub(g.mul(u, 2.0), 1.0))))
    along = g.sat(g.mul(g.mul(v, g.sub(1.0, v)), 4.0))
    g.out(g.mul(g.mask(pc, r=True, g=True, b=True), g.scalar("Brightness", 90.0, "Rain")), "MP_EMISSIVE_COLOR")
    g.out(g.mul(g.mul(across, along), g.mask(pc, alpha=True, src_output="A")), "MP_OPACITY")
    _compile(mat)
    return mat


# Port of the Godot wreck fire (AdvanceProtocol game/battle/shaders/fire.gdshader, fragment()):
# Flame02 frame crossfade, a near-white hot core mixed in at the middle of the flame base, alpha
# from the atlas, and the tongues fading out above MaxH. NS_WreckFire passes per flame
# Color = (frame 0-64, quad height cm, -, alpha); the sprite's UV is the atlas cell's UV.
FIRE_HLSL = r"""
float2 grid = float2(16.0, 4.0);
float frames = 64.0;
float2 uv = clamp(TexUV, 0.002, 0.998);
float f0 = floor(Frame);
float n0 = f0 - floor(f0 / frames) * frames;
float n1 = n0 + 1.0 - floor((n0 + 1.0) / frames) * frames;
float4 a = Texture2DSample(Tex, TexSampler, (uv + float2(n0 - floor(n0 / grid.x) * grid.x, floor(n0 / grid.x))) / grid);
float4 b = Texture2DSample(Tex, TexSampler, (uv + float2(n1 - floor(n1 / grid.x) * grid.x, floor(n1 / grid.x))) / grid);
float4 tex = lerp(a, b, Frame - f0);
float core = 1.0 - smoothstep(0.12, 0.3, abs(TexUV.x - 0.5));
float3 col = lerp(tex.rgb, float3(1.0, 0.80, 0.50), smoothstep(BaseV - 0.35, BaseV, TexUV.y) * 0.25 * core);
float vh = (BaseV - TexUV.y) * QH;
return float4(col, tex.a * Fade * (1.0 - smoothstep(MaxH * 0.7, MaxH, vh)));
"""

# Port of the Godot smoke column puff (wreck_layer.gd _COLUMN_CODE, fragment()): the JangaFX
# column atlas (8x8, plays once per puff by its height in the column, frames crossfaded), its UV
# wobbling slowly per puff. Color = (seed, puff age s, frame 0-63, alpha).
SMOKE_HLSL = r"""
float grid = 8.0;
float2 uv = TexUV + 0.035 * float2(sin(TexUV.y * 11.0 + Clock * 1.7 + Seed * 20.0), cos(TexUV.x * 9.0 - Clock * 1.3 + Seed * 13.0));
uv = clamp(uv, 0.002, 0.998);
float f0 = floor(Frame);
float n0 = clamp(f0, 0.0, 63.0);
float n1 = clamp(f0 + 1.0, 0.0, 63.0);
float4 a = Texture2DSample(Tex, TexSampler, (uv + float2(n0 - floor(n0 / grid) * grid, floor(n0 / grid))) / grid);
float4 b = Texture2DSample(Tex, TexSampler, (uv + float2(n1 - floor(n1 / grid) * grid, floor(n1 / grid))) / grid);
float4 tex = lerp(a, b, Frame - f0);
return float4(tex.rgb, tex.a * min(Fade * Dens, 1.0));
"""


def _custom(g, code, inputs, x=-1000, out_type="CMOT_FLOAT4", desc="Custom"):
    e = g.node(unreal.MaterialExpressionCustom, x, code=code,
               output_type=getattr(unreal.CustomMaterialOutputType, out_type), description=desc)
    ins = []
    for n in inputs:
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", n)
        ins.append(ci)
    e.set_editor_property("inputs", ins)
    for n, src in inputs.items():
        # (expression, output pin) picks one pin, e.g. ParticleColor "A": its default pin is RGB only.
        src, pin = src if isinstance(src, tuple) else (src, "")
        g.link(src, e, n, pin)
    return e


# This scene's manual exposure: EV100 11 (f/8, 1/32 s, ISO 100) with +3.5 bias (build_level.py
# build_post_process), so pre-tonemap scene colour = emissive / (1.2 x 2^7.5) = emissive / 217.
SCENE_EXPOSURE_INV = 1.2 * 2.0 ** (11.0 - 3.5)


def _display(g, rgb):
    """Colour as Godot shows it from an unshaded material: 1.0 here is 1.0 before the tonemapper.
    A constant, not the EyeAdaptationInverse node: that node blew the flame card's faint brown halo
    up to white rectangles here."""
    return g.mul(rgb, g.scalar("ExposureInv", SCENE_EXPOSURE_INV, "Exposure"))


def _unlit(name):
    # Unlit translucent, no lighting of any kind: the cheapest translucent path on the mobile
    # renderer, and what Godot draws (render_mode unshaded, blend_mix).
    return _mat(name, {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                       "shading_model": unreal.MaterialShadingModel.MSM_UNLIT,
                       "used_with_niagara_sprites": True, "two_sided": True})


def _depth_fade(g, opacity, fade_cm, x=-600, phone_opacity=None):
    """DepthFade for the desktop only. On the phone (mobile renderer, ES3.1 feature level) the
    translucent pass reads no scene depth here, so DepthFade returned 0 and every flame and smoke
    sprite was fully transparent (only the fire's light showed): the ES3_1 pin takes the plain
    opacity."""
    df = g.node(unreal.MaterialExpressionDepthFade, x)
    uu.set_props(df, {"fade_distance_default": fade_cm}, log, "DepthFade")
    g.link(opacity, df, ["InOpacity", "Opacity"])
    sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, x + 200)
    g.link(df, sw, "Default")
    g.link(phone_opacity if phone_opacity is not None else opacity, sw, "ES3_1")
    return sw


def build_fire(g_cls, tex):
    """Wreck flame: Godot fire.gdshader, frame for frame. Godot draws ALBEDO = colour x gain 1.6
    unshaded; here Emissive scales it into this scene's exposure (calibrated against Godot frames)."""
    mat = _unlit("M_WreckFire")
    g = g_cls(mat)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1600)
    e = _custom(g, FIRE_HLSL, {
        "TexUV": g.node(unreal.MaterialExpressionTextureCoordinate, -1600),
        "Frame": g.mask(pc, r=True),
        "QH": g.mask(pc, g=True),
        "Fade": (pc, "A"),
        "BaseV": g.scalar("BaseV", 0.92, "Fire"),
        "MaxH": g.scalar("MaxH", 480.0, "Fire"),
        "Tex": g.node(unreal.MaterialExpressionTextureObject, -1600, texture=tex),
    }, desc="Flame02")
    em = g.mul(g.mask(e, r=True, g=True, b=True), g.scalar("Emissive", 0.9, "Fire"))
    # Phone: the flame core clipped to solid white (critic s48: 234 px of white core against the
    # desktop's 15).
    esw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -300)
    g.link(em, esw, "Default")
    g.link(g.mul(em, g.scalar("PhoneFireEmissive", 0.6, "Fire")), esw, "ES3_1")
    g.out(_display(g, esw), "MP_EMISSIVE_COLOR")
    # Soft edge where the base sinks into the hull: Godot soft_fade 0.08 tile = 64 cm.
    g.out(_depth_fade(g, g.mask(e, alpha=True), 64.0), "MP_OPACITY")
    _compile(mat)
    return mat


def build_smoke(g_cls, tex):
    """Wreck smoke puff: Godot _COLUMN_CODE fragment. Unlit: the atlas carries its own baked
    overcast lighting; River is overcast (sky_clear 0), so Godot's sun term is zero there too.
    Far away the column goes 25 % darker and up to 1.6x denser (Godot: 12-30 tiles from the camera)."""
    mat = _unlit("M_WreckSmoke")
    g = g_cls(mat)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1600)
    k = g.sat(g.div(g.sub(g.node(unreal.MaterialExpressionPixelDepth, -1600), 9600.0), 14400.0))
    far = g.mul(g.mul(k, k), g.sub(3.0, g.mul(k, 2.0)))
    e = _custom(g, SMOKE_HLSL, {
        "TexUV": g.node(unreal.MaterialExpressionTextureCoordinate, -1600),
        "Seed": g.mask(pc, r=True),
        "Clock": g.mask(pc, g=True),
        "Frame": g.mask(pc, b=True),
        "Fade": (pc, "A"),
        "Dens": g.lerp(1.0, 1.6, far),
        "Tex": g.node(unreal.MaterialExpressionTextureObject, -1600, texture=tex),
    }, desc="SmokeColumn")
    dark = g.lerp(1.0, 0.75, far)
    col = g.mul(g.mul(g.mask(e, r=True, g=True, b=True), dark), g.scalar("Emissive", 1.0, "Smoke"))
    # Phone (ES3_1): with no soft depth fade and no TAA the column read as an opaque black pillar
    # hiding the wreck at zoom 12-20 (critic), and near-black and clumpy at 1.6 (critic s20):
    # about L45 on screen.
    # Near the flames it then read too pale (critic s45: the desktop's column is ~L25 at its root):
    # darker for the first third of a puff's life, which is its lowest stretch.
    root = g.lerp(g.scalar("PhoneSmokeRootDark", 0.2, "Smoke"), 1.0,
                  g.sat(g.mul(g.node(unreal.MaterialExpressionParticleRelativeTime, -900), 1.0 / 0.3)))
    csw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -300)
    g.link(col, csw, "Default")
    g.link(g.mul(g.mul(col, g.scalar("PhoneSmokeLight", 2.6, "Smoke")), root), csw, "ES3_1")
    g.out(_display(g, csw), "MP_EMISSIVE_COLOR")
    # Godot soft_fade 0.15 tile = 120 cm, only where a puff cuts into the ground or the hull.
    a = g.mask(e, alpha=True)
    # Phone: dense at the hull, thinning with height (critic s12: a uniform veil smeared over the
    # river): x PhoneSmokeOpacity when born, fading to 0 as it ages. x 1.6 (critic s48: a thin grey
    # ribbon against the desktop's broad black plume).
    # The puff's age stands in for its height (it rises all its life).
    age = g.node(unreal.MaterialExpressionParticleRelativeTime, -900)
    hfade = g.sat(g.sub(1.0, age))
    p_op = g.mul(g.mul(a, g.scalar("PhoneSmokeOpacity", 0.85 * 1.6, "Smoke")), g.mul(hfade, hfade))
    # Phone: a round soft edge, the late atlas frames fill their cell and the card's straight edges
    # showed (critic s47).
    rim = _custom(g, "float r = length(TexUV - 0.5); return 1.0 - smoothstep(0.3, 0.5, r);",
                  {"TexUV": g.node(unreal.MaterialExpressionTextureCoordinate, -900)}, desc="SoftRim", out_type="CMOT_FLOAT1")
    p_op = g.mul(p_op, rim)
    g.out(_depth_fade(g, a, 120.0, x=-400, phone_opacity=p_op),
          "MP_OPACITY")
    _compile(mat)
    return mat


def build_spark(g_cls):
    """Embers over the fire: a soft hot dot, additive."""
    mat = _mat("M_WreckSpark", {"blend_mode": unreal.BlendMode.BLEND_ADDITIVE,
                                "shading_model": unreal.MaterialShadingModel.MSM_UNLIT,
                                "used_with_niagara_sprites": True, "two_sided": True})
    g = g_cls(mat)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1200)
    tc = g.node(unreal.MaterialExpressionTextureCoordinate, -1400)
    d = g.node(unreal.MaterialExpressionDistance, -1200)
    g.link(tc, d, "A")
    g.link(g.node(unreal.MaterialExpressionConstant2Vector, -1400, r=0.5, g=0.5), d, "B")
    dot = g.sat(g.sub(1.0, g.mul(d, 2.0)))
    dot = g.mul(dot, dot)
    # Godot draws its embers additive at their ramp colour x 1 (unshaded).
    g.out(_display(g, g.mul(g.mul(g.mask(pc, r=True, g=True, b=True), g.mul(dot, g.mask(pc, alpha=True, src_output="A"))),
                            g.scalar("Emissive", 1.0, "Spark"))), "MP_EMISSIVE_COLOR")
    _compile(mat)
    return mat


def build_scorch(g_cls, tmap):
    """Scorch under the wreck (brief 5): core L* 10-15, D 10-14 m, edge fading over 2-4 m;
    burned_ground_01 is detail inside it, never its shape. Deferred decal, radial in decal UV."""
    mat = _mat("M_Scorch", {"material_domain": unreal.MaterialDomain.MD_DEFERRED_DECAL,
                            "blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT})
    g = g_cls(mat)
    tc = g.node(unreal.MaterialExpressionTextureCoordinate, -1400)
    d = g.node(unreal.MaterialExpressionDistance, -1200)
    g.link(tc, d, "A")
    g.link(g.node(unreal.MaterialExpressionConstant2Vector, -1400, r=0.5, g=0.5), d, "B")
    wp = g.node(unreal.MaterialExpressionWorldPosition, -1800)
    xy = g.mask(wp, r=True, g=True)
    detail = g.tex("Detail", rc_role(tmap, "burned_ground_01", "albedo"), "albedo", g.div(xy, 300.0))
    noise = g.tex("Macro", rc_role(tmap, "dirt_aerial_03", "albedo"), "albedo", g.div(xy, 1500.0))
    # radius in UV: 0.5 = decal edge (decal 14 m across): core to r 0.25 (7 m), out to 0.5.
    # An irregular burnt patch, not a disc: the radius swings +-0.17 with a 2.5 m noise, and the
    # char is broken into patches by the detail scan, so grass shows through (a uniform black
    # 13 m disc read as a hole under the smoke, gate).
    lobes = g.tex("Lobes", rc_role(tmap, "dirt_aerial_03", "albedo"), "albedo", g.div(xy, 250.0))
    r = g.add(d, g.add(g.mul(g.sub(g.mask(noise, g=True), 0.45), 0.25), g.mul(g.sub(g.mask(lobes, g=True), 0.45), 0.7)))
    edge = g.sat(g.div(g.sub(0.42, r), 0.25))
    patchy = g.sat(g.add(g.mul(g.sub(g.mask(detail, g=True), 0.08), 6.0), 0.35))
    alpha = g.mul(g.mul(g.mul(edge, edge), patchy), g.scalar("Opacity", 0.8, "Scorch"))
    g.out(g.mul(detail, g.scalar("DetailDark", 0.06, "Scorch")), "MP_BASE_COLOR")
    g.out(g.scalar("Roughness", 0.55, "Scorch"), "MP_ROUGHNESS")
    g.out(alpha, "MP_OPACITY")
    _compile(mat)
    return mat


def build_ruts(g_cls, tmap):
    """Tank ruts (brief 5): two tracks 0.65 m wide, 3.5 m outer width, wet dL* -8..-12 with
    puddles in 30-50 % of the length. Deferred decal; decal X runs along the track."""
    mat = _mat("M_TankRuts", {"material_domain": unreal.MaterialDomain.MD_DEFERRED_DECAL,
                              "blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT})
    g = g_cls(mat)
    tc = g.node(unreal.MaterialExpressionTextureCoordinate, -1400)
    v = g.mask(tc, g=True)            # across the track (decal 4 m wide)
    wp = g.node(unreal.MaterialExpressionWorldPosition, -1800)
    xy = g.mask(wp, r=True, g=True)
    noise = g.tex("Macro", rc_role(tmap, "dirt_aerial_03", "albedo"), "albedo", g.div(xy, 700.0))
    mud = g.tex("Mud", rc_role(tmap, "brown_mud_02", "albedo"), "albedo", g.div(xy, 200.0))
    # |v - 0.5| in [0.275, 0.4375] is a track (0.65 m of the 4 m decal width) on each side.
    av = _abs(g, g.sub(v, 0.5))
    track = g.mul(g.sat(g.div(g.sub(av, 0.265), 0.03)), g.sat(g.div(g.sub(0.4475, av), 0.03)))
    n = g.mask(noise, g=True)
    puddle = g.mul(track, g.sat(g.mul(g.sub(n, 0.52), 12.0)))
    ends = g.sat(g.mul(g.mul(g.mask(tc, r=True), g.sub(1.0, g.mask(tc, r=True))), 12.0))
    alpha = g.mul(g.mul(track, ends), g.scalar("Opacity", 0.85, "Ruts"))
    # Tracks never mark the asphalt: fade out over the asphalt edge (road field R = distance to the
    # asphalt centre line / 16 m, gen_ground_fields.py), whose half-width is 2.3 m +- noise.
    import materials as M
    rf_uv = g.div(g.sub(xy, g.node(unreal.MaterialExpressionConstant2Vector, -1400, r=M.ROAD_FIELD["origin_cm"][0],
                                    g=M.ROAD_FIELD["origin_cm"][1])),
                  g.node(unreal.MaterialExpressionConstant2Vector, -1400, r=M.ROAD_FIELD["size_cm"][0],
                         g=M.ROAD_FIELD["size_cm"][1]))
    rf = M.plain_tex(g, "RoadField", M.GROUND_TEX + "/T_RoadField", rf_uv)
    off_asph = g.sat(g.div(g.sub(g.mul(g.mask(rf, r=True), 16.0), 2.45), 0.3))
    alpha = g.mul(alpha, off_asph)
    col = g.lerp(g.mul(mud, 0.32), g.const3((0.02, 0.021, 0.022)), puddle)
    g.out(col, "MP_BASE_COLOR")
    g.out(g.lerp(0.45, 0.04, puddle), "MP_ROUGHNESS")
    g.out(alpha, "MP_OPACITY")
    _compile(mat)
    return mat


def _abs(g, a):
    e = g.node(unreal.MaterialExpressionAbs)
    g.link(a, e, "")
    return e


def rc_role(tmap, name, role):
    return tmap[name]["roles"][role]


def _compile(mat):
    errors = MEL.recompile_material(mat)
    if errors:
        raise RuntimeError("%s failed to compile: %s" % (mat.get_name(), list(errors)))
    MEL.layout_material_expressions(mat)
    uu.save(mat)
    log.info("compiled %s" % mat.get_path_name())


def build_all(log_, graph_cls, tmap):
    global log
    log = log_
    uu.ensure_dir(FX_DIR)
    tex = import_flipbooks()
    build_rain_streak(graph_cls)
    build_fire(graph_cls, tex["flame02"])
    build_smoke(graph_cls, tex["smoke_column"])
    build_spark(graph_cls)
    build_scorch(graph_cls, tmap)
    build_ruts(graph_cls, tmap)


if __name__ == "__main__":
    import materials
    lg = uu.make_log("fx_materials")
    materials.log = lg
    try:
        if os.environ.get("RIVER_FX_ONLY") == "wreck":
            log = lg
            uu.ensure_dir(FX_DIR)
            t = import_flipbooks()
            build_fire(materials.Graph, t["flame02"])
            build_smoke(materials.Graph, t["smoke_column"])
            build_spark(materials.Graph)
        elif os.environ.get("RIVER_FX_ONLY") == "ruts":
            log = lg
            build_ruts(materials.Graph, materials.texture_map())
        else:
            build_all(lg, materials.Graph, materials.texture_map())
    finally:
        lg.close()
