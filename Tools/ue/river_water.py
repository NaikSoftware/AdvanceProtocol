"""M_RiverWaterBody: our own single-layer-water material for the WaterBodyRiver.

Why not the plugin's Water_Material_River (MI_RiverWater): it reads the water depth from the
water zone's WaterInfo texture, and here its transmitted light comes out black whatever the
Scattering/Absorption values (with Specular 0 the river was pure black, the bed invisible).
A plain single-layer-water material on the same body shows the bed and lit in-scattering, so
the look is built here from scratch, after the overcast brief: grey-silver, calm, rain-dimpled,
a soft muddy transition over the shallows and a faint wet line at the shore.

Depth comes from SceneDepthWithoutWater - PixelDepth (thickness along the view ray), not from
the WaterInfo texture, so it follows the terrain exactly.
Normal is in world XY only (two flow-mapped normal maps plus rain rings), so the ripples read the
same along the whole river; the ribbon's spline-mesh UVs made them fade downstream.
"""

import math
import os
import unreal

import ue_util as uu
import river_common as rc

NAME = "M_RiverWaterBody"

FLOW_HLSL = r"""
// WP world XY cm, T s, V river velocity (cm/s, WaterInfo), K share of it the swell moves at,
// Wd a wind drift (cm/s) where the river barely moves, PA / PB the two maps' periods (cm).
const float P = 6.0;
float ph0 = frac(T / P);
float ph1 = frac(T / P + 0.5);
float w1 = abs(2.0 * ph0 - 1.0);          // layer 0 resets at ph0 = 0 where its weight is 0
float2 v = V * K + Wd;
float2 o0 = v * ph0 * P, o1 = v * ph1 * P + float2(173.0, 91.0);
float2 a0 = Texture2DSample(NA, NASampler, (WP - o0) / PA).xy * 2.0 - 1.0;
float2 a1 = Texture2DSample(NA, NASampler, (WP - o1) / PA).xy * 2.0 - 1.0;
float2 b0 = Texture2DSample(NB, NBSampler, (WP - o0 * 1.15) / PB + 0.37).xy * 2.0 - 1.0;
float2 b1 = Texture2DSample(NB, NBSampler, (WP - o1 * 1.15) / PB + 0.37).xy * 2.0 - 1.0;
float2 n = lerp(a0 + b0, a1 + b1, w1) * S;
return float3(n, 1.0);
"""


def fls(g, desktop, mobile, x=-900):
    """FeatureLevelSwitch: the desktop value by default, the phone's on ES3_1."""
    sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, x)
    g.link(desktop, sw, "Default")
    g.link(mobile, sw, "ES3_1")
    return sw


