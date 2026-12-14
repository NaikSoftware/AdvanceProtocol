"""Prop detail materials: weathering and surface breakup for houses, sheds, ruins, bridges, poles,
fences, hay and the wreck, so they stop reading as smooth painted plastic.

Run inside the open editor (it changes the loaded level and saves it):
    python3 Tools/ue/run_in_editor.py prop_detail.py                       # build + apply
    python3 Tools/ue/run_in_editor.py prop_detail.py RIVER_PD_MODE=dry     # log slot -> class only
    python3 Tools/ue/run_in_editor.py prop_detail.py RIVER_PD_MODE=build   # masters + instances, no assignment
    python3 Tools/ue/run_in_editor.py prop_detail.py RIVER_PD_MODE=revert  # put the old materials back
Optional: RIVER_PD_KINDS=house,shed (only these actor kinds), RIVER_PD_SAVE=0 (do not save the level).
build_level.py respawns every prop with its MIW_* wet copies, so run this again after a rebuild.

What was there: build_level.wet_overrides() gives every prop slot a child of its Interchange glTF
instance with BaseColorFactor x0.75 and RoughnessFactor x0.5 (floor 0.25). The house atlases bake
roughness ~0.9 (p5 0.5, median 0.9), so the wet copy turned every wall, roof, plinth and window
frame into one even ~0.45 satin film at UE's default specular, with no breakup at any scale: that
is the plastic look. Normal maps are baked (mean tilt 4-9 deg) and AO is already in the albedo
(the ORM red channel is a constant 1), so there is no curvature or AO mask to drive edge wear.

What this builds (all new assets; the Interchange materials, the MIW_* copies, M_PropWet and
M_Unit are not modified):
  /Game/Materials/M_PropDetail          opaque, two-sided (every building GLB is doubleSided)
  /Game/Materials/M_PropDetail_Masked   same graph, alpha-tested (the yard fence atlas, glTF MASK 0.5)
  /Game/Materials/PropDetail/MI_PD_*    one instance per (asset, slot), parented to a master
  /Game/Textures/<set>/T_<set>_<role>   the two new CC0 sets (weathered_planks, clay_roof_tiles_02)
  /Game/Materials/PropDetail/Tex/T_PD_* neutral defaults for slots without a texture
  Tools/ue/state/prop_detail_revert.json the original slot materials per actor (for revert)
  Tools/ue/state/prop_detail_report.json what was applied

Material design (M_PropDetail), per pixel:
  * base: the GLB's own atlas (BaseColorTexture x BaseColorFactor, MetallicRoughness G x
    RoughnessFactor, NormalTexture x NormalScale) - the baked look stays the foundation;
  * surface frame from the vertex normal: u runs horizontally along the face, v down the steepest
    slope, both in world cm, so brick courses stay level, boards and sheet ribs run vertically on
    walls and down the slope on roofs, on any building yaw, with no UV seams of the atlas;
  * two detail sets per instance (wall set, roof set; see prop_detail_table.py): up-facing pixels
    (normal Z > 0.4..0.65) above RoofMinCm take the roof set, everything else the wall set; each
    set adds a detail normal (rotated from the surface frame into tangent space, faded to 35 % past
    60-160 m camera distance), roughness breakup from the set's normalised roughness and albedo
    (zero mean, so the baked roughness level is kept), and a small luminance grain on the albedo;
  * >= 3 m breakup: the 25 m dirt_aerial_03 scan, repeated every MacroScaleM (20 m) in the same
    frame, modulates roughness +-0.07..0.10, albedo +-4 % and wetness, and makes the grime edge
    irregular;
  * grime: a splash band at the base (GrimeHeightCm, x0.75-1.25 by the macro noise), warm darkening
    and wetter; moss only on that band on faces turned to MossDir;
  * rain streaks: 12 cm columns hashed along u, a third of them carry a run that starts at EaveCm
    and fades over 0.5-1.5 m, plus a drip band right under the eave; darker and smoother;
  * up-facing deposit (dust on ruins, ash on the wreck) and macro rust stain (wreck);
  * a per-building tone (+-5 % value, +-2.5 % warm/cool) from a hash of the actor position, so no
    two neighbours share one colour;
  * wetness inline (not MF_WetSurface: its call compiled with preview values, see M_RoadRibbon):
    exposure 1 on up-facing pixels, WallWetExposure (0.5) on walls, more in streaks and the
    splash band, x0.7-1.3 by the >= 3 m noise (wet surfaces dry unevenly); albedo x lerp(1, WetDark,
    1.4 Wetness Porosity exposure); roughness x WetRoughMulUp (0.6) / WetRoughMulWall (0.85), never
    under WetRoughFloor (0.45: below that the River sun, which faces the camera, turns wet roofs into
    white tin) - multiplicative, so the breakup survives the rain; metal porosity ~0, so sheet roofs
    get wet sheen without darkening;
  * pixels whose baked roughness is under 0.3 (glass, polished trim) keep their own albedo,
    roughness and normal;
  * Specular 0.35 on mineral classes, 0.5 on metal; metallic = ORM.B x MetallicFactor.
Edge wear is not built: there is no curvature, AO or vertex-colour mask in these GLBs (see above).

Every Python spelling that was read from the 5.9 headers but never run in an editor is marked
UNVERIFIED; enum lookups go through _enum(), which raises a readable error naming the candidates.
"""

import json
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

sys.modules.pop("prop_detail_table", None)   # run_in_editor.py purges only its own five modules
import river_common as rc        # noqa: E402
import ue_util as uu             # noqa: E402
import materials as M            # noqa: E402
import prop_detail_table as T    # noqa: E402

MEL = unreal.MaterialEditingLibrary
MASTER = "M_PropDetail"
MASTER_MASKED = "M_PropDetail_Masked"
PD_DIR = M.MAT_DIR + "/PropDetail"
PD_TEX_DIR = PD_DIR + "/Tex"
TEX_DIR_LOCAL = os.path.join(_HERE, "prop_detail_tex")
REVERT_PATH = os.path.join(rc.STATE_DIR, "prop_detail_revert.json")
REPORT_PATH = os.path.join(rc.STATE_DIR, "prop_detail_report.json")

