"""M_RiverWaterBody: our own single-layer-water material for the WaterBodyRiver.

Why not the plugin's Water_Material_River (MI_RiverWater): it reads the water depth from the
water zone's WaterInfo texture, and here its transmitted light comes out black whatever the
Scattering/Absorption values (with Specular 0 the river was pure black, the bed invisible).
A plain single-layer-water material on the same body shows the bed and lit in-scattering, so
the look is built here from scratch, after the overcast brief: grey-silver, calm, rain-dimpled,
a soft muddy transition over the shallows and a faint wet line at the shore.

Depth comes from SceneDepthWithoutWater - PixelDepth (thickness along the view ray), not from
the WaterInfo texture, so it follows the terrain exactly.
Normal is in world XY only (two scrolling normal maps plus rain rings), so the ripples read the
same along the whole river; the ribbon's spline-mesh UVs made them fade downstream.
"""

import unreal

import ue_util as uu
import river_common as rc

NAME = "M_RiverWaterBody"
MEL = unreal.MaterialEditingLibrary


def build(Graph, materials_mod, log):
    import fx_materials
    fx_materials.log = log
    fx_materials.import_water_normals()
    mat = materials_mod.new_material(NAME)
    uu.set_props(mat, {"shading_model": unreal.MaterialShadingModel.MSM_SINGLE_LAYER_WATER,
                       "blend_mode": unreal.BlendMode.BLEND_OPAQUE,
                       "used_with_water": True}, log, NAME)
    g = Graph(mat)

    # ---- thickness of water under this pixel, and a 0..1 "shallow" weight
    sd = g.node(unreal.MaterialExpressionSceneDepthWithoutWater, -2000)
    pd = g.node(unreal.MaterialExpressionPixelDepth, -2000)
    depth = g.sat(g.div(g.sub(sd, pd), g.scalar("ShoreDepthCm", 110.0, "Shore")))   # 0 at shore, 1 deep
    shallow = g.sub(1.0, depth)

    # ---- normal: world-space swell + rain rings (uniform along the river)
    wp = g.mask(g.node(unreal.MaterialExpressionWorldPosition, -1800), r=True, g=True)
    t = g.node(unreal.MaterialExpressionTime, -1800)
    uva = g.add(g.div(wp, 700.0), g.mul(t, g.node(unreal.MaterialExpressionConstant2Vector, -1600, r=0.021, g=-0.013)))
    uvb = g.add(g.div(wp, 470.0), g.mul(t, g.node(unreal.MaterialExpressionConstant2Vector, -1600, r=-0.017, g=0.024)))
    na = g.tex("SwellA", "/Game/FX/Textures/T_water_normal_a", "normal", uv=uva)
    nb = g.tex("SwellB", "/Game/FX/Textures/T_water_normal_b", "normal", uv=uvb)
    comb = g.node(unreal.MaterialExpressionCustom, -200, description="SwellPlusRings",
                  output_type=unreal.CustomMaterialOutputType.CMOT_FLOAT3,
                  code="return normalize(float3((A.xy + B.xy) * S + R.xy, 1.0));")
    ins = []
    for n in ("A", "B", "R", "S"):
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", n)
        ins.append(ci)
    comb.set_editor_property("inputs", ins)
    g.link(na, comb, "A")
    g.link(nb, comb, "B")
    g.link(materials_mod.ripple_normal(g, broad=0.0, rings=0.45), comb, "R")
    g.link(g.scalar("SwellStrength", 0.09, "Water"), comb, "S")
    g.out(comb, "MP_NORMAL")

    # ---- surface: the sky reflection is what makes Godot's river silver
    fade = g.mul(shallow, shallow)
    # A faint wet line right at the waterline (3-15 cm of water): rougher and paler, broken up
    # by noise so it is not a drawn outline.
    noise = g.node(unreal.MaterialExpressionNoise, -1200, scale=0.02, levels=2, output_min=0.0, output_max=1.0)
    # Noise samples absolute world position when its Position pin is left open.
    line = g.mul(g.sat(g.div(g.sub(shallow, 0.80), 0.12)), g.add(0.35, g.mul(noise, 0.65)))
    g.out(g.lerp(g.vector("SurfaceColor", (0.05, 0.05, 0.048), "Water"),
                 g.vector("ShoreLineColor", (0.12, 0.11, 0.09), "Shore"), g.mul(line, g.scalar("ShoreLine", 0.15, "Shore"))),
          "MP_BASE_COLOR")
    g.out(g.lerp(g.lerp(g.scalar("Roughness", 0.09, "Water"), 0.3, fade), g.scalar("ShoreRoughness", 0.35, "Shore"), line),
          "MP_ROUGHNESS")
    # The sky reflection is what drew the hard paper-cut edge: full-strength silver right up to
    # the waterline over a darker bank. Over the last ShoreDepthCm of water the reflection fades
    # out (specular down, rougher), so thin water shows its muddy bed and melts into the bank.
    g.out(g.lerp(g.scalar("Specular", 0.32, "Water"), g.scalar("ShoreSpecular", 0.04, "Shore"), fade),
          "MP_SPECULAR")

    # ---- volume: grey-silver turbid water, browner (muddy) over the shallows
    so = g.node(unreal.MaterialExpressionSingleLayerWaterMaterialOutput, 0)
    scat = g.lerp(g.vector("Scattering", (0.18, 0.22, 0.19), "Water"),
                  g.vector("ShallowScattering", (0.13, 0.11, 0.07), "Shore"), g.mul(shallow, shallow))
    g.link(scat, so, "ScatteringCoefficients")
    g.link(g.vector("Absorption", (0.30, 0.34, 0.42), "Water"), so, "AbsorptionCoefficients")
    g.link(g.scalar("PhaseG", 0.2, "Water"), so, "PhaseG")
    materials_mod.compile_or_raise(mat)
    return mat


def ensure(Graph, materials_mod, log, force=False):
    path = rc.CONTENT_MATERIALS + "/" + NAME
    if not force and uu.eal().does_asset_exist(path):
        return unreal.load_asset(path)
    return build(Graph, materials_mod, log)