def wp_xy(g):
    return g.mask(g.node(unreal.MaterialExpressionWorldPosition, -1800), r=True, g=True)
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

    # ---- height: lift every vertex onto the river's real surface
    # The water zone draws a river as flat quadtree tiles, each at the highest water Z inside it
    # (WaterQuadTree.cpp: BaseHeight = Bounds.Max.Z for rivers). The river falls ~0.9 m over
    # 420 m, so neighbouring 24 m tiles stood at different heights and every tile border was a
    # step: a 1-2 px dark line across the water, bank to bank. The plugin's own materials move
    # the vertices onto the WaterInfo height (WaterHeightMappingVS); this does the same with
    # WaterBodyData's "Water Z Height", clamped so a bad WaterInfo sample cannot fling a vertex.
    wpos = g.node(unreal.MaterialExpressionWorldPosition, -2400)
    wbd = g.node(unreal.MaterialExpressionMaterialFunctionCall, -2200)
    wbd.set_material_function(unreal.load_asset("/Water/Materials/Functions/WaterBodyData"))
    g.link(wpos, wbd, "Position")
    dz = g.sub(g.mask(wbd, r=True, src_output="Water Z Height"), g.mask(wpos, b=True))
    cl = g.node(unreal.MaterialExpressionClamp, -1900, min_default=-150.0, max_default=150.0)
    g.link(dz, cl, "")
    wpo = g.node(unreal.MaterialExpressionAppendVector, -1800)
    g.link(g.node(unreal.MaterialExpressionConstant2Vector, -1900, r=0.0, g=0.0), wpo, "A")
    g.link(cl, wpo, "B")
    g.out(wpo, "MP_WORLD_POSITION_OFFSET")

    # ---- thickness of water under this pixel, and a 0..1 "shallow" weight
    sd = g.node(unreal.MaterialExpressionSceneDepthWithoutWater, -2000)
    pd = g.node(unreal.MaterialExpressionPixelDepth, -2000)
    depth = g.sat(g.div(g.sub(sd, pd), g.scalar("ShoreDepthCm", 110.0, "Shore")))   # 0 at shore, 1 deep
    shallow = g.sub(1.0, depth)

    # ---- normal: the swell drifts downstream with the river's own velocity (WaterInfo), plus rain
    # Two-phase flow mapping: each normal map is sampled twice, displaced along the flow by a
    # phase that wraps every FlowPeriod s, the copies crossfaded so the wrap is never seen.
    # A fixed scroll left the river looking frozen at real speed (mean frame diff 0.07 vs the
    # meadow's 0.74); the velocity follows every bend, so the water visibly runs downstream.
    wind = g.node(unreal.MaterialExpressionAppendVector, -1100)
    g.link(g.scalar("PhoneWindX", 22.0, "Phone"), wind, "A")
    g.link(g.scalar("PhoneWindY", -14.0, "Phone"), wind, "B")
    flow = materials_mod.custom(g, "FlowSwell", FLOW_HLSL, "CMOT_FLOAT3", [
        ("WP", wp_xy(g)), ("T", g.node(unreal.MaterialExpressionTime, -1800)),
        ("V", (wbd, "Velocity")),
        ("NA", materials_mod.tex_object(g, "SwellA", "/Game/FX/Textures/T_water_normal_a")),
        ("NB", materials_mod.tex_object(g, "SwellB", "/Game/FX/Textures/T_water_normal_b")),
        # Phone (river plan, s56): broader and stronger swell, a wind drift so it moves where the
        # river is slow, the same four samples. Speed 0.40 and wind (11, -7) left the z12 water
        # near still on the Pixel (rain-filtered frame diff 0.43 per 0.1 s): 0.6 and (22, -14).
        ("K", fls(g, g.scalar("FlowScale", 0.35, "Water"), g.scalar("PhoneFlowScale", 0.6, "Phone"))),
        ("S", fls(g, g.scalar("SwellStrength", 0.11, "Water"), g.scalar("PhoneSwellStrength", 0.16, "Phone"))),
        ("PA", fls(g, g.node(unreal.MaterialExpressionConstant, -1100, r=700.0), g.scalar("PhoneSwellPeriodA", 800.0, "Phone"))),
        ("PB", fls(g, g.node(unreal.MaterialExpressionConstant, -1100, r=470.0), g.scalar("PhoneSwellPeriodB", 380.0, "Phone"))),
        ("Wd", fls(g, g.node(unreal.MaterialExpressionConstant2Vector, -1100, r=0.0, g=0.0), wind))], x=-600)
    comb = g.node(unreal.MaterialExpressionCustom, -200, description="SwellPlusRings",
                  output_type=unreal.CustomMaterialOutputType.CMOT_FLOAT3,
                  code="return normalize(float3(F.xy + R.xy, 1.0));")
    ins = []
    for n in ("F", "R"):
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", n)
        ins.append(ci)
    comb.set_editor_property("inputs", ins)
    g.link(flow, comb, "F")
    rings = materials_mod.ripple_normal(g, broad=0.0, rings=0.6)
    g.link(rings, comb, "R")
    g.out(comb, "MP_NORMAL")
    # Phone: the rain rings at 0.4 of the desktop's 0.6 (they speckle the mirror at the phone's
    # resolution), over the broader phone swell.
    comb_ph = materials_mod.custom(g, "PhoneSwellPlusRings", "return normalize(float3(F.xy + R.xy * Kr, 1.0));", "CMOT_FLOAT3", [
        ("F", flow), ("R", rings), ("Kr", g.scalar("PhoneRingShare", 0.4 / 0.6, "Phone"))], x=-300)

    # ---- surface
    # Godot's water is a grey-green (z6: 78,80,73), never blue: the diffuse part carries an olive
    # body, the sky reflection the silver. Over the shallows (the last ShoreDepthCm) the body
    # turns to muddy olive and the reflection fades, so thin water shows a brown-olive band
    # 1-3 m wide (Godot's near-bank 75,72,60) instead of a paper-cut edge.
    fade = g.mul(shallow, shallow)
    noise = g.node(unreal.MaterialExpressionNoise, -1200, scale=0.02, levels=2, output_min=0.0, output_max=1.0)
    # Noise samples absolute world position when its Position pin is left open.
    line = g.mul(g.sat(g.div(g.sub(shallow, 0.80), 0.12)), g.add(0.35, g.mul(noise, 0.65)))
    body = g.lerp(g.vector("SurfaceColor", (0.052, 0.055, 0.045), "Water"),
                  g.vector("ShallowColor", (0.085, 0.074, 0.050), "Shore"), g.mul(shallow, g.add(0.75, g.mul(noise, 0.25))))
    # Under a uniform overcast sky a tilted normal reflects the same grey, so the flowing swell
    # alone left open water flat and frozen (z12 MP4: 0.07 grey levels of change in 4 s). The
    # same advected swell also tints the turbid body +-FlowTone, so the water visibly runs.
    tone = materials_mod.custom(g, "FlowTone", "return 1.0 + K * (F.x * 0.6 + F.y * 0.8);", "CMOT_FLOAT1",
                                [("F", flow), ("K", g.scalar("FlowTone", 1.6, "Water"))], x=-300)
    body0 = body
    body = g.mul(body, tone)
    base = g.lerp(body, g.vector("ShoreLineColor", (0.12, 0.11, 0.09), "Shore"), g.mul(line, g.scalar("ShoreLine", 0.15, "Shore")))
    # Phone: the advected swell tint is the speckle (critic s53: water high-pass 1.3-1.6x the
    # desktop's, blotches 0.5-1 m, half static, half moving). A banded probe (s54p) put it on
    # FlowTone: off, the high-pass fell 15-25% to the desktop's (village 2.5 -> 1.9, west 2.3 ->
    # 1.7); absorption x4 changed nothing. Without Lumen's reflections over it the tint reads
    # stronger than on the desktop, so the phone keeps 0.3 of it: the water still runs.
    base0 = g.lerp(body0, g.vector("ShoreLineColor", (0.12, 0.11, 0.09), "Shore"), g.mul(line, g.scalar("ShoreLine", 0.15, "Shore")))
    # Owner (s54): "a light rim along the bank edge". The material painted it: the shallows over
    # the last 110 cm turned to a muddy colour brighter than the body, the wet shore line brighter
    # still, and the baked bank darkening faded out right at the waterline (river plan, s56). The
    # phone body: shallows over the last 45 cm only, a shallow colour no lighter than the body, no
    # shore line, half the FlowTone of s54 (the swell now shows in the mirror instead).
    shallow_ph = g.sub(1.0, g.sat(g.div(g.sub(sd, pd), g.scalar("PhoneShoreDepthCm", 45.0, "Phone"))))
    body_ph = g.lerp(g.vector("SurfaceColor", (0.052, 0.055, 0.045), "Water"),
                     g.vector("PhoneShallowColor", (0.052, 0.049, 0.036), "Phone"), shallow_ph)
    base_ph = g.mul(body_ph, g.lerp(1.0, tone, g.scalar("PhoneFlowToneShare", 0.15, "Phone")))
    rough = g.lerp(g.lerp(g.scalar("Roughness", 0.09, "Water"), 0.3, fade), g.scalar("ShoreRoughness", 0.35, "Shore"), line)
    spec = g.lerp(g.scalar("Specular", 0.2, "Water"), g.scalar("ShoreSpecular", 0.04, "Shore"), fade)

    # ---- phone (ES3_1) only; the desktop branch above is untouched
    # Mobile single-layer water gets neither the height fog nor the local fog volumes of the haze
    # ring: past the board edge the river drew as tan slabs over the haze (critic s20). The props'
    # edge haze (materials.EDGE_FOG_HLSL) is applied here: the surface fades to the haze grey.
    # The sun glint on this overcast board read as a hard sparkle patch (village p95 167 vs 90):
    # rougher and dimmer specular. The baked water shade (T_PhoneRiverDepth G, phone_ground_ao.py:
    # bridges, banks, crowns) darkens the body as on the old phone ribbon.
    import river_common as _rc
    bx0, by0, bx1, by1 = _rc.BOARD_EXTENT_CM
    phone = materials_mod.custom(g, "PhoneWaterFog", (
        "float2 o = max(float2(%.1f, %.1f) - WP.xy, WP.xy - float2(%.1f, %.1f));\n"
        "float D = length(max(o, 0.0));\n"
        "float R = length(WP - C);\n"
        # The ground past the edge is under the real height fog, which closes in sooner than
        # the props' ramp: at the props' ramp the far river stayed 0.7-0.9 of the fog (s41);
        # x1.6 lit up the near reach (s44).
        "float fog = saturate((" + materials_mod.EDGE_FOG_HLSL + ") * 1.3) * FogMax;\n"
        "float2 uv = float2((WP.y + 10000.0) / 40000.0, (30000.0 - WP.x) / 40000.0);\n"
        "float3 t = Texture2DSample(Dt, DtSampler, saturate(uv)).rgb;\n"
        "return float3(fog, lerp(1.0, t.g, K), t.b);") % (bx0, by0, bx1, by1), "CMOT_FLOAT3", [
        ("WP", g.node(unreal.MaterialExpressionWorldPosition, -1800)),
        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, -1800)),
        ("Dt", materials_mod.tex_object(g, "PhoneRiverDepth", "/Game/Phone/T_PhoneRiverDepth")),
        ("FogMax", g.scalar("PhoneFogMax", 0.97, "Phone")),
        # Critic s54: broad tonal mottling in the near water 2.4x the desktop's: 0.5 -> 0.2.
        ("K", g.scalar("PhoneWaterShade", 0.2, "Phone"))], x=-600)
    fog = g.mask(phone, r=True)
    keep = g.sub(1.0, fog)
    shade = g.mask(phone, g=True)

    def switch(desktop, mobile, prop):
        sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -100)
        g.link(desktop, sw, "Default")
        g.link(mobile, sw, "ES3_1")
        g.out(sw, prop)

    # The emissive haze does not show on the phone's single-layer water, and clear water showed
    # black past the board (s40: nothing under it), so the fog colour rides on the base colour: the
    # albedo the overcast light turns into the haze grey (the phone ground maps albedo to ~2.3x the
    # exposure-compensated emissive). s39 at 1/2.3 read 0.65-0.85 of the fog, darkest where the
    # swell tilts the normal away from the light: under the fog the normal goes flat. A magenta
    # probe (s43) showed the water's base colour does drive the far river, lit darker than the
    # ground's albedo and under only part of the height fog: s42 at 1.3/2.3 read 0.7 of the fog in
    # display terms and 2.6/2.3 (s44) 1.1-1.2 of it, so 1.95/2.3 between them (s45: within 2 L).
    # s51 still drew the far west reach 3-4 L under the fog round it (critic s51, D4): 2.05/2.3.
    # PHONE_WATER_PROBE=1 paints that fogged base magenta, to see which pixels it covers.
    fog_alb = g.mul(g.const3((0.105, 0.135, 0.150) if os.environ.get("PHONE_WATER_PROBE") != "1" else (1.0, 0.0, 1.0)),
                    g.scalar("PhoneFogAlbedo", 2.05 / 2.3, "Phone"))
    diag = None
    if os.environ.get("PHONE_DIAG") == "1":
        # Diagnostic only: 3 m bands across the view, cycling 0 as built, 1 as built, 2 without
        # specular, 3 with a flat normal.
        diag = materials_mod.custom(g, "DiagBand", "float b = floor(frac((WP.x + WP.y) / 1200.0) * 4.0);\n"
                                    "return float3(1.0, b == 2.0 ? 0.0 : 1.0, b == 3.0 ? 1.0 : 0.0);",
                                    "CMOT_FLOAT3", [("WP", g.node(unreal.MaterialExpressionWorldPosition, -1800))], x=-600)
    # Grazing view (the upstream reaches of the village and west views): roughness 0.28 lit them
    # up with the sky, L116 against the desktop's 82, in pale hammered dimples (critic s48). 0 where
    # the view is steeper than ~38 deg above the water (the near river), 1 below ~27 deg.
    graze = materials_mod.custom(g, "PhoneGraze", "return saturate((G0 - V.z) / 0.17);", "CMOT_FLOAT1", [
        ("V", g.node(unreal.MaterialExpressionCameraVectorWS, -800)),
        ("G0", g.scalar("PhoneGrazeStart", 0.62, "Phone"))], x=-600)
    # Sun glint: the village reach below the truss read L125 against the desktop's 82 (critic s48),
    # in pale hammered dimples. A banded A/B on the phone (s51 diagnostic) put 44 of that on the
    # specular and almost nothing on the normal or the sky sheen: there the view reflects within
    # ~10 deg of the phone sun (phone_map.PHONE_SUN pitch -42, yaw 15), and the broad lobe at
    # roughness 0.28 catches every ripple. 0 where the reflected view is 30+ deg off the sun (the
    # centre river at z6, ~35 deg), 1 within ~18 deg.
    sp, sy = math.radians(42.0), math.radians(15.0)
    sun = (-math.cos(sp) * math.cos(sy), -math.cos(sp) * math.sin(sy), math.sin(sp))
    glint = materials_mod.custom(g, "PhoneSunGlint",
                                 "float3 R = normalize(float3(-V.x, -V.y, V.z));\n"
                                 "return saturate((dot(R, S) - C0) / 0.08);", "CMOT_FLOAT1", [
        ("V", g.node(unreal.MaterialExpressionCameraVectorWS, -800)),
        ("S", g.const3(sun)),
        ("C0", g.scalar("PhoneGlintStart", 0.87, "Phone"))], x=-600)
    # The flatten serves the specular only (the sun glint); 0.5 also flattened the waves away
    # (river plan, s56): 0.2.
    flat = g.add(fog, g.mul(g.mul(g.add(graze, glint), keep), g.scalar("PhoneGrazeFlatten", 0.2, "Phone")))
    if diag is not None:
        flat = g.sat(g.add(flat, g.mask(diag, b=True)))
    switch(comb, g.lerp(comb_ph, g.const3((0.0, 0.0, 1.0)), flat), "MP_NORMAL")
    # The river's mirror (owner s54: "no waves, no reflections"; river plan, s56). Mobile SLW has
    # no SSR and the sky light is a uniform grey cubemap, so a rippled normal reflected the same
    # grey everywhere, and the old thresholded fifth-power fresnel was 0 at a 45 deg view. Here, on
    # the base colour: the unflattened swell and rings give the reflected direction R; R picks a
    # sky gradient (darker zenith, silver horizon), so every ripple that tilts toward the horizon
    # catches the silver; a broad fresnel mixes it over the body; the baked bank mirror
    # (T_PhoneRiverDepth B), sampled where the ripples displace it, puts the dark banks, crowns and
    # bridges into it. Replaces the constant sky sheen, the gated fresnel and the bank tint of s55.
    # Calibrated against the s54 albedo: the steep near river (nv ~0.7) keeps ~0.077, the grazing
    # reaches rise to ~0.10.
    # s56 on the Pixel at 1.3 flat: the near water at z6 hammered (mid band-pass 1.7 against the
    # desktop's 0.75) and the upstream reach still short of it (6.9 against 8.9). Calm looking down,
    # rippled toward the horizon.
    # s56c: the z12 water read near still (frame diff 0.43-0.47 per 0.1 s, under the rain on the
    # land): from the zoom-12 camera up the ripples are a few pixels, so the near water there takes
    # the stronger KnHigh. The near ripple at the zoom-6 camera is 0.35 since the sky ramp runs to
    # R.z 1.0 (s57b: the near z6 water read hammered again, mid 1.29 against the desktop's 0.75).
    rip = materials_mod.custom(g, "PhoneMirrorRipple",
                               "float kn = lerp(Kn, KnH, saturate((C.z - 3600.0) / 5040.0));\n"
                               "float k = lerp(kn, Kf, saturate((0.85 - V.z) / 0.4));\n"
                               "return float3(N.xy * k, N.z);", "CMOT_FLOAT3", [
        ("N", comb_ph), ("V", g.node(unreal.MaterialExpressionCameraVectorWS, -800)),
        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, -800)),
        ("KnH", g.scalar("PhoneMirrorRippleNearHigh", 1.4, "Phone")),
        ("Kn", g.scalar("PhoneMirrorRippleNear", 0.35, "Phone")),
        ("Kf", g.scalar("PhoneMirrorRippleFar", 2.0, "Phone"))], x=-600)
    nw = g.node(unreal.MaterialExpressionTransform, -400,
                transform_source_type=unreal.MaterialVectorCoordTransformSource.TRANSFORMSOURCE_TANGENT,
                transform_type=unreal.MaterialVectorCoordTransform.TRANSFORM_WORLD)
    g.link(g.lerp(rip, g.const3((0.0, 0.0, 1.0)), fog), nw, "")
    # The sky gradient runs to R.z 1.0 (was 0.85): from the zoom-12 camera the water's reflected
    # rays sit around R.z 0.75-0.9, where the old ramp had flattened out, so its ripples moved
    # almost no luma (s56c/s57: z12 water 0.46-0.48 per 0.1 s whatever the ripple strength).
    # s59 (owner: try live reflections): the scene's PlanarReflection (phone_map.phone_live_mirror,
    # props only, low screen percentage), read straight from the mobile base pass's uniforms - the
    # engine binds the global planar reflection there for every material - with the engine's own
    # projection (PlanarReflectionShared.ush) through the ripple normal. A = 2 + coverage when the
    # scene has the reflection, 0 without it (the baked mirror alone then, as in s57c).
    live = materials_mod.custom(g, "PhoneLiveMirror", (
        "float4 o = 0;\n"
        "#if IS_MOBILE_BASE_PASS && PIXELSHADER\n"
        "if (abs(dot(MobileBasePass.PlanarReflection.ReflectionPlane.xyz, 1)) > 0.0001)\n"
        "{\n"
        "  float3 TWP = GetTranslatedWorldPosition(Parameters);\n"
        "  float3 C2P = GetCameraVectorFromTranslatedWorldPosition(ResolvedView, TWP);\n"
        "  float3 MCV = reflect(C2P, -MobileBasePass.PlanarReflection.ReflectionPlane.xyz);\n"
        "  half3 MN = mul(normalize(N), MobileBasePass.PlanarReflection.InverseTransposeMirrorMatrix).xyz;\n"
        "  half3 MR = reflect(MCV, MN);\n"
        "  float3 SP = TWP + MR * MobileBasePass.PlanarReflection.PlanarReflectionParameters.z;\n"
        "  float3 VP = mul(float4(SP, 1), ResolvedView.TranslatedWorldToView).xyz;\n"
        "  float4 CP = mul(float4(VP, 1), MobileBasePass.PlanarReflection.ProjectionWithExtraFOV[0]);\n"
        "  float2 B = MobileBasePass.PlanarReflection.PlanarReflectionScreenBound;\n"
        "  float2 NDC = clamp(CP.xy / CP.w, -B, B);\n"
        "  float4 SB = MobileBasePass.PlanarReflection.PlanarReflectionScreenScaleBias[0];\n"
        "  float4 t = Texture2DSampleLevel(MobileBasePass.PlanarReflection.PlanarReflectionTexture,\n"
        "      MobileBasePass.PlanarReflection.PlanarReflectionSampler, NDC * SB.xy + SB.zw, 0);\n"
        "  float cov = saturate(t.a) * saturate(max(t.r, max(t.g, t.b)) * K);\n"
        "  float s = S;\n"
        "  if (Cal > 0.5) s *= exp2(2.0 * floor(saturate(Parameters.SvPosition.x * ResolvedView.ViewSizeAndInvSize.z) * 4.0) - 2.0);\n"
        "  o = float4(t.rgb * s, 2.0 + cov);\n"
        "}\n"
        "#endif\n"
        "return o;"), "CMOT_FLOAT4", [
        ("N", nw),
        ("K", g.scalar("PhoneLiveMirrorMaskGain", 200.0, "Phone")),
        # The planar target holds lit scene luminance, not albedo: x1.5 blew the s59b reflections
        # to white. Scaled into base colour units: s59c calibration bands at z6 put the mirrored truss
        # bridge at 66 (x0.001) against the desktop's 80, the trees grey at x0.004, white at x0.016.
        ("S", g.scalar("PhoneLiveMirrorScale", 0.0018, "Phone")),
        # Calibration only: four bands across the screen at S x 1/4, 1, 4, 16.
        ("Cal", g.scalar("PhoneLiveMirrorCalib", float(os.environ.get("PHONE_LIVE_MIRROR_CALIB", "0")), "Phone"))], x=-600)
    mirror = materials_mod.custom(g, "PhoneRiverSky", (
        "float3 n = normalize(N);\n"
        "float nv = saturate(dot(n, V));\n"
        "float f = 1.0 - nv;\n"
        "float w = saturate(F0 + F1 * f * f);\n"
        "float3 R = reflect(-V, n);\n"
        "float hz = 1.0 - smoothstep(0.10, 1.0, saturate(R.z));\n"
        "float3 sky = lerp(Zen, Sil, hz) * Gain;\n"
        "float2 sl = clamp(n.xy / max(n.z, 0.5) * D, -Dm, Dm);\n"
        "float2 uv = float2((WP.y + sl.y + 10000.0) / 40000.0, (30000.0 - WP.x - sl.x) / 40000.0);\n"
        "float4 mr = Texture2DSample(Mt, MtSampler, saturate(uv));\n"
        "float lp = step(1.5, L.a);\n"
        "float la = (L.a - 2.0 * lp) * Lw;\n"
        "mr.a *= lerp(1.0, Bk, lp);\n"
        "float3 env = lerp(lerp(sky, mr.rgb * Mk, mr.a), L.rgb, la);\n"
        "w = max(w, Mw * max(mr.a, la));\n"
        "return lerp(Body, env, w);"), "CMOT_FLOAT3", [
        ("N", nw), ("V", g.node(unreal.MaterialExpressionCameraVectorWS, -800)),
        ("L", live),
        ("Lw", g.scalar("PhoneLiveMirrorWeight", 1.0, "Phone")),
        # The baked near-bank mirror under the live one: kept at this share when live is on.
        ("Bk", g.scalar("PhoneLiveBakeKeep", 0.0, "Phone")),
        ("WP", g.node(unreal.MaterialExpressionWorldPosition, -1800)),
        # s57: the baked colour mirror (phone_ground_ao.mirror_colour), in place of the depth map's
        # B mask and one dark bank colour: reeds, crowns, banks and bridges in their own colours.
        ("Mt", materials_mod.tex_object(g, "PhoneRiverReflection", "/Game/Phone/T_PhoneRiverReflection")),
        ("Body", base_ph),
        ("Zen", g.vector("PhoneSkyZenith", (0.078, 0.084, 0.076), "Phone")),
        ("Sil", g.vector("PhoneSkyHorizon", (0.124, 0.130, 0.118), "Phone")),   # the desktop water's hue (s56b read blue-grey). s57 x0.88 was undone: masked, the far reach is already darker than the desktop's (z6 rows 120-240: 100 against 104; the 92-vs-79 box held the truss bridge), and it cut the sky gradient the ripples show through
        ("Gain", g.scalar("PhoneSkyGain", 1.5, "Phone")),
        ("F0", g.scalar("PhoneMirrorBase", 0.30, "Phone")),
        ("F1", g.scalar("PhoneMirrorFresnel", 0.20, "Phone")),
        ("D", g.scalar("PhoneMirrorDistortCm", 180.0, "Phone")),
        ("Dm", g.scalar("PhoneMirrorDistortMaxCm", 40.0, "Phone")),
        # Reflected albedo x0.6 (the bake is already dark, sRGB ~50): under the overcast the sky is far brighter than anything it
        # lights, so the mirrored reeds and crowns read darker than the open water, as on the desktop.
        ("Mk", g.scalar("PhoneMirrorAlbedo", 0.6, "Phone")),
        ("Mw", g.scalar("PhoneMirrorWeight", 0.45, "Phone"))], x=-300)
    # Critic s53: the near river at z12-z20 read +6..+10 over the desktop and neutral-cool (91, 95,
    # 90 against 83, 85, 79), while z6 matched. Outside the glint cone the specular still mirrors
    # the cool sky at full strength (s51 A/B: steep water outside the cone +8..+11), so from the
    # zoom-12 camera up it is cut (hcam: 0 at the zoom-6 camera, 1 from zoom 12), and the body
    # takes a slight warm cast.
    hcam = materials_mod.custom(g, "PhoneHighCam", "return saturate((C.z - Z0) / (Z1 - Z0));", "CMOT_FLOAT1", [
        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, -800)),
        ("Z0", g.scalar("PhoneHighCamZ0", 3600.0, "Phone")), ("Z1", g.scalar("PhoneHighCamZ1", 8640.0, "Phone"))], x=-600)
    warm = g.vector("PhoneWarmTint", (1.04, 1.0, 0.98), "Phone")   # -0.04 B overshot to olive (critic s54)
    switch(base, g.lerp(g.mul(g.mul(mirror, shade), warm), fog_alb, fog), "MP_BASE_COLOR")
    rmax = g.node(unreal.MaterialExpressionMax, -200)
    g.link(rough, rmax, "A")
    # 0.4 killed the sun glitter of s20 but also every glint of the sky in the ripples (critic
    # s47: a flat milky sheet); the overcast sun is weak now, so a little lower, up to 0.42 grazing.
    g.link(g.lerp(g.scalar("PhoneMinRoughness", 0.25, "Phone"), g.scalar("PhoneGrazeRoughness", 0.30, "Phone"), graze), rmax, "B")
    switch(rough, rmax, "MP_ROUGHNESS")
    switch(spec, g.mul(g.mul(g.mul(g.mul(spec, g.scalar("PhoneSpecular", 0.9, "Phone")), keep),
                             g.lerp(1.0, g.scalar("PhoneHighCamSpecular", 0.35, "Phone"), g.mul(hcam, g.sub(1.0, glint)))),
                       g.mul(g.mul(g.lerp(1.0, g.scalar("PhoneGrazeSpecular", 0.55, "Phone"), graze),
                                   g.lerp(1.0, g.scalar("PhoneGlintSpecular", 0.05, "Phone"), glint)),
                             g.mask(diag, g=True) if diag is not None else 1.0)), "MP_SPECULAR")

    # ---- volume: grey-green turbid water, browner (muddy) over the shallows
    so = g.node(unreal.MaterialExpressionSingleLayerWaterMaterialOutput, 0)
    scat = g.lerp(g.vector("Scattering", (0.20, 0.22, 0.16), "Water"),
                  g.vector("ShallowScattering", (0.13, 0.11, 0.07), "Shore"), g.mul(shallow, shallow))
    # Phone: under the fog the water volume goes black and opaque (it scattered its own dark green
    # and let the unfogged riverbed through, critic s22), leaving the fogged base colour alone.
    # Clear water instead (s40) showed the void under the far river: black.
    absorb = g.vector("Absorption", (0.30, 0.32, 0.46), "Water")
    ssw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -100, 400)
    g.link(scat, ssw, "Default")
    g.link(g.mul(scat, keep), ssw, "ES3_1")
    g.link(ssw, so, "ScatteringCoefficients")
    asw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -100, 500)
    g.link(absorb, asw, "Default")
    g.link(g.lerp(absorb, g.const3((20.0, 20.0, 20.0)), fog), asw, "ES3_1")
    g.link(asw, so, "AbsorptionCoefficients")
    g.link(g.scalar("PhaseG", 0.2, "Water"), so, "PhaseG")
    materials_mod.compile_or_raise(mat)
    return mat


def ensure(Graph, materials_mod, log, force=False):
    path = rc.CONTENT_MATERIALS + "/" + NAME
    if not force and uu.eal().does_asset_exist(path):
        return unreal.load_asset(path)
    return build(Graph, materials_mod, log)


if __name__ == "__main__":
    # Standalone rebuild: python3 Tools/ue/run_in_editor.py river_water.py
    import materials
    log = uu.make_log("river_water")
    materials.log = log
    mat = build(materials.Graph, materials, log)
    for a in uu.actor_sub().get_all_level_actors():
        if isinstance(a, unreal.WaterBodyRiver):
            a.get_water_body_component().set_water_material(mat)
            log.info("water material set on %s" % a.get_actor_label())