# Same import settings as import_assets.TEX_SETTINGS (role: srgb, compression, flip_green).
TEX_SETTINGS = {
    "albedo": (True, "TC_DEFAULT", False),
    "normal_gl": (False, "TC_NORMALMAP", True),
    "normal_dx": (False, "TC_NORMALMAP", False),
    "arm": (False, "TC_MASKS", False),
    "rough": (False, "TC_GRAYSCALE", False),
    "height": (False, "TC_GRAYSCALE", False),
    "ao": (False, "TC_GRAYSCALE", False),
}
# Neutral defaults: (file, asset name, srgb, compression, sampler the master declares).
DEFAULT_TEX = {
    "BaseColorTex": ("pd_white.png", "T_PD_White", True, "TC_DEFAULT", "SAMPLERTYPE_COLOR"),
    "ORMTex": ("pd_orm_default.png", "T_PD_ORM", False, "TC_DEFAULT", "SAMPLERTYPE_LINEAR_COLOR"),
    "NormalTex": ("pd_flat_normal.png", "T_PD_FlatNormal", False, "TC_NORMALMAP", "SAMPLERTYPE_NORMAL"),
}
# Source parameter names: Interchange glTF instances first, then M_Unit (the wreck).
SRC_TEX = {"BaseColorTex": ("BaseColorTexture", "BaseColorTex"),
           "ORMTex": ("MetallicRoughnessTexture", "ORMTex"),
           "NormalTex": ("NormalTexture", "NormalTex")}

log = None


# --------------------------------------------------------------------------- small helpers

def _enum(cls_name, *names):
    cls = getattr(unreal, cls_name, None)
    if cls is None:
        raise RuntimeError("unreal.%s missing" % cls_name)
    for n in names:
        if hasattr(cls, n):
            return getattr(cls, n)
    raise RuntimeError("unreal.%s has none of %s" % (cls_name, names))


def _custom(g, desc, code, otype, inputs, x=-200):
    """Custom HLSL node; inputs: list of (pin name, expression | float)."""
    e = g.node(unreal.MaterialExpressionCustom, x, code=code, description=desc,
               output_type=_enum("CustomMaterialOutputType", otype))
    ins = []
    for name, _ in inputs:
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", name)
        ins.append(ci)
    e.set_editor_property("inputs", ins)
    for name, src in inputs:
        if isinstance(src, (int, float)):
            src = g.const(src)
        g.link(src, e, name)
    return e


def _load_state(path):
    if os.path.isfile(path):
        with open(path) as f:
            return json.load(f)
    return {}


def _save_state(path, data):
    with open(path, "w") as f:
        json.dump(data, f, indent=1, sort_keys=True)


# --------------------------------------------------------------------------- textures

def _import_texture(src, folder, asset_name, srgb, comp, flip):
    path = folder + "/" + asset_name
    if not uu.eal().does_asset_exist(path):
        task = unreal.AssetImportTask()
        task.set_editor_property("filename", src)
        task.set_editor_property("destination_path", folder)
        task.set_editor_property("destination_name", asset_name)
        task.set_editor_property("replace_existing", True)
        task.set_editor_property("automated", True)
        task.set_editor_property("save", False)
        uu.asset_tools().import_asset_tasks([task])
        if not uu.eal().does_asset_exist(path):
            raise RuntimeError("texture import failed: %s -> %s" % (src, path))
        log.info("imported %s" % path)
    tex = unreal.load_asset(path)
    uu.set_props(tex, {"srgb": srgb,
                       "compression_settings": getattr(unreal.TextureCompressionSettings, comp),
                       "flip_green_channel": flip,
                       "virtual_texture_streaming": False}, log, asset_name)
    uu.save(path)
    return path


def import_detail_sets(tmap):
    """The CC0 sets of prop_detail_table.DETAIL_IMPORTS -> texture_map-style records."""
    out = {}
    for name, rec in T.DETAIL_IMPORTS.items():
        if name in tmap:
            continue
        d = os.path.join(rc.SOURCE_ASSETS_DIR, rec["dir"])
        if not os.path.isdir(d):
            raise RuntimeError("%s missing: download it (see Tools/ue/detail_sources.json)" % d)
        roles = {}
        for f in sorted(os.listdir(d)):
            role = rc.classify_texture_file(f)
            if role is None or role in roles:
                continue
            srgb, comp, flip = TEX_SETTINGS[role]
            roles[role] = _import_texture(os.path.join(d, f), "%s/%s" % (rc.CONTENT_TEXTURES, name),
                                          rc.texture_asset_name(name, role), srgb, comp, flip)
        if "normal_gl" in roles:
            roles["normal"] = roles["normal_gl"]
        elif "normal_dx" in roles:
            roles["normal"] = roles["normal_dx"]
        for need in ("albedo", "normal", "arm"):
            if need not in roles:
                raise RuntimeError("%s: no %s map in %s" % (name, need, d))
        out[name] = {"roles": roles, "tile_m": rec["real_world_size_m"]}
    return out


def import_defaults():
    paths = {}
    for param, (fname, aname, srgb, comp, _) in DEFAULT_TEX.items():
        paths[param] = _import_texture(os.path.join(TEX_DIR_LOCAL, fname), PD_TEX_DIR, aname, srgb, comp, False)
    return paths


def _sampler_of(tex):
    """The sampler type UE derives for a texture (MaterialExpressionUtils::GetSamplerTypeForTexture)."""
    comp = str(uu.get_prop(tex, "compression_settings", ""))
    srgb = bool(uu.get_prop(tex, "srgb", True))
    if "NORMALMAP" in comp.upper():
        return "SAMPLERTYPE_NORMAL"
    if "MASKS" in comp.upper():
        return "SAMPLERTYPE_MASKS"
    if "GRAYSCALE" in comp.upper():
        return "SAMPLERTYPE_GRAYSCALE" if srgb else "SAMPLERTYPE_LINEAR_GRAYSCALE"
    if "ALPHA" in comp.upper():
        return "SAMPLERTYPE_ALPHA"
    return "SAMPLERTYPE_COLOR" if srgb else "SAMPLERTYPE_LINEAR_COLOR"


# --------------------------------------------------------------------------- master material

FRAME_HLSL = r"""
// Surface frame from the vertex normal: T along the face, horizontal; B up the steepest slope.
// Returns (u, v) in metres: u along T, v down the slope (texture V runs down the image).
float3 N = normalize(VN);
float2 d = N.xy;
float l = length(d);
d = l > 0.05 ? d / l : float2(0.0, 1.0);
float3 Tn = float3(-d.y, d.x, 0.0);
float3 Bn = normalize(cross(N, Tn));
return float2(dot(WP, Tn), -dot(WP, Bn)) * 0.01;
"""

