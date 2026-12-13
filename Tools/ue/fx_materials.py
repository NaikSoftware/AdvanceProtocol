"""Materials and textures for the River atmosphere: rain streaks, wreck fire and smoke, scorch and
rut decals. Runs inside the editor (materials.ensure_all calls build_all; or run_in_editor.py).

Textures come from the Godot repo's CC0 flipbooks (assets/vfx, see SOURCES.md there):
  flame02.png       16 x 4 frames (Unity Labs Flame02, CC0), the Godot wreck fire
  smoke_column.png  8 x 8 frames (JangaFX EmberGen Ground Explosion, CC0), rolling dark smoke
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
VFX_SRC = "/home/naik/Dev/AdvanceProtocol/assets/vfx"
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


def _sub_uv(g, tex, x=-1000):
    e = g.node(unreal.MaterialExpressionParticleSubUV, x, texture=tex)
    uu.set_props(e, {"blend": False}, log, "ParticleSubUV")
    return e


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


def build_fire(g_cls, tex):
    """Wreck fire: Flame02 flipbook, plain alpha blend as in Godot fire.gdshader, emissive so it is
    the brightest thing on screen (brief 3a) and only it blooms."""
    mat = _mat("M_WreckFire", {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                               "shading_model": unreal.MaterialShadingModel.MSM_UNLIT,
                               "used_with_niagara_sprites": True, "two_sided": True})
    g = g_cls(mat)
    s = _sub_uv(g, tex)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1200)
    rgb = g.mul(g.mask(s, r=True, g=True, b=True), g.mask(pc, r=True, g=True, b=True))
    g.out(g.mul(rgb, g.scalar("Emissive", 900.0, "Fire")), "MP_EMISSIVE_COLOR")
    g.out(g.mul(g.mask(s, alpha=True, src_output="A"), g.mask(pc, alpha=True, src_output="A")), "MP_OPACITY")
    _compile(mat)
    return mat


def build_smoke(g_cls, tex):
    """Wreck smoke column (brief 3a: L* 12-27, a* ~ 0; gate F1: soft billowy lit volume).

    Lit translucent (volumetric non-directional lighting): the overcast sky light shades the
    column as a whole, and the flipbook's own baked roll (full RGB range, frame chosen by age)
    gives each puff its billows. The old unlit version squeezed the flipbook into 0.6-1 of its
    range and read as one flat grey stroke."""
    mat = _mat("M_WreckSmoke", {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                                "shading_model": unreal.MaterialShadingModel.MSM_DEFAULT_LIT,
                                "translucency_lighting_mode":
                                    unreal.TranslucencyLightingMode.TLM_VOLUMETRIC_NON_DIRECTIONAL,
                                "used_with_niagara_sprites": True, "two_sided": True})
    g = g_cls(mat)
    s = _sub_uv(g, tex)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1200)
    rgb = g.mask(s, r=True, g=True, b=True)
    g.out(g.mul(g.mul(rgb, g.mask(pc, r=True, g=True, b=True)), g.scalar("Albedo", 2.2, "Smoke")), "MP_BASE_COLOR")
    g.out(g.const(1.0), "MP_ROUGHNESS")
    g.out(g.const(0.0), "MP_SPECULAR")
    # Soft-particle depth fade so puffs do not cut lines into the ground.
    df = g.node(unreal.MaterialExpressionDepthFade, -600)
    uu.set_props(df, {"fade_distance_default": 200.0}, log, "DepthFade")
    op = g.mul(g.mask(s, alpha=True, src_output="A"), g.mask(pc, alpha=True, src_output="A"))
    g.link(op, df, ["InOpacity", "Opacity"])
    g.out(df, "MP_OPACITY")
    # Widening with age (gate F1: 3 -> 8 m): scale each sprite about its particle centre by
    # lerp(1, GrowTo, age). NS_WreckFire spawns 4.6 m sprites (~3 m of visible puff).
    age = g.node(unreal.MaterialExpressionParticleRelativeTime, -1400)
    wp = g.node(unreal.MaterialExpressionWorldPosition, -1400)
    pp = g.node(unreal.MaterialExpressionParticlePositionWS, -1400)
    grow = g.sub(g.lerp(1.0, g.scalar("GrowTo", 2.67, "Smoke"), age), 1.0)
    g.out(g.mul(g.sub(wp, pp), grow), "MP_WORLD_POSITION_OFFSET")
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
    r = g.add(d, g.mul(g.sub(g.mask(noise, g=True), 0.45), 0.25))
    edge = g.sat(g.div(g.sub(0.5, r), 0.22))
    alpha = g.mul(g.mul(edge, edge), g.scalar("Opacity", 0.97, "Scorch"))
    # DetailDark 0.12 left the scorch at L* ~25 (gate F9): core must be L* 10-15.
    g.out(g.mul(detail, g.scalar("DetailDark", 0.035, "Scorch")), "MP_BASE_COLOR")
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
    build_scorch(graph_cls, tmap)
    build_ruts(graph_cls, tmap)


if __name__ == "__main__":
    import materials
    lg = uu.make_log("fx_materials")
    materials.log = lg
    try:
        build_all(lg, materials.Graph, materials.texture_map())
    finally:
        lg.close()
