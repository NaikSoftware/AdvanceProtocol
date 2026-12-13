"""Materials and textures for the River atmosphere: rain streaks, wreck fire and smoke, scorch and
rut decals. Runs inside the editor (materials.ensure_all calls build_all; or run_in_editor.py).

Textures come from the Godot repo's CC0 flipbooks (assets/vfx, see SOURCES.md there):
  flame02.png       16 x 4 frames (Unity Labs Flame02, CC0), the Godot wreck fire
  smoke_column.png  8 x 8 frames (JangaFX EmberGen Ground Explosion, CC0); no longer used by the
                    wreck smoke (one explosion shape in every frame read as bubbling puffs)
T_SmokeTile comes from the engine's NiagaraToolsets template content (tiling baked billows).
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
    # Frames crossfade: each flame plays the atlas at its own rate and phase (fx_niagara).
    s = g.node(unreal.MaterialExpressionParticleSubUV, -1000, texture=tex)
    uu.set_props(s, {"blend": True}, log, "ParticleSubUV")
    pc = g.node(unreal.MaterialExpressionParticleColor, -1200)
    rgb = g.mul(g.mask(s, r=True, g=True, b=True), g.mask(pc, r=True, g=True, b=True))
    # No pale yellow-white cores: Flame02's hot centre at x900 bloomed into cream blobs at the
    # flame tips (gate). The flipbook's value is kept as the shape (rgb^1.6 deepens the mid-tones)
    # and the hue is pinned to orange-red, so the brightest pixel stays a saturated orange.
    lum = g.pow(g.sat(g.mask(rgb, g=True)), 1.6)
    rgb = g.mul(lum, g.vector("FlameColor", (1.0, 0.36, 0.09), "Fire"))
    g.out(g.mul(rgb, g.scalar("Emissive", 600.0, "Fire")), "MP_EMISSIVE_COLOR")
    # Soft particles: the flame cards stood on the hull with straight horizontal cut lines
    # where they went into it.
    df = g.node(unreal.MaterialExpressionDepthFade, -600)
    uu.set_props(df, {"fade_distance_default": 35.0}, log, "DepthFade")
    g.link(g.mul(g.mask(s, alpha=True, src_output="A"), g.mask(pc, alpha=True, src_output="A")), df, ["InOpacity", "Opacity"])
    g.out(df, "MP_OPACITY")
    _compile(mat)
    return mat


SMOKE_TILE_SRC = "/NiagaraToolsets/Templates/Textures/T_SmokeTile"
SMOKE_TILE = FX_TEX_DIR + "/T_SmokeTile"

# One smoke puff, sampled from a tiling baked billow texture instead of an animated flipbook.
# Every puff reads its own window of the tile (per-particle seed: offset, scale, a second rotated
# layer), the two layers drift at incommensurate rates, and the silhouette is the texture's own
# billows eroded by an age-driven threshold. No frame ever steps, no two puffs share a shape, and
# nothing in it repeats on a short period: the JangaFX column atlas used before is one explosion
# shape in every frame and, played by age, made each puff bloom like a bubble.
SMOKE_HLSL = r"""
float2 c = UV - 0.5;
float r = length(c) * 2.0;
float2 o = float2(frac(Seed * 7.31), frac(Seed * 3.97));
float s = 0.38 + 0.22 * frac(Seed * 13.7);
float2 ua = c * s + o + T * float2(0.0041, 0.0063);
float2 ub = float2(c.y, -c.x) * (s * 0.61) + o.yx + 0.37 - T * float2(0.0052, -0.0033);
float a = Texture2DSample(Tex, TexSampler, ua).r;
float b = Texture2DSample(Tex, TexSampler, ub).r;
float d = a * 0.62 + b * 0.38;
float mask = saturate(1.0 - r * r * (0.7 + 0.6 * (1.0 - b)));
float dens = saturate((d * d * d * mask * 1.6 - Ero - 0.15) / 0.3);
return float2(dens * dens * (3.0 - 2.0 * dens), a * 0.65 + b * 0.35);
"""


def import_smoke_tile():
    """The NiagaraToolsets template smoke tile (engine content), copied into the project."""
    if uu.load(SMOKE_TILE) is None:
        if not unreal.EditorAssetLibrary.duplicate_asset(SMOKE_TILE_SRC, SMOKE_TILE):
            raise RuntimeError("could not copy %s" % SMOKE_TILE_SRC)
        uu.save(SMOKE_TILE)
        log.info("copied %s -> %s" % (SMOKE_TILE_SRC, SMOKE_TILE))
    return uu.load(SMOKE_TILE)


def build_smoke(g_cls, tile):
    """Wreck smoke puff (brief 3a: L* 12-27, a* ~ 0). Lit translucent, per-pixel forward lighting:
    the overcast sky shades the plume, the tile's own billows give each puff its relief.

    Particle colour is a parameter block, not a colour (NS_WreckFire, fx_niagara.build_wreck):
    R per-puff seed, G brightness (dark oily base -> grey aloft), B erosion (the puff frays into
    wisps as it ages), A opacity."""
    # Per-pixel forward lighting, not the translucency lighting volume: the volume's cascades are
    # placed by camera distance, and from the z12 camera the plume fell in a coarse cascade and lit
    # up almost white while the same plume was dark grey at z6.
    mat = _mat("M_WreckSmoke", {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                                "shading_model": unreal.MaterialShadingModel.MSM_DEFAULT_LIT,
                                "translucency_lighting_mode":
                                    unreal.TranslucencyLightingMode.TLM_SURFACE_PER_PIXEL_LIGHTING,
                                "used_with_niagara_sprites": True, "two_sided": True})
    g = g_cls(mat)
    pc = g.node(unreal.MaterialExpressionParticleColor, -1600)
    e = g.node(unreal.MaterialExpressionCustom, -1000, code=SMOKE_HLSL,
               output_type=unreal.CustomMaterialOutputType.CMOT_FLOAT2, description="SmokePuff")
    ins = []
    for n in ("UV", "Seed", "Ero", "T", "Tex"):
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", n)
        ins.append(ci)
    e.set_editor_property("inputs", ins)
    g.link(g.node(unreal.MaterialExpressionTextureCoordinate, -1600), e, "UV")
    g.link(g.mask(pc, r=True), e, "Seed")
    g.link(g.mask(pc, b=True), e, "Ero")
    g.link(g.node(unreal.MaterialExpressionTime, -1600), e, "T")
    g.link(g.node(unreal.MaterialExpressionTextureObject, -1600, texture=tile), e, "Tex")
    dens = g.mask(e, r=True)
    shade = g.mask(e, g=True)
    # The tile's own shading is the billow relief: spread it (shade^3) or the overlap of many
    # rotated puffs averages it into a soft grey blur.
    # G is the puff's height in the plume (0 at the flames, 1 aloft): a dark brown-grey oily base
    # turning into lighter, sky-lit grey on top. The tile's relief (shade) self-shadows each puff:
    # its hollows go ~0.45x, its lit billows ~1.3x. Near-black everywhere (0.07-0.3 x 0.25) read
    # as an unlit black blob (gate).
    relief = g.add(g.mul(g.pow(shade, 2.0), 1.1), 0.4)
    tint = g.lerp(g.vector("BaseTint", (0.03, 0.025, 0.02), "Smoke"), g.vector("TopTint", (0.13, 0.13, 0.135), "Smoke"),
                  g.mask(pc, g=True))
    g.out(g.mul(tint, relief), "MP_BASE_COLOR")
    g.out(g.const(1.0), "MP_ROUGHNESS")
    g.out(g.const(0.0), "MP_SPECULAR")
    # Fire glow from below on the youngest puffs (the plume is born in the flames).
    age = g.node(unreal.MaterialExpressionParticleRelativeTime, -1600)
    glow = g.sat(g.sub(1.0, g.div(age, g.scalar("GlowAge", 0.07, "Smoke"))))
    g.out(g.mul(g.mul(g.vector("GlowColor", (1.0, 0.4, 0.12), "Smoke"), g.mul(dens, shade)),
                g.mul(g.mul(glow, glow), g.scalar("Glow", 5.0, "Smoke"))), "MP_EMISSIVE_COLOR")
    # Soft-particle depth fade so puffs do not cut lines into the hull or the ground.
    df = g.node(unreal.MaterialExpressionDepthFade, -600)
    uu.set_props(df, {"fade_distance_default": 180.0}, log, "DepthFade")
    g.link(g.mul(dens, g.mask(pc, alpha=True, src_output="A")), df, ["InOpacity", "Opacity"])
    g.out(df, "MP_OPACITY")
    _compile(mat)
    return mat


def build_spark(g_cls):
    """Embers over the fire: a soft hot dot (velocity-aligned, so it streaks), additive."""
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
    # 300 bloomed every ember into a 0.35 m cream blob; 70 keeps them small and orange.
    g.out(g.mul(g.mul(g.mask(pc, r=True, g=True, b=True), g.mul(dot, g.mask(pc, alpha=True, src_output="A"))),
                g.scalar("Emissive", 40.0, "Spark")), "MP_EMISSIVE_COLOR")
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
    build_smoke(graph_cls, import_smoke_tile())
    build_spark(graph_cls)
    build_scorch(graph_cls, tmap)
    build_ruts(graph_cls, tmap)


if __name__ == "__main__":
    import materials
    lg = uu.make_log("fx_materials")
    materials.log = lg
    try:
        if os.environ.get("RIVER_FX_ONLY") == "ruts":
            log = lg
            build_ruts(materials.Graph, materials.texture_map())
        else:
            build_all(lg, materials.Graph, materials.texture_map())
    finally:
        lg.close()