MASKS_HLSL = r"""
// x roof weight, y grime band, z rain streak, w macro noise 0..1 (0.5 = mean).
float3 N = normalize(VN);
float hz = WP.z - OP.z;
float macro = saturate(0.5 + (dot(Macro.rgb, float3(0.2126, 0.7152, 0.0722)) / max(MacroMean, 1e-3) - 1.0) * 1.5);
float up = saturate((N.z - 0.4) / 0.25);
float roof = up * saturate((hz - RoofMinCm) / 40.0);
float gh = max(GrimeHeightCm * (0.75 + 0.5 * macro), 1.0);
float grime = pow(saturate(1.0 - hz / gh), 1.6) * (1.0 - up);
float dz = EaveCm - hz;
float u = UVM.x * 100.0 / max(StreakWidthCm, 1.0);
float col = floor(u);
float h1 = frac(sin(col * 12.9898 + 78.233) * 43758.5453);
float h2 = frac(sin(col * 39.3467 + 11.135) * 24634.6345);
float across = sin(saturate(frac(u)) * 3.14159);
float lenCm = StreakLenM * 100.0 * (0.35 + 0.65 * h2);
float run = step(1.0 - StreakDensity, h1) * across * exp(-max(dz, 0.0) / max(lenCm, 1.0));
float drip = 0.5 * exp(-max(dz, 0.0) / 35.0);
float streak = saturate((run + drip) * step(0.0, dz) * step(1.0, EaveCm) * (1.0 - up) * (0.6 + 0.4 * macro));
return float4(roof, grime, streak, macro);
"""

COLOR_HLSL = r"""
float3 N = normalize(VN);
float roof = Mk.x, grime = Mk.y, streak = Mk.z, macro = Mk.w;
float up = saturate((N.z - 0.4) / 0.25);
float keep = saturate((BaseRough - 0.3) / 0.2);          // glass and gloss keep their own look
float3 L = float3(0.2126, 0.7152, 0.0722);
float lw = dot(WallAlb.rgb, L) / max(WallAlbMean, 1e-3);
float lr = dot(RoofAlb.rgb, L) / max(RoofAlbMean, 1e-3);
// Wider grain range: at +-25 % and 0.06-0.12 weight the walls and roofs still read as flat paint
// from z12 (review: "roofs and walls flat, plastic").
float gw = clamp(lerp(1.0, lw, WallGrain), 0.6, 1.4);
float gr = clamp(lerp(1.0, lr, RoofGrain), 0.6, 1.4);
float3 c = BC.rgb * lerp(1.0, lerp(gw, gr, roof), keep);
c *= 1.0 + (macro - 0.5) * 2.0 * MacroAlbedo;
// per-building tone: nobody's neighbour has exactly the same paint and dirt
float hb = frac(sin(dot(floor(OP.xy / 100.0), float2(12.9898, 78.233))) * 43758.5453);
float hb2 = frac(hb * 7.13 + 0.37);
c *= 1.0 + (hb - 0.5) * 2.0 * InstanceTint;
c.rb *= 1.0 + (hb2 - 0.5) * float2(1.0, -1.0) * InstanceTint;
// dust / ash on up-facing pixels, rust stains where the macro noise is high (wreck)
c = lerp(c, DepositColor.rgb, up * DepositAmount * (0.5 + 0.5 * macro));
c = lerp(c, StainColor.rgb, saturate((macro - 0.55) * 4.0) * StainAmount * (1.0 - up));
// moss on the splash band of faces turned away from the light
float shade = saturate(dot(N.xy, normalize(MossDir.xy + 1e-4)));
c = lerp(c, MossColor.rgb, grime * shade * saturate((macro - 0.35) * 3.0) * MossAmount);
c *= lerp(1.0, GrimeTint.rgb, grime * GrimeStrength);
c *= 1.0 - streak * StreakDark;
// rain: up-facing fully, walls partly, more where water runs or splashes
float porosity = lerp(WallPorosity, RoofPorosity, roof);
float exposure = saturate(lerp(WallWetExposure, 1.0, up) + streak * 0.8 + grime * 0.7);
c *= lerp(1.0, WetDark, saturate(Wetness * 1.4 * porosity * exposure * (0.7 + 0.6 * macro)));
return max(c, 0.0);
"""

ROUGH_HLSL = r"""
float3 N = normalize(VN);
float roof = Mk.x, grime = Mk.y, streak = Mk.z, macro = Mk.w;
float up = saturate((N.z - 0.4) / 0.25);
float keep = saturate((BaseRough - 0.3) / 0.2);
float3 L = float3(0.2126, 0.7152, 0.0722);
float zw = (WallARM.g - WallRoughMean) / max(WallRoughStd, 0.005);
float zr = (RoofARM.g - RoofRoughMean) / max(RoofRoughStd, 0.005);
float lw = dot(WallAlb.rgb, L) / max(WallAlbMean, 1e-3) - 1.0;
float lr = dot(RoofAlb.rgb, L) / max(RoofAlbMean, 1e-3) - 1.0;
// dark cavities of the scan are rougher and dirtier; both terms are zero-mean
float z = clamp(lerp(zw, zr, roof), -2.5, 2.5) * 0.5 - clamp(lerp(lw, lr, roof), -1.0, 1.0);
float micro = lerp(WallMicroRough, RoofMicroRough, roof);
float macroR = lerp(WallMacroRough, RoofMacroRough, roof);
float r = BaseRough + z * micro + (macro - 0.5) * 2.0 * macroR;
r = saturate(r - streak * StreakRough + grime * 0.03);
float exposure = saturate(lerp(WallWetExposure, 1.0, up) + streak * 0.8 + grime * 0.7);
// wet surfaces dry unevenly: the >= 3 m noise decides where water still stands
float wetk = saturate(Wetness * 1.6 * exposure * (0.7 + 0.6 * macro));
// multiplicative, so the breakup survives the rain; the floor keeps River's camera-facing sun
// from turning wet roofs into white tin (below ~0.45 it does)
float rw = max(r * lerp(WetRoughMulWall, WetRoughMulUp, up), WetRoughFloor);
r = lerp(r, min(r, rw), wetk);
return clamp(lerp(BaseRough, r, keep), 0.05, 1.0);
"""

DETAIL_N_HLSL = r"""
// Detail normals of both sets, rotated from the surface frame into world space (perturbation only).
float3 N = normalize(VN);
float2 d = N.xy;
float l = length(d);
d = l > 0.05 ? d / l : float2(0.0, 1.0);
float3 Tn = float3(-d.y, d.x, 0.0);
float3 Bn = normalize(cross(N, Tn));
// texture +U = T, +V = -B; a swapped set has +U = -B, +V = T
float3 wU = WallSwap > 0.5 ? -Bn : Tn;
float3 wV = WallSwap > 0.5 ? Tn : -Bn;
float3 rU = RoofSwap > 0.5 ? -Bn : Tn;
float3 rV = RoofSwap > 0.5 ? Tn : -Bn;
float3 pw = (wU * WallN.x + wV * WallN.y) * WallNormal;
float3 pr = (rU * RoofN.x + rV * RoofN.y) * RoofNormal;
float fade = lerp(1.0, FarKeep, saturate((Dist * 0.01 - FadeNearM) / max(FadeFarM - FadeNearM, 1.0)));
float keep = saturate((BaseRough - 0.3) / 0.2);
return lerp(pw, pr, Mk.x) * fade * keep;
"""

