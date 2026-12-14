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
// WP world XY cm, T s, V river velocity (cm/s, WaterInfo), K share of it the swell moves at.
const float P = 6.0;
float ph0 = frac(T / P);
float ph1 = frac(T / P + 0.5);
float w1 = abs(2.0 * ph0 - 1.0);          // layer 0 resets at ph0 = 0 where its weight is 0
float2 v = V * K;
float2 o0 = v * ph0 * P, o1 = v * ph1 * P + float2(173.0, 91.0);
float2 a0 = Texture2DSample(NA, NASampler, (WP - o0) / 700.0).xy * 2.0 - 1.0;
float2 a1 = Texture2DSample(NA, NASampler, (WP - o1) / 700.0).xy * 2.0 - 1.0;
float2 b0 = Texture2DSample(NB, NBSampler, (WP - o0 * 1.15) / 470.0 + 0.37).xy * 2.0 - 1.0;
float2 b1 = Texture2DSample(NB, NBSampler, (WP - o1 * 1.15) / 470.0 + 0.37).xy * 2.0 - 1.0;
float2 n = lerp(a0 + b0, a1 + b1, w1) * S;
return float3(n, 1.0);
"""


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
    flow = materials_mod.custom(g, "FlowSwell", FLOW_HLSL, "CMOT_FLOAT3", [
        ("WP", wp_xy(g)), ("T", g.node(unreal.MaterialExpressionTime, -1800)),
        ("V", (wbd, "Velocity")),
        ("NA", materials_mod.tex_object(g, "SwellA", "/Game/FX/Textures/T_water_normal_a")),
        ("NB", materials_mod.tex_object(g, "SwellB", "/Game/FX/Textures/T_water_normal_b")),
        ("K", g.scalar("FlowScale", 0.35, "Water")), ("S", g.scalar("SwellStrength", 0.11, "Water"))], x=-600)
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
    g.link(materials_mod.ripple_normal(g, broad=0.0, rings=0.6), comb, "R")
    g.out(comb, "MP_NORMAL")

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
    base_ph = g.lerp(base0, base, g.scalar("PhoneFlowToneShare", 0.3, "Phone"))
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
        "return float3(fog, lerp(1.0, t.g, K) * lerp(1.0, Rf, t.b), t.b);") % (bx0, by0, bx1, by1), "CMOT_FLOAT3", [
        ("WP", g.node(unreal.MaterialExpressionWorldPosition, -1800)),
        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, -1800)),
        ("Dt", materials_mod.tex_object(g, "PhoneRiverDepth", "/Game/Phone/T_PhoneRiverDepth")),
        ("FogMax", g.scalar("PhoneFogMax", 0.97, "Phone")),
        # Halved with the bank mirror below (critic s54: broad tonal mottling in the near water
        # 2.4x the desktop's): 0.5 -> 0.25, and the mirror's darkening 0.65 -> 0.33.
        ("K", g.scalar("PhoneWaterShade", 0.25, "Phone")),
        # Baked bank mirror (T_PhoneRiverDepth B, phone_ground_ao.bank_reflection): no SSR on mobile.
        ("Rf", g.scalar("PhoneBankReflection", 0.67, "Phone"))], x=-600)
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
    # The near water read 17 L under the desktop at z6 (critic s45: 72 against 89): the desktop's
    # sky reflection, which mobile SLW lacks, comes back as a sky-grey share of the albedo, under
    # the same baked shade and bank mirror as the body.
    # Warmed toward olive (critic s47: +4 R, -4 B; the body read a milky blue-grey sheet).
    sheen = g.mul(g.const3((0.118, 0.135, 0.132)), g.scalar("PhoneSkySheen", 0.2, "Phone"))
    diag = None
    if os.environ.get("PHONE_DIAG") == "1":
        # Diagnostic only: 3 m bands across the view, cycling 0 as built, 1 without the sky
        # sheen, 2 without specular, 3 with a flat normal.
        diag = materials_mod.custom(g, "DiagBand", "float b = floor(frac((WP.x + WP.y) / 1200.0) * 4.0);\n"
                                    "return float3(b == 1.0 ? 0.0 : 1.0, b == 2.0 ? 0.0 : 1.0, b == 3.0 ? 1.0 : 0.0);",
                                    "CMOT_FLOAT3", [("WP", g.node(unreal.MaterialExpressionWorldPosition, -1800))], x=-600)
        sheen = g.mul(sheen, g.mask(diag, r=True))
    # The bank mirror only darkened the water (critic s48: add the bank's colour): an olive-brown
    # share, as the blurred reflection of the withered bank would give.
    bank = g.mul(g.vector("PhoneBankTint", (0.015, 0.0135, 0.008), "Phone"), g.mask(phone, b=True))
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
    flat = g.add(fog, g.mul(g.mul(g.add(graze, glint), keep), g.scalar("PhoneGrazeFlatten", 0.5, "Phone")))
    if diag is not None:
        flat = g.sat(g.add(flat, g.mask(diag, b=True)))
    switch(comb, g.lerp(comb, g.const3((0.0, 0.0, 1.0)), flat), "MP_NORMAL")
    # Sky reflection at grazing view (critic s51: the z6 village pond 87 against the desktop's 107,
    # the z12 upstream reach 82 against 102, matte with no silver sheen; the steep near river
    # within 2-5). The glint cut above takes the sky out of the specular along with the sun, and
    # mobile SLW has neither emissive nor SSR, so the sky comes back here, on the base colour, with
    # a Schlick fresnel on the rippled (flattened) normal: nothing where the view is steeper than
    # ~45 deg above the water, rising toward the horizon. Full inside the glint cone, 0.3 outside it,
    # where the specular still mirrors the sky. The baked bank mirror (t.b) keeps it dark under
    # the banks, and the baked shade and the edge fog take it like the body. At 1.4 (s52b) the
    # pond read 119 against 107 and the upstream reach 116 against 102: 0.8 from the linear excess.
    # Critic s52: at z6 the far water read +6..+14 over the desktop (bands 0-240: 107 against
    # 93-102) while z12 matched, so the term eases with the camera height: x0.55 at the zoom-6
    # camera (z 36 m), full from the zoom-12 one (86 m) up.
    nw = g.node(unreal.MaterialExpressionTransform, -400,
                transform_source_type=unreal.MaterialVectorCoordTransformSource.TRANSFORMSOURCE_TANGENT,
                transform_type=unreal.MaterialVectorCoordTransform.TRANSFORM_WORLD)
    # Critic s54: the upstream reach at z6 read as a smooth matte sheet (mid band-pass 6 against
    # the desktop's 10-18) where the desktop shows broad wind ripples in the sky sheen. The
    # grazing flatten above is for the specular glint; the fresnel sky term takes the unflattened
    # swell and rings, slopes x1.8, so the sheen breaks up with the ripples. At steep views the
    # fresnel is 0 (B), so the near water keeps its look.
    rip = materials_mod.custom(g, "PhoneFresnelRipple", "return float3(N.xy * K, N.z);", "CMOT_FLOAT3", [
        ("N", comb), ("K", g.scalar("PhoneFresnelRipple", 1.8, "Phone"))], x=-600)
    g.link(g.lerp(rip, g.const3((0.0, 0.0, 1.0)), fog), nw, "")
    fres = materials_mod.custom(g, "PhoneSkyFresnel",
                                "float nv = saturate(dot(normalize(N), V));\n"
                                "float h = lerp(Lo, 1.0, saturate((C.z - Z0) / (Z1 - Z0)));\n"
                                "return max(pow(1.0 - nv, 5.0) - B, 0.0) * lerp(Wo, 1.0, G) * (1.0 - Tb) * h;", "CMOT_FLOAT1", [
        ("N", nw), ("V", g.node(unreal.MaterialExpressionCameraVectorWS, -800)),
        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, -800)),
        ("Lo", g.scalar("PhoneFresnelLowCam", 0.55, "Phone")),
        ("Z0", g.scalar("PhoneFresnelLowCamZ", 3600.0, "Phone")),
        ("Z1", g.scalar("PhoneFresnelHighCamZ", 8640.0, "Phone")),
        ("B", g.scalar("PhoneFresnelBase", 0.3 ** 5, "Phone")), ("G", glint),
        ("Wo", g.scalar("PhoneFresnelOutsideGlint", 0.3, "Phone")), ("Tb", g.mask(phone, b=True))], x=-600)
    refl = g.mul(g.mul(g.const3((0.118 / 0.135, 1.0, 0.132 / 0.135)), g.scalar("PhoneSkyReflection", 0.8, "Phone")), fres)
    # Critic s53: the near river at z12-z20 read +6..+10 over the desktop and neutral-cool (91, 95,
    # 90 against 83, 85, 79), while z6 matched. Outside the glint cone the specular still mirrors
    # the cool sky at full strength (s51 A/B: steep water outside the cone +8..+11), so from the
    # zoom-12 camera up it is cut (hcam: 0 at the zoom-6 camera, 1 from zoom 12; at 0.35 the
    # bottom bands still read +2..+5, s54p), and the body takes a slight warm cast (+3 R, -3 B
    # at L~90).
    hcam = materials_mod.custom(g, "PhoneHighCam", "return saturate((C.z - Z0) / (Z1 - Z0));", "CMOT_FLOAT1", [
        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, -800)),
        ("Z0", g.scalar("PhoneHighCamZ0", 3600.0, "Phone")), ("Z1", g.scalar("PhoneHighCamZ1", 8640.0, "Phone"))], x=-600)
    warm = g.vector("PhoneWarmTint", (1.04, 1.0, 0.98), "Phone")   # -0.04 B overshot to olive (critic s54)
    switch(base, g.lerp(g.mul(g.add(g.mul(g.add(g.add(base_ph, sheen), refl), shade), bank), warm),
                        fog_alb, fog), "MP_BASE_COLOR")
    rmax = g.node(unreal.MaterialExpressionMax, -200)
    g.link(rough, rmax, "A")
    # 0.4 killed the sun glitter of s20 but also every glint of the sky in the ripples (critic
    # s47: a flat milky sheet); the overcast sun is weak now, so a little lower, up to 0.42 grazing.
    g.link(g.lerp(g.scalar("PhoneMinRoughness", 0.28, "Phone"), g.scalar("PhoneGrazeRoughness", 0.42, "Phone"), graze), rmax, "B")
    switch(rough, rmax, "MP_ROUGHNESS")
    switch(spec, g.mul(g.mul(g.mul(g.mul(spec, g.scalar("PhoneSpecular", 0.9, "Phone")), keep),
                             g.lerp(1.0, g.scalar("PhoneHighCamSpecular", 0.2, "Phone"), g.mul(hcam, g.sub(1.0, glint)))),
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