FLATTEN_HLSL = r"""
// Divide out the atlas's island-scale tone (mip 4, ~16 px blocks) towards the atlas mean.
float lb = max(dot(Blur.rgb, float3(0.2126, 0.7152, 0.0722)), 1e-3);
float lm = dot(Mean.rgb, float3(0.2126, 0.7152, 0.0722));
return BC.rgb * lerp(1.0, clamp(lm / lb, 0.55, 1.8), K);
"""


FENCE_HLSL = r"""
float band = floor(saturate(UV.y) * 5.0);
float2 cell = floor(OP.xy / 2400.0);
float h = frac(sin(dot(cell, float2(12.9898, 78.233))) * 43758.5453);
float want = h < 0.7 ? 0.0 : 4.0;            // 0 picket, 4 slat boards
float keep = abs(band - want) < 0.5 ? 1.0 : 0.0;
// Weathered wood: towards a grey-brown of the same value, lifted a little (the atlas wood is
// a dark red-brown that read as painted).
float l = dot(C, float3(0.2126, 0.7152, 0.0722));
float3 w = l * float3(1.12, 1.0, 0.86) * 1.25;
return float4(lerp(C, w, Weather), A * keep);
"""


NORMAL_HLSL = r"""
float3 b = BaseN.xyz;
b.xy *= NormalScale;
return normalize(float3(b.xy + P.xy, b.z));
"""

# name: (group, default). Defaults are the plaster-wall house; instances override per class.
SCALARS = {
    "FenceWeather": ("Detail", 0.6), "ToneFlatten": ("Detail", 0.0),
    "WallTileM": ("Detail", 1.8), "RoofTileM": ("Detail", 4.0),
    "WallSwap": ("Detail", 0.0), "RoofSwap": ("Detail", 0.0),
    "WallNormal": ("Detail", 0.45), "RoofNormal": ("Detail", 0.65),
    "WallGrain": ("Detail", 0.08), "RoofGrain": ("Detail", 0.10),
    "WallAlbMean": ("Detail", 0.16), "RoofAlbMean": ("Detail", 0.129),
    "WallRoughMean": ("Detail", 0.971), "WallRoughStd": ("Detail", 0.012),
    "RoofRoughMean": ("Detail", 0.915), "RoofRoughStd": ("Detail", 0.021),
    "WallMicroRough": ("Detail", 0.05), "RoofMicroRough": ("Detail", 0.06),
    "WallMacroRough": ("Detail", 0.08), "RoofMacroRough": ("Detail", 0.07),
    "WallPorosity": ("Wet", 0.65), "RoofPorosity": ("Wet", 0.60),
    "FadeNearM": ("Detail", 60.0), "FadeFarM": ("Detail", 160.0), "FarKeep": ("Detail", 0.35),
    "MacroScaleM": ("Macro", 20.0), "MacroMean": ("Macro", 0.138), "MacroAlbedo": ("Macro", 0.04),
    "EaveCm": ("Weather", 300.0), "RoofMinCm": ("Weather", 200.0),
    "GrimeHeightCm": ("Weather", 80.0), "GrimeStrength": ("Weather", 0.45),
    "StreakWidthCm": ("Weather", 12.0), "StreakLenM": ("Weather", 1.5), "StreakDensity": ("Weather", 0.35),
    "StreakDark": ("Weather", 0.22), "StreakRough": ("Weather", 0.12),
    "MossAmount": ("Weather", 0.20), "DepositAmount": ("Weather", 0.0), "StainAmount": ("Weather", 0.0),
    "InstanceTint": ("Weather", 0.05),
    "Wetness": ("Wet", 0.55), "WetDark": ("Wet", 0.45), "WallWetExposure": ("Wet", 0.5),
    "WetRoughMulUp": ("Wet", 0.6), "WetRoughMulWall": ("Wet", 0.85), "WetRoughFloor": ("Wet", 0.45),
    "Specular": ("Base", 0.35), "MetallicFactor": ("Base", 1.0), "RoughnessFactor": ("Base", 1.0),
    "NormalScale": ("Base", 1.0),
}
VECTORS = {
    "BaseColorFactor": ("Base", (1.0, 1.0, 1.0)),
    "GrimeTint": ("Weather", (0.62, 0.56, 0.48)),        # wet soil splash: warm, darker
    "MossColor": ("Weather", (0.045, 0.06, 0.025)),
    "MossDir": ("Weather", (0.0, 1.0, 0.0)),              # UNVERIFIED which way is shaded on River
    "DepositColor": ("Weather", (0.12, 0.115, 0.105)),    # plaster / brick dust, ash
    "StainColor": ("Weather", (0.055, 0.025, 0.012)),     # rust
}


def build_master(defaults, tmap, masked):
    name = MASTER_MASKED if masked else MASTER
    mat = M.new_material(name)
    props = {"two_sided": True, "used_with_nanite": True}            # UNVERIFIED used_with_nanite
    if masked:
        props.update({"blend_mode": unreal.BlendMode.BLEND_MASKED, "opacity_mask_clip_value": 0.5})
    uu.set_props(mat, props, log, name)
    g = M.Graph(mat)
    s = {n: g.scalar(n, v, grp) for n, (grp, v) in SCALARS.items()}
    v = {n: g.vector(n, rgb, grp) for n, (grp, rgb) in VECTORS.items()}

    def base_tex(param):
        e = g.node(unreal.MaterialExpressionTextureSampleParameter2D, -1000, parameter_name=param,
                   texture=unreal.load_asset(defaults[param]), group="Base")
        uu.set_props(e, {"sampler_type": getattr(unreal.MaterialSamplerType, DEFAULT_TEX[param][4])}, log, param)
        return e
    bc_t, orm_t, n_t = base_tex("BaseColorTex"), base_tex("ORMTex"), base_tex("NormalTex")

    wp_lwc = g.node(unreal.MaterialExpressionWorldPosition, -1800)
    # VertexNormalWS is not flipped on back faces of a two-sided material (only WorldNormal is, in
    # MaterialTemplate.ush), so a face seen from behind would read its roof/wall weight inverted.
    vn = g.mul(g.node(unreal.MaterialExpressionVertexNormalWS, -1800),
               g.node(unreal.MaterialExpressionTwoSidedSign, -1800))
    op_lwc = g.node(unreal.MaterialExpressionObjectPositionWS, -1800)
    cam = g.node(unreal.MaterialExpressionCameraPositionWS, -1800)
    dist = g.node(unreal.MaterialExpressionDistance, -1600)
    g.link(wp_lwc, dist, "A")
    g.link(cam, dist, "B")
    # Through a component mask, as ripple_normal feeds its Custom node (large-world-coordinate
    # positions demote to float there; 200 m of board keeps ~0.002 cm precision).
    wp = g.mask(wp_lwc, r=True, g=True, b=True)
    op = g.mask(op_lwc, r=True, g=True, b=True)

    uvm = _custom(g, "PD_Frame", FRAME_HLSL, "CMOT_FLOAT2", [("VN", vn), ("WP", wp)], x=-1500)
    uv_w = g.div(uvm, s["WallTileM"])
    uv_r = g.div(uvm, s["RoofTileM"])
    # Swapped sets read (v, u): one custom node keeps the swap and the normal rotation in step.
    swap_code = "return S > 0.5 ? UV.yx : UV;"
    uv_w = _custom(g, "PD_SwapW", swap_code, "CMOT_FLOAT2", [("UV", uv_w), ("S", s["WallSwap"])], x=-1300)
    uv_r = _custom(g, "PD_SwapR", swap_code, "CMOT_FLOAT2", [("UV", uv_r), ("S", s["RoofSwap"])], x=-1300)

    def det(param, set_name, role, uv):
        return g.tex(param, M.tmap_role(tmap, T.DETAIL_SETS[set_name]["tex"], role), role, uv, group="DetailTex")
    w_n, w_arm, w_alb = det("WallNormalTex", "plaster", "normal", uv_w), det("WallARMTex", "plaster", "arm", uv_w), \
        det("WallAlbedoTex", "plaster", "albedo", uv_w)
    r_n, r_arm, r_alb = det("RoofNormalTex", "rooftile", "normal", uv_r), det("RoofARMTex", "rooftile", "arm", uv_r), \
        det("RoofAlbedoTex", "rooftile", "albedo", uv_r)
    macro = g.tex("MacroTex", M.tmap_role(tmap, T.MACRO_SET["tex"], "albedo"), "albedo",
                  g.div(uvm, s["MacroScaleM"]), group="DetailTex")

    masks = _custom(g, "PD_Masks", MASKS_HLSL, "CMOT_FLOAT4", [
        ("VN", vn), ("WP", wp), ("OP", op), ("UVM", uvm), ("Macro", macro),
        ("MacroMean", s["MacroMean"]), ("RoofMinCm", s["RoofMinCm"]), ("GrimeHeightCm", s["GrimeHeightCm"]),
        ("EaveCm", s["EaveCm"]), ("StreakWidthCm", s["StreakWidthCm"]), ("StreakLenM", s["StreakLenM"]),
        ("StreakDensity", s["StreakDensity"])], x=-900)

    base_rough = g.mul(g.mask(orm_t, g=True), s["RoughnessFactor"])

    def base_mip(level):
        e = g.node(unreal.MaterialExpressionTextureSampleParameter2D, -1000, parameter_name="BaseColorTex",
                   texture=unreal.load_asset(defaults["BaseColorTex"]), group="Base")
        uu.set_props(e, {"sampler_type": getattr(unreal.MaterialSamplerType, DEFAULT_TEX["BaseColorTex"][4]),
                         "mip_value_mode": unreal.TextureMipValueMode.TMVM_MIP_LEVEL}, log, "BaseColorTexMip")
        g.link(g.const(float(level)), e, ["MipValue", "Level"])
        return e
    flat = _custom(g, "PD_ToneFlatten", FLATTEN_HLSL, "CMOT_FLOAT3", [
        ("BC", bc_t), ("Blur", base_mip(4)), ("Mean", base_mip(10)), ("K", s["ToneFlatten"])], x=-700)
    bc = g.mul(flat, v["BaseColorFactor"])

    color = _custom(g, "PD_Color", COLOR_HLSL, "CMOT_FLOAT3", [
        ("VN", vn), ("OP", op), ("Mk", masks), ("BC", bc), ("BaseRough", base_rough),
        ("WallAlb", w_alb), ("RoofAlb", r_alb), ("WallAlbMean", s["WallAlbMean"]), ("RoofAlbMean", s["RoofAlbMean"]),
        ("WallGrain", s["WallGrain"]), ("RoofGrain", s["RoofGrain"]), ("MacroAlbedo", s["MacroAlbedo"]),
        ("InstanceTint", s["InstanceTint"]), ("DepositColor", v["DepositColor"]), ("DepositAmount", s["DepositAmount"]),
        ("StainColor", v["StainColor"]), ("StainAmount", s["StainAmount"]), ("MossDir", v["MossDir"]),
        ("MossColor", v["MossColor"]), ("MossAmount", s["MossAmount"]), ("GrimeTint", v["GrimeTint"]),
        ("GrimeStrength", s["GrimeStrength"]), ("StreakDark", s["StreakDark"]), ("WallPorosity", s["WallPorosity"]),
        ("RoofPorosity", s["RoofPorosity"]), ("WallWetExposure", s["WallWetExposure"]), ("WetDark", s["WetDark"]),
        ("Wetness", s["Wetness"])], x=-300)

    rough = _custom(g, "PD_Rough", ROUGH_HLSL, "CMOT_FLOAT1", [
        ("VN", vn), ("Mk", masks), ("BaseRough", base_rough), ("WallARM", w_arm), ("RoofARM", r_arm),
        ("WallAlb", w_alb), ("RoofAlb", r_alb), ("WallAlbMean", s["WallAlbMean"]), ("RoofAlbMean", s["RoofAlbMean"]),
        ("WallRoughMean", s["WallRoughMean"]), ("WallRoughStd", s["WallRoughStd"]),
        ("RoofRoughMean", s["RoofRoughMean"]), ("RoofRoughStd", s["RoofRoughStd"]),
        ("WallMicroRough", s["WallMicroRough"]), ("RoofMicroRough", s["RoofMicroRough"]),
        ("WallMacroRough", s["WallMacroRough"]), ("RoofMacroRough", s["RoofMacroRough"]),
        ("StreakRough", s["StreakRough"]), ("WallWetExposure", s["WallWetExposure"]),
        ("WetRoughMulWall", s["WetRoughMulWall"]), ("WetRoughMulUp", s["WetRoughMulUp"]),
        ("WetRoughFloor", s["WetRoughFloor"]), ("Wetness", s["Wetness"])], x=-300)

    pert_ws = _custom(g, "PD_DetailNormalWS", DETAIL_N_HLSL, "CMOT_FLOAT3", [
        ("VN", vn), ("Mk", masks), ("BaseRough", base_rough), ("Dist", dist), ("WallN", w_n), ("RoofN", r_n),
        ("WallSwap", s["WallSwap"]), ("RoofSwap", s["RoofSwap"]), ("WallNormal", s["WallNormal"]),
        ("RoofNormal", s["RoofNormal"]), ("FadeNearM", s["FadeNearM"]), ("FadeFarM", s["FadeFarM"]),
        ("FarKeep", s["FarKeep"])], x=-600)
    # World -> tangent with the stock Transform node, so two-sided back faces flip as usual
    # (a world-space Normal output skips the TwoSidedSign flip in MaterialTemplate.ush).
    to_ts = g.node(unreal.MaterialExpressionTransform, -400,
                   transform_source_type=_enum("MaterialVectorCoordTransformSource", "TRANSFORMSOURCE_WORLD"),  # UNVERIFIED
                   transform_type=_enum("MaterialVectorCoordTransform", "TRANSFORM_TANGENT"))                    # UNVERIFIED
    g.link(pert_ws, to_ts, ["Input", ""])
    normal = _custom(g, "PD_Normal", NORMAL_HLSL, "CMOT_FLOAT3",
                     [("BaseN", n_t), ("P", to_ts), ("NormalScale", s["NormalScale"])], x=-200)

    if masked:
        # The yard fence GLB carries all five Godot fence kinds as five coincident quads, each
        # mapped to its own band of the atlas (picket, sheet, chainlink, brickbars, slat; Godot
        # keeps one per instance through INSTANCE_CUSTOM). Drawn together they z-fought into one
        # solid slab with the sheet's rust stripes over it, "plastic wallpaper". Keep one wooden
        # kind per yard (a hash of the fence's 24 m cell: mostly pickets, some slat boards) and
        # weather it to grey-brown wood.
        fence = _custom(g, "PD_FenceKind", FENCE_HLSL, "CMOT_FLOAT4", [
            ("UV", g.node(unreal.MaterialExpressionTextureCoordinate, -600)), ("OP", op), ("C", color),
            ("A", g.mask(bc_t, r=True, src_output="A")), ("Weather", s["FenceWeather"])], x=-100)
        color = g.mask(fence, r=True, g=True, b=True, x=0)
        g.out(g.mask(fence, alpha=True, x=0), "MP_OPACITY_MASK")
    # Phone only (ES3_1 pins). The mobile renderer has no Lumen and no shadow from the sky light:
    # every wall, parapet, truss and fence board gets the full overcast sky from every side, and
    # the light concrete, steel and weathered wood read white (owner, critic s7-s10; the material
    # itself compiles and samples correctly for Android). The phone's own sky occlusion instead:
    # the ground bake's AO (T_PhoneGround_C alpha, the same texel the ground under the prop uses)
    # at the foot of the prop, easing to PhonePropSky at PhonePropAOHeightCm above the object
    # origin; on mobile the AO pin scales the sky light only. Base colour x PhonePropAlbedo.
    from phone_assets import BOARD
    buv = _custom(g, "PD_PhoneBoardUV",
                  "return float2((WP.y - %.1f) / %.1f, (%.1f - WP.x) / %.1f);"
                  % (BOARD[1], BOARD[2], BOARD[0] + BOARD[2], BOARD[2]),
                  "CMOT_FLOAT2", [("WP", wp)], x=-900)
    # Depends on the phone ground bake (phone_assets.build_ground). Without it (a desktop-only
    # checkout) a white texture stands in: the phone branch then applies no ground occlusion, and
    # the desktop branch never samples it.
    gtex = unreal.load_asset("/Game/Phone/T_PhoneGround_C")
    if gtex is None:
        unreal.log_warning("prop_detail: /Game/Phone/T_PhoneGround_C missing; phone prop occlusion off")
        gtex = unreal.load_asset("/Engine/EngineResources/WhiteSquareTexture")
    gao = g.node(unreal.MaterialExpressionTextureSample, -700,
                 texture=gtex,
                 sampler_type=unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
    g.link(buv, gao, "UVs")
    phone_ao = _custom(g, "PD_PhoneSkyOcc",
                       "float k = saturate((WP.z - OP.z) / max(H, 1.0));\n"
                       "return S * max(lerp(G, 1.0, k), 0.75);",
                       "CMOT_FLOAT1", [("WP", wp), ("OP", op), ("G", g.mask(gao, alpha=True, src_output="RGBA")),
                                       ("H", g.scalar("PhonePropAOHeightCm", 250.0, "Phone")),
                                       ("S", g.scalar("PhonePropSky", 0.9, "Phone"))], x=-300)
    ao_sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -100)
    g.link(g.const(1.0), ao_sw, "Default")
    g.link(phone_ao, ao_sw, "ES3_1")
    g.out(ao_sw, "MP_AMBIENT_OCCLUSION")
    bc_sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -100)
    g.link(color, bc_sw, "Default")
    alb = g.scalar("PhonePropAlbedo", 0.92, "Phone")
    if masked:
        # The fence boards are thin and lit from both sides by the whole sky: still pale grey at
        # x0.85 where the desktop fence is dark weathered wood (critic s7-s12).
        # Still lighter and greyer than the desktop's dark weathered boards at 0.6 (critic s20):
        # darker and brown.
        alb = g.mul(g.mul(alb, g.scalar("PhoneFenceAlbedo", 0.45, "Phone")), g.const3((1.0, 0.82, 0.62)))
    # Per instance (default 1, no change): the far bridges past the board edge read cream at z20
    # against the desktop's neutral grey (critic s54); phone_assets.far_prop_material lowers it.
    pcol = _custom(g, "PD_PhoneSaturation", "float l = dot(C, float3(0.2126, 0.7152, 0.0722));\n"
                   "return lerp(float3(l, l, l), C, S);", "CMOT_FLOAT3",
                   [("C", g.mul(color, alb)), ("S", g.scalar("PhonePropSaturation", 1.0, "Phone"))], x=-300)
    # Per instance (default 0, no change): faces that look back at the object's own long axis (a
    # bridge parapet's inner side, between the two parapets) lose the sky the mobile renderer gives
    # every face; the desktop's Lumen keeps them in shade (s56: inner faces 66 against 55, the
    # outer faces already matched). Local space: the cross axis is the shorter of the bounds' x, y.
    lpos = g.node(unreal.MaterialExpressionTransformPosition, -700,
                  transform_source_type=unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_WORLD,
                  transform_type=unreal.MaterialPositionTransformSource.TRANSFORMPOSSOURCE_LOCAL)
    g.link(wp, lpos, "")
    lnrm = g.node(unreal.MaterialExpressionTransform, -700,
                  transform_source_type=unreal.MaterialVectorCoordTransformSource.TRANSFORMSOURCE_WORLD,
                  transform_type=unreal.MaterialVectorCoordTransform.TRANSFORM_LOCAL)
    g.link(g.node(unreal.MaterialExpressionVertexNormalWS, -900), lnrm, "")
    pcol = _custom(g, "PD_PhoneInnerShade",
                   "float a = B.x < B.y ? P.x : P.y;\n"
                   "float n = B.x < B.y ? N.x : N.y;\n"
                   "float k = saturate(-sign(a) * n * 2.0) * saturate(abs(a) / 40.0);\n"
                   "return C * (1.0 - S * k);", "CMOT_FLOAT3",
                   [("C", pcol), ("P", lpos), ("N", lnrm), ("B", g.node(unreal.MaterialExpressionObjectBounds, -900)),
                    ("S", g.scalar("PhoneInnerShade", 0.0, "Phone"))], x=-200)
    g.link(pcol, bc_sw, "ES3_1")
    color, fem = M.phone_edge_fog(g, bc_sw)
    g.out(fem, "MP_EMISSIVE_COLOR")
    g.out(color, "MP_BASE_COLOR")
    g.out(rough, "MP_ROUGHNESS")
    g.out(normal, "MP_NORMAL")
    g.out(s["Specular"], "MP_SPECULAR")
    g.out(g.mul(g.mask(orm_t, b=True), s["MetallicFactor"]), "MP_METALLIC")
    M.compile_or_raise(mat)
    return mat


# --------------------------------------------------------------------------- instances

def _names(fn, mat):
    try:
        return set(str(n) for n in fn(mat))
    except Exception:  # noqa: BLE001
        return set()


def _parent(mi):
    try:
        return mi.get_editor_property("parent")
    except Exception:  # noqa: BLE001
        return None


def resolve_source(cur, revert_rec):
    """-> (source material whose textures/factors to copy, the material that holds the factors, tag).

    MIW_* (build_level wet copy): its parent is the Interchange instance; hay copies keep their own
    factors (the per-bale wet straw shades of gate F7). A slot that already carries one of ours is
    resolved through the original recorded in prop_detail_revert.json."""
    path = cur.get_path_name()
    if path.startswith(PD_DIR + "/"):
        if not revert_rec:
            return None, None, "pd-without-original"
        cur = unreal.load_asset(revert_rec.split(".")[0])
        if cur is None:
            return None, None, "original-missing"
        path = cur.get_path_name()
    name = cur.get_name()
    if name.startswith("MIW_"):
        par = _parent(cur)
        if "_hay" in name:
            return par or cur, cur, "hay"
        return par or cur, par or cur, "miw"
    return cur, cur, "direct"


def _src_texture(src, param):
    tex_names = _names(MEL.get_texture_parameter_names, src)
    for theirs in SRC_TEX[param]:
        if tex_names and theirs not in tex_names:
            continue
        try:
            t = MEL.get_material_instance_texture_parameter_value(src, theirs)
        except Exception:  # noqa: BLE001
            t = None
        if t is not None and "/InterchangeAssets/" not in t.get_path_name() and "/Engine/" not in t.get_path_name():
            return t
    return None


def _scalar(src, names, default):
    have = _names(MEL.get_scalar_parameter_names, src)
    for n in names:
        if n in have:
            try:
                return float(MEL.get_material_instance_scalar_parameter_value(src, n))
            except Exception:  # noqa: BLE001
                pass
    return default


def _vector(src, names, default):
    have = _names(MEL.get_vector_parameter_names, src)
    for n in names:
        if n in have:
            try:
                return MEL.get_material_instance_vector_parameter_value(src, n)
            except Exception:  # noqa: BLE001
                pass
    return unreal.LinearColor(*default, 1.0)


def _class_scalars(prefix, p):
    return {prefix + "TileM": p["tile_m"], prefix + "Swap": p.get("swap", 0.0), prefix + "Normal": p["normal"],
            prefix + "Grain": p["grain"], prefix + "AlbMean": p["alb_mean"], prefix + "RoughMean": p["rough_mean"],
            prefix + "RoughStd": p["rough_std"], prefix + "MicroRough": p["micro_rough"],
            prefix + "MacroRough": p["macro_rough"], prefix + "Porosity": p["porosity"]}


def make_instance(mi_name, parent, profile, src, factors, tag, tmap, defaults):
    mi, _ = uu.create_asset(mi_name, PD_DIR, unreal.MaterialInstanceConstant,
                            unreal.MaterialInstanceConstantFactoryNew())
    MEL.set_material_instance_parent(mi, parent)
    wall, roof = T.class_params(profile["wall"]), T.class_params(profile["roof"])
    unit = tag == "wreck"
    # base textures from the source; a missing or sampler-incompatible one falls back to neutral
    for param in ("BaseColorTex", "ORMTex", "NormalTex"):
        t = _src_texture(src, param)
        want = DEFAULT_TEX[param][4]
        if t is not None and (_sampler_of(t) != want or uu.get_prop(t, "virtual_texture_streaming", False)):
            log.warn("%s: %s %s samples as %s, master wants %s; using the neutral default"
                     % (mi_name, param, t.get_path_name(), _sampler_of(t), want))
            t = None
        MEL.set_material_instance_texture_parameter_value(mi, param, t or unreal.load_asset(defaults[param]))
    sc = {}
    sc.update(_class_scalars("Wall", wall))
    sc.update(_class_scalars("Roof", roof))
    sc.update({
        "WetRoughMulWall": wall.get("wet_rough_wall", 0.85), "WetRoughMulUp": roof.get("wet_rough_up", 0.6),
        "Specular": wall["specular"] if profile["wall"] == profile["roof"] else 0.5 * (wall["specular"] + roof["specular"]),
        "EaveCm": profile["eave_cm"], "RoofMinCm": profile["roof_min_cm"], "GrimeHeightCm": profile["grime_cm"],
        "StreakDark": profile["streak"], "MossAmount": profile["moss"], "DepositAmount": profile["deposit"],
        "StainAmount": profile["stain"], "ToneFlatten": profile.get("tone_flatten", 0.0),
        "RoughnessFactor": 1.0 if unit else _scalar(factors, ("RoughnessFactor",), 1.0),
        "MetallicFactor": 0.0 if unit else _scalar(src, ("MetallicFactor",), 1.0),    # burnt hull: no bare metal left
        "NormalScale": 1.0 if unit else _scalar(src, ("NormalScale",), 1.0),
    })
    if tag == "hay":
        sc["RoughnessFactor"] = _scalar(factors, ("RoughnessFactor",), rc.HAY_ROUGH)
    for n, val in sc.items():
        MEL.set_material_instance_scalar_parameter_value(mi, n, float(val))
    bcf = _vector(factors, ("Tint",) if unit else ("BaseColorFactor",), (1.0, 1.0, 1.0))
    MEL.set_material_instance_vector_parameter_value(mi, "BaseColorFactor", bcf)
    for prefix, p in (("Wall", wall), ("Roof", roof)):
        for role, param in (("normal", "NormalTex"), ("arm", "ARMTex"), ("albedo", "AlbedoTex")):
            tex = unreal.load_asset(M.tmap_role(tmap, p["tex"], role))
            MEL.set_material_instance_texture_parameter_value(mi, prefix + param, tex)
    MEL.update_material_instance(mi)
    uu.save(mi)
    return mi, sc


# --------------------------------------------------------------------------- apply / revert

def _kind(actor):
    for t in actor.tags:
        t = str(t)
        if t.startswith("kind:"):
            return t[5:]
    return None


def _targets(kinds):
    out = []
    for a in uu.tagged_actors():
        k = _kind(a)
        if k in kinds and isinstance(a, unreal.StaticMeshActor):
            out.append((a, k))
    return out


def _mesh_keys():
    amap = rc.load_json(os.path.join(rc.STATE_DIR, "asset_map.json"))["assets"]
    out = {}
    for key, rec in amap.items():
        for mpath in rec["meshes"].values():
            out[mpath] = key
    return out


def apply(mode, kinds):
    tmap, defaults, masters = None, None, None
    if mode != "dry":                  # dry: read and log only, create nothing
        tmap = M.texture_map()
        tmap.update(import_detail_sets(tmap))
        defaults = import_defaults()
        masters = {False: build_master(defaults, tmap, False), True: build_master(defaults, tmap, True)}
    mesh_keys = _mesh_keys()
    revert = _load_state(REVERT_PATH)
    report, made = [], {}
    for actor, kind in _targets(kinds):
        label = actor.get_actor_label()
        comp = actor.static_mesh_component
        mesh = comp.static_mesh
        key = mesh_keys.get(mesh.get_path_name().split(".")[0]) if mesh else None
        slot_names = [str(n) for n in comp.get_material_slot_names()]
        mats = comp.get_materials()
        rec = revert.get(label)
        if rec is None:
            rec = {"slots": [m.get_path_name() if m else None for m in mats]}
            if any(p and p.startswith(PD_DIR + "/") for p in rec["slots"]):
                rec = None                                   # already ours, original unknown
        for i, cur in enumerate(mats):
            if cur is None:
                continue
            orig = rec["slots"][i] if rec and i < len(rec["slots"]) else None
            src, factors, tag = resolve_source(cur, orig)
            if src is None:
                log.warn("%s slot %d: %s, skipped" % (label, i, tag))
                continue
            tag = "wreck" if kind == "wreck" else tag
            profile, matched, note = T.classify(key, [slot_names[i] if i < len(slot_names) else "", src.get_name()], kind)
            if not matched:
                log.warn("%s slot %d (%s / %s): no class, fallback %s" % (label, i, slot_names[i] if i < len(slot_names) else "?", src.get_name(), note))
            masked = "fence" in (key or "") or kind == "fence"
            mi_name = "MI_PD_%s_%s%s" % (key or label, src.get_name(), "_" + factors.get_name().rsplit("_", 1)[-1] if tag == "hay" else "")
            row = {"actor": label, "kind": kind, "asset": key, "slot": i, "slot_name": slot_names[i] if i < len(slot_names) else None,
                   "source": src.get_path_name(), "wall": profile["wall"], "roof": profile["roof"], "match": note,
                   "instance": PD_DIR + "/" + mi_name, "master": MASTER_MASKED if masked else MASTER}
            report.append(row)
            if mode == "dry":
                log.info("DRY %(actor)s[%(slot)d] %(asset)s/%(slot_name)s <- %(source)s : wall=%(wall)s roof=%(roof)s (%(match)s)" % row)
                continue
            mi = made.get(mi_name)
            if mi is None:
                mi, _ = make_instance(mi_name, masters[masked], profile, src, factors, tag, tmap, defaults)
                made[mi_name] = mi
            if mode == "apply":
                comp.set_material(i, mi)
        if mode == "apply" and rec is not None and label not in revert:
            revert[label] = rec
    if mode == "apply":
        _save_state(REVERT_PATH, revert)
    _save_state(REPORT_PATH, {"mode": mode, "kinds": list(kinds), "instances": sorted(made), "slots": report})
    log.info("prop detail %s: %d slots, %d instances" % (mode, len(report), len(made)))
    return report


def revert_all():
    revert = _load_state(REVERT_PATH)
    by_label = {a.get_actor_label(): a for a in uu.tagged_actors()}
    n = 0
    for label, rec in revert.items():
        a = by_label.get(label)
        if a is None:
            continue
        comp = a.static_mesh_component
        for i, p in enumerate(rec["slots"]):
            if p:
                m = unreal.load_asset(p.split(".")[0])
                if m is not None:
                    comp.set_material(i, m)
                    n += 1
    log.info("prop detail revert: %d slots restored" % n)


def main():
    global log
    log = uu.make_log("prop_detail")
    M.log = log                        # materials.compile_or_raise / Graph helpers log through it
    try:
        mode = os.environ.get("RIVER_PD_MODE", "apply")
        kinds = tuple(k for k in os.environ.get("RIVER_PD_KINDS", ",".join(T.TARGET_KINDS)).split(",") if k)
        if mode == "revert":
            revert_all()
        elif mode in ("apply", "dry", "build"):
            apply(mode, kinds)
        else:
            raise RuntimeError("RIVER_PD_MODE must be apply | dry | build | revert, not %r" % mode)
        if mode in ("apply", "revert") and os.environ.get("RIVER_PD_SAVE", "1") == "1":
            if not uu.level_sub().save_current_level():
                raise RuntimeError("save_current_level failed")
    finally:
        log.close()


if __name__ == "__main__" or os.environ.get("RIVER_RUN_PROP_DETAIL") == "1":
    main()
