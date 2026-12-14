"""Build the River prototype materials from the imported CC0 textures.

Run after import_assets.py (it reads Tools/ue/state/texture_map.json):
    UnrealEditor RiverProto.uproject -ExecutePythonScript=/abs/Tools/ue/materials.py
build_level.py also imports this module and calls ensure_all() when a material is missing.

Assets (all under /Game/Materials, rebuilt in place on every run, so references survive):
  M_RiverLandscape   landscape material: one LandscapeLayerSample per layer of landscape.json,
                     world-aligned CC0 textures tiled at manifest real_world_size_m, height-blended
                     (weight * (height + 0.1) ^ HeightContrast, normalised), macro variation,
                     wetness darkening + roughness, puddles on flat low spots of puddle-prone layers.
                     Scalar params: Wetness, PuddleAmount, PuddleLevel, PuddleSharpness,
                     HeightContrast, MacroStrength.
  MF_WetSurface      material function for props: BaseColor/Roughness/Normal/Wetness/Porosity in,
                     wet BaseColor/Roughness/Normal out.
  M_PropWet          master material for props (BaseColorTex/NormalTex/ORMTex + MF_WetSurface).
  M_RoadRibbon       masked road ribbon for spline meshes, edge broken up by the height map;
                     MI_Road_Asphalt / MI_Road_Dirt instances.
  M_HazeSkirt        unlit haze-coloured skirt for the outer ring (river_spec.md section 6).
  M_BoardBorder      dark-red board border line, deferred decal (hugs the terrain).
  MI_RiverWater      instance of the Water plugin's river material, tea-brown (see notes).

Python names: symbols were read in the 5.9 source; their Python spellings follow PyGenUtil rules
(snake_case, "b" prefix dropped; enum values upper-cased, e.g. MP_BASE_COLOR, MD_DEFERRED_DECAL,
FUNCTION_INPUT_SCALAR, BLEND_MASKED, MSM_UNLIT). Those spellings were not seen in a running editor;
lines whose spelling is less certain carry "# UNVERIFIED". Note an enum lookup that is wrong raises
AttributeError and stops the script (set_props only softens property names).

Why LandscapeLayerSample and not LandscapeLayerBlend: FLayerBlendInput (the Layers array of
LandscapeLayerBlend) is a USTRUCT without BlueprintType or BlueprintVisible fields, so the Python
plugin does not export it (PyGenUtil::ShouldExportStruct). LayerSample only needs ParameterName.
Why scalar params and not a Material Parameter Collection: FCollectionScalarParameter is not
exported to Python either.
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
MAT_DIR = rc.CONTENT_MATERIALS
WATER_RIVER_PARENT = "/Water/Materials/WaterSurface/Water_Material_River"  # file seen in plugin Content

log = None

# EMaterialSamplerType values read in EngineTypes.h (SAMPLERTYPE_Color, _Normal, _Masks,
# _LinearGrayscale); their upper-cased Python spellings are derived.  # UNVERIFIED
SAMPLER_FOR_ROLE = {
    "albedo": "SAMPLERTYPE_COLOR",
    "normal": "SAMPLERTYPE_NORMAL",
    "arm": "SAMPLERTYPE_MASKS",
    "rough": "SAMPLERTYPE_LINEAR_GRAYSCALE",
    "height": "SAMPLERTYPE_LINEAR_GRAYSCALE",
    "ao": "SAMPLERTYPE_LINEAR_GRAYSCALE",
}


# --------------------------------------------------------------------------- graph builder

class Graph:
    """Thin wrapper over MaterialEditingLibrary for a material or a material function."""

    def __init__(self, owner):
        self.owner = owner
        self.is_function = isinstance(owner, unreal.MaterialFunction)
        self.y = 0
        if self.is_function:
            MEL.delete_all_material_expressions_in_function(owner)
        else:
            MEL.delete_all_material_expressions(owner)

    def node(self, cls, x=-400, y=None, **props):
        if y is None:
            self.y += 140
            y = self.y
        if self.is_function:
            e = MEL.create_material_expression_in_function(self.owner, cls, x, y)
        else:
            e = MEL.create_material_expression(self.owner, cls, x, y)
        if e is None:
            raise RuntimeError("could not create %s" % cls)
        if props:
            uu.set_props(e, props, log, cls.__name__)
        return e

    def link(self, src, dst, dst_input="", src_output=""):
        names = dst_input if isinstance(dst_input, (list, tuple)) else [dst_input]
        for n in names:
            if MEL.connect_material_expressions(src, src_output, dst, n):
                return True
        raise RuntimeError("connect %s.%s -> %s.%s failed" % (src.get_name(), src_output, dst.get_name(), names))

    def out(self, src, prop, src_output=""):
        if not MEL.connect_material_property(src, src_output, getattr(unreal.MaterialProperty, prop)):
            raise RuntimeError("connect %s -> %s failed" % (src.get_name(), prop))

    # -- math helpers; numbers go to the expression's Const* fallback properties
    def _bin(self, cls, a, b, x=-400):
        e = self.node(cls, x)
        for pin, v in (("A", a), ("B", b)):
            if isinstance(v, (int, float)):
                uu.set_props(e, {"const_" + pin.lower(): float(v)}, log, cls.__name__)
            else:
                self.link(v, e, pin)
        return e

    def mul(self, a, b, x=-400):
        return self._bin(unreal.MaterialExpressionMultiply, a, b, x)

    def add(self, a, b, x=-400):
        return self._bin(unreal.MaterialExpressionAdd, a, b, x)

    def sub(self, a, b, x=-400):
        return self._bin(unreal.MaterialExpressionSubtract, a, b, x)

    def div(self, a, b, x=-400):
        return self._bin(unreal.MaterialExpressionDivide, a, b, x)

    def max(self, a, b, x=-400):
        return self._bin(unreal.MaterialExpressionMax, a, b, x)

    def min(self, a, b, x=-400):
        return self._bin(unreal.MaterialExpressionMin, a, b, x)

    def lerp(self, a, b, alpha, x=-400):
        e = self.node(unreal.MaterialExpressionLinearInterpolate, x)
        for pin, v in (("A", a), ("B", b), ("Alpha", alpha)):
            if isinstance(v, (int, float)):
                uu.set_props(e, {"const_" + pin.lower(): float(v)}, log, "Lerp")
            elif isinstance(v, tuple):
                c = self.const3(v, x - 200)
                self.link(c, e, pin)
            else:
                self.link(v, e, pin)
        return e

    def pow(self, base, exp, x=-400):
        e = self.node(unreal.MaterialExpressionPower, x)
        self.link(base, e, "Base")
        if isinstance(exp, (int, float)):
            uu.set_props(e, {"const_exponent": float(exp)}, log, "Power")
        else:
            self.link(exp, e, ["Exponent", "Exp"])
        return e

    def sat(self, a, x=-400):
        e = self.node(unreal.MaterialExpressionSaturate, x)
        self.link(a, e, "")
        return e

    def node_abs(self, a, x=-400):
        e = self.node(unreal.MaterialExpressionAbs, x)
        self.link(a, e, "")
        return e

    def mask(self, a, r=False, g=False, b=False, alpha=False, x=-400, src_output=""):
        e = self.node(unreal.MaterialExpressionComponentMask, x, r=r, g=g, b=b, a=alpha)
        self.link(a, e, "", src_output)
        return e

    def const(self, v, x=-600):
        return self.node(unreal.MaterialExpressionConstant, x, r=float(v))

    def const3(self, v, x=-600):
        return self.node(unreal.MaterialExpressionConstant3Vector, x, constant=uu.lin(*v))

    def scalar(self, name, default, group="River", x=-1400):
        return self.node(unreal.MaterialExpressionScalarParameter, x, parameter_name=name,
                         default_value=float(default), group=group)

    def vector(self, name, rgb, group="River", x=-1400):
        return self.node(unreal.MaterialExpressionVectorParameter, x, parameter_name=name,
                         default_value=uu.lin(*rgb), group=group)

    def tex(self, name, texture_path, role, uv=None, group="Textures", x=-1000):
        tex = unreal.load_asset(texture_path)
        if tex is None:
            raise RuntimeError("missing texture %s (run import_assets.py)" % texture_path)
        e = self.node(unreal.MaterialExpressionTextureSampleParameter2D, x, parameter_name=name,
                      texture=tex, group=group)
        # Shared wrap sampler: lifts the 16-sampler limit (11 layers x 4 maps here).
        uu.set_props(e, {
            "sampler_source": unreal.SamplerSourceMode.SSM_WRAP_WORLD_GROUP_SETTINGS,  # UNVERIFIED (Python enum spelling)
            "sampler_type": getattr(unreal.MaterialSamplerType, SAMPLER_FOR_ROLE[role]),
        }, log, name)
        if uv is not None:
            self.link(uv, e, ["UVs", "Coordinates"])
        return e


RIPPLE_HLSL = r"""
// Rain on open water and puddles (brief 4 #9): broad soft swell plus cm-scale rings that grow to
// ~13 cm radius in ~0.5 s. WP: world XY in cm, T: time in s. Returns a tangent-space normal.
float2 p = WP / 100.0;
float2 n = Broad * (0.05 * float2(cos(p.x*1.3 + p.y*0.7 + T*1.1), cos(p.y*1.7 - p.x*0.4 + T*0.9))
                  + 0.03 * float2(cos(p.x*2.9 - p.y*2.1 + T*1.7), cos(p.y*3.3 + p.x*1.9 - T*1.3)));
for (int L = 0; L < 3; L++)
{
    float2 q = p / 0.45 + float2(L * 0.37, L * 0.71);
    float2 c = floor(q);
    float2 f = frac(q);
    float h1 = frac(sin(dot(c, float2(127.1, 311.7)) + L * 17.0) * 43758.5453);
    float h2 = frac(sin(dot(c, float2(269.5, 183.3)) + L * 7.0) * 43758.5453);
    float ph = frac(T * 1.9 + h1 * 5.3 + L * 0.33);
    float2 d = f - (0.2 + 0.6 * float2(h1, h2));
    float r = length(d);
    float w = r - ph * 0.3;
    float ring = sin(clamp(w * 45.0, -3.14159, 3.14159)) * step(abs(w), 0.0698) * (1.0 - ph) * (1.0 - ph);
    n += Rings * ring * d / max(r, 0.001);
}
return normalize(float3(n, 1.0));
"""


def ripple_normal(g, broad=1.0, rings=0.35, x=-600):
    """Rain-ripple tangent normal; rings fade out between 100 and 160 m from the camera (above
    zoom ~12 they are sub-pixel and only shimmer)."""
    e = g.node(unreal.MaterialExpressionCustom, x, code=RIPPLE_HLSL,
               output_type=unreal.CustomMaterialOutputType.CMOT_FLOAT3, description="RainRipples")
    ins = []
    for n in ("WP", "T", "Broad", "Rings"):
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", n)
        ins.append(ci)
    e.set_editor_property("inputs", ins)
    wp = g.node(unreal.MaterialExpressionWorldPosition, x - 400)
    cam = g.node(unreal.MaterialExpressionCameraPositionWS, x - 400)
    dist = g.node(unreal.MaterialExpressionDistance, x - 200)
    g.link(wp, dist, "A")
    g.link(cam, dist, "B")
    fade = g.sat(g.div(g.sub(16000.0, dist), 6000.0))
    g.link(g.mask(wp, r=True, g=True), e, "WP")
    g.link(g.node(unreal.MaterialExpressionTime, x - 400), e, "T")
    g.link(g.scalar("RippleBroad", broad, "Rain"), e, "Broad")
    g.link(g.mul(g.scalar("RippleRings", rings, "Rain"), fade), e, "Rings")
    return e


def compile_or_raise(material):
    errors = MEL.recompile_material(material)
    if errors:
        raise RuntimeError("%s failed to compile: %s" % (material.get_name(), list(errors)))
    MEL.layout_material_expressions(material)
    uu.save(material)
    log.info("compiled %s" % material.get_path_name())


def new_material(name):
    mat, created = uu.create_asset(name, MAT_DIR, unreal.Material, unreal.MaterialFactoryNew())
    log.info("%s %s" % ("created" if created else "rebuilding", name))
    return mat


def texture_map():
    path = os.path.join(rc.STATE_DIR, "texture_map.json")
    if not os.path.isfile(path):
        raise RuntimeError("%s missing: run import_assets.py first" % path)
    return rc.load_json(path)


def world_uv(g, xy, tile_m):
    """World XY (cm) -> UV for a texture that covers tile_m metres."""
    return g.mul(xy, 1.0 / (tile_m * 100.0), x=-1200)


# --------------------------------------------------------------------------- landscape

FIELD_LAYERS = {"Meadow": 1.0, "Ploughed": 1.0, "Hill": 1.0, "RiverBank": 0.8, "RoadAsphalt": 1.0, "RoadDirt": 1.0}
GROUND_TEX = "/Game/Textures/Ground"
# Layers drawn from a Godot macro texture of their own: (texture, repeat m, tint). Marsh: Godot's
# tussock-and-moss macro at 8 m; the CC0 brown mud read as a black stain on the meadow.
GODOT_LAYERS = {"Marsh": ("T_G_Marsh", 8.0, (0.58, 0.64, 0.38))}
ROAD_FIELD = {"origin_cm": (-12000.0, -12000.0), "size_cm": (44000.0, 41000.0)}   # gen_ground_fields.py


def custom(g, desc, code, otype, inputs, x=600):
    """Custom HLSL node; inputs: list of (pin name, expression | float)."""
    e = g.node(unreal.MaterialExpressionCustom, x, code=code, description=desc,
               output_type=getattr(unreal.CustomMaterialOutputType, otype))
    ins = []
    for name, _ in inputs:
        ci = unreal.CustomInput()
        ci.set_editor_property("input_name", name)
        ins.append(ci)
    e.set_editor_property("inputs", ins)
    for name, src in inputs:
        out = ""
        if isinstance(src, tuple):
            src, out = src
        if isinstance(src, (int, float)):
            src = g.const(src)
        g.link(src, e, name, out)
    return e


def tex_object(g, name, path, x=-1000):
    tex = unreal.load_asset(path)
    if tex is None:
        raise RuntimeError("missing texture %s (run ground_textures.py)" % path)
    return g.node(unreal.MaterialExpressionTextureObjectParameter, x, parameter_name=name, texture=tex,
                  group="Ground")


def plain_tex(g, name, path, uv, x=-1000):
    """Data texture sampled with its own sampler (clamp / nearest from the asset)."""
    tex = unreal.load_asset(path)
    if tex is None:
        raise RuntimeError("missing texture %s (run ground_textures.py)" % path)
    e = g.node(unreal.MaterialExpressionTextureSampleParameter2D, x, parameter_name=name, texture=tex,
               group="Ground")
    uu.set_props(e, {"sampler_source": unreal.SamplerSourceMode.SSM_FROM_TEXTURE_ASSET,
                     "sampler_type": unreal.MaterialSamplerType.SAMPLERTYPE_LINEAR_COLOR}, log, name)
    g.link(uv, e, ["UVs", "Coordinates"])
    return e


def build_landscape_material(tmap):
    """Layers blend by height as before; the field-like layers (meadow, hill, bank, and the road
    layers, which only carry the verge now) take Godot's meadow macro, and one pair of Custom
    nodes then draws the ploughed fields, the roads with their junctions, and every puddle from
    the baked road field (Tools/gen_ground_fields.py) - the way Godot's ground shader does."""
    import ground_hlsl as gh
    spec = rc.load_landscape_spec()
    mat = new_material("M_RiverLandscape")
    g = Graph(mat)

    wetness = g.scalar("Wetness", 0.55)            # river.tres wetness
    puddle_amt = g.scalar("PuddleAmount", 1.0)
    puddle_lvl = g.scalar("PuddleLevel", 0.17)       # macro displacement under this = puddle
    puddle_sharp = g.scalar("PuddleSharpness", 8.0)     # 25 cut near-black hard-edged holes in the marsh
    hcontrast = g.scalar("HeightContrast", 4.0)
    macro_str = g.scalar("MacroStrength", 0.6)

    wp = g.node(unreal.MaterialExpressionWorldPosition, -1800)
    xy = g.mask(wp, r=True, g=True, x=-1600)

    # Godot's meadow (field_albedo_0/1, 12 m, hex-tiled, alpha = height) for every field layer.
    field = custom(g, "FieldAlbedo", gh.FIELD_HLSL, "CMOT_FLOAT4", [
        ("WP", xy), ("F0", tex_object(g, "Field0", GROUND_TEX + "/T_G_Field0")),
        ("F1", tex_object(g, "Field1", GROUND_TEX + "/T_G_Field1")),
        ("RepeatM", g.scalar("FieldRepeatM", 12.0, "Ground")),
        ("Tint", g.vector("FieldTint", (0.60, 0.60, 0.45), "Ground")),   # Godot foliage_tint (1.08, 1, 0.82) x exposure match
        ("VarAmt", g.scalar("FieldVariation", 1.4, "Ground")),
        ("FD", tex_object(g, "FieldDetail", GROUND_TEX + "/T_G_FieldDetail")),
        ("DetailAmt", g.scalar("FieldDetailAmt", 0.45, "Ground"))], x=-900)
    field_rgb = g.mask(field, r=True, g=True, b=True, x=-700)
    field_h = g.mask(field, alpha=True, x=-700)
    field_n = g.tex("FieldNormal", GROUND_TEX + "/T_G_FieldN", "normal", world_uv(g, xy, 2.0))

    acc = {k: None for k in ("C", "N", "R", "AO", "H", "B", "P", "POR", "F", "BANK")}

    def accumulate(key, value):
        acc[key] = value if acc[key] is None else g.add(acc[key], value, x=200)

    for layer in spec["layer_order"]:
        cfg = rc.LAYER_TEXTURES.get(layer)
        if cfg is None:
            raise RuntimeError("no texture mapping for landscape layer %s (river_common.LAYER_TEXTURES)" % layer)
        w = g.node(unreal.MaterialExpressionLandscapeLayerSample, -800, parameter_name=layer,
                   preview_weight=0.0)
        if layer in GODOT_LAYERS:
            # The meadow darkened and greened, with the marsh macro only as a weak tone mottle: on
            # its own (tint 0.9, height-blended) its pale moss tufts won the height blend at the
            # layer's edge and stood out as pale round "stones" 0.5-0.8 m on the fields (owner).
            # A constant height blends the layer by its painted weight, so no tuft pokes through.
            tname, rep_m, tint = GODOT_LAYERS[layer]
            s_ = g.tex(layer + "_Albedo", GROUND_TEX + "/" + tname, "albedo", world_uv(g, xy, rep_m))
            mt = g.mul(g.mask(s_, r=True, g=True, b=True), g.vector(layer + "_Tint", tint, "Tints"))
            alb = g.lerp(g.mul(field_rgb, g.vector(layer + "_FieldShade", (0.86, 0.93, 0.7), "Tints")), mt,
                         g.scalar(layer + "_MacroMix", 0.3, "Tints"))
            nrm = field_n
            rough = (g.const(0.85), "")
            ao = (g.const(1.0), "")
            h = g.const(0.45)
        elif layer in FIELD_LAYERS:
            alb = g.mul(field_rgb, g.scalar(layer + "_Shade", FIELD_LAYERS[layer], "Tints"))
            nrm = field_n
            rough = (g.const(0.9), "")
            ao = (g.const(1.0), "")
            h = field_h
        else:
            tset = tmap.get(cfg["tex"])
            if tset is None:
                raise RuntimeError("texture set %s for layer %s not imported" % (cfg["tex"], layer))
            roles = tset["roles"]
            uv = world_uv(g, xy, float(cfg.get("tile_m", tset["tile_m"])))
            tint = cfg.get("tint", 1.0)
            tint = tint if isinstance(tint, (tuple, list)) else (tint, tint, tint)
            alb = g.mul(g.tex(layer + "_Albedo", roles["albedo"], "albedo", uv),
                        g.vector(layer + "_Tint", tuple(tint), "Tints"))
            nrm = g.tex(layer + "_Normal", roles["normal"], "normal", uv)
            if "arm" in roles:
                arm = g.tex(layer + "_ARM", roles["arm"], "arm", uv)
                rough, ao = (arm, "G"), (arm, "R")
            else:
                rt = g.tex(layer + "_Rough", roles["rough"], "rough", uv)
                rough = (rt, "R")
                ao = (g.tex(layer + "_AO", roles["ao"], "ao", uv), "R") if "ao" in roles else (g.const(1.0), "")
            hgt = g.tex(layer + "_Height", roles["height"], "height", uv) if "height" in roles else None
            h = g.mask(hgt, r=True, src_output="R") if hgt else g.const(0.5)
            if layer == "RiverBed":
                # The bed shows above the waterline as the bank's mud margin. With its own pebble
                # height it won the blend over a constant ~2 m: a uniform charcoal outline round
                # the river (gate). A 9 m and a 3 m world noise drive its height instead, so the
                # margin swells to ~3 m and pinches to ~0.5 m along the bank.
                nroles = tmap[rc.MACRO_TEXTURE]["roles"]
                n1 = g.mask(g.tex("BedWidthA", nroles["height"], "height", world_uv(g, xy, 9.0)), r=True, src_output="R")
                n2 = g.mask(g.tex("BedWidthB", nroles["height"], "height", world_uv(g, xy, 3.1)), r=True, src_output="R")
                h = g.sat(g.add(g.mul(g.add(g.mul(n1, 0.7), g.mul(n2, 0.3)), 1.6), g.add(g.mul(h, 0.25), -0.45)))
        b = g.mul(w, g.pow(g.add(h, 0.1), hcontrast))

        accumulate("C", g.mul(b, alb))
        accumulate("N", g.mul(b, nrm))
        accumulate("R", g.mul(b, g.mask(rough[0], r=True, src_output=rough[1]) if rough[1] else rough[0]))
        accumulate("AO", g.mul(b, g.mask(ao[0], r=True, src_output=ao[1]) if ao[1] else ao[0]))
        accumulate("H", g.mul(b, h))
        accumulate("B", b)
        if cfg["puddle"] > 0:
            accumulate("P", g.mul(b, cfg["puddle"]))
        accumulate("POR", g.mul(b, cfg["porosity"]))
        if layer in FIELD_LAYERS:
            accumulate("F", b)
        if layer in ("RiverBank", "RiverBed"):
            accumulate("BANK", b)

    inv = g.div(1.0, g.max(acc["B"], 1e-4))
    color = g.mul(acc["C"], inv, x=600)
    normal = g.mul(acc["N"], inv, x=600)
    rough = g.mul(acc["R"], inv, x=600)
    ao = g.mul(acc["AO"], inv, x=600)
    height = g.mul(acc["H"], inv, x=600)
    puddle_w = g.mul(acc["P"], inv, x=600) if acc["P"] is not None else g.const(0.0)
    porosity = g.mul(acc["POR"], inv, x=600)
    field_frac = g.mul(acc["F"], inv, x=600)
    bank = g.sat(g.mul(g.mul(acc["BANK"], inv, x=600), 3.0))

    # Macro variation (60 m aerial) only on the CC0 layers now: on the meadow it made 15-20 m
    # dark stains; the meadow carries its own 2-20 m variation (FIELD_HLSL).
    mset = tmap.get(rc.MACRO_TEXTURE)
    if mset:
        muv = world_uv(g, xy, rc.MACRO_TILE_M)
        macro = g.tex("Macro_Albedo", mset["roles"]["albedo"], "albedo", muv)
        mlum = g.mul(g.mask(macro, g=True), 2.2)
        color = g.mul(color, g.lerp(1.0, mlum, g.mul(macro_str, g.sub(1.0, field_frac))), x=800)

    # Wetness (river.tres 0.55): darker, glossier; porous layers darken more. The meadow darkens
    # less than bare soil: its straw stays light in the rain (Godot's meadow reads ochre).
    wp_ = g.mul(g.mul(wetness, porosity), g.lerp(1.0, g.scalar("FieldWetDark", 0.45, "Ground"), field_frac), x=800)
    color = g.mul(color, g.lerp(1.0, 0.6, wp_), x=900)
    rough = g.lerp(rough, 0.35, g.mul(wp_, 0.8), x=900)

    # Marsh pools only (the old low-spot puddles on plough, yard and road layers read as pale
    # stones from the game camera): dark, rough-ish water in the marsh's own low spots.
    vn = g.node(unreal.MaterialExpressionVertexNormalWS, 600)
    flat = g.sat(g.mul(g.sub(g.mask(vn, b=True), 0.97), 40.0), x=800)
    hroles = tmap[rc.MACRO_TEXTURE]["roles"]
    pa = g.tex("PuddleLowA", hroles["height"], "height", world_uv(g, xy, 40.0))
    pb = g.tex("PuddleLowB", hroles["height"], "height", g.add(world_uv(g, xy, 23.0), g.node(
        unreal.MaterialExpressionConstant2Vector, -1400, r=0.37, g=0.61)))
    low_h = g.node(unreal.MaterialExpressionMin, 600)
    g.link(g.mask(pa, r=True, src_output="R"), low_h, "A")
    g.link(g.mask(pb, r=True, src_output="R"), low_h, "B")
    patch = g.sat(g.mul(g.sub(puddle_lvl, g.add(low_h, g.mul(g.sub(height, 0.5), 0.08))), puddle_sharp), x=800)
    marsh = g.mul(g.mul(g.mul(flat, patch), g.sat(g.mul(puddle_w, 2.0))), g.mul(puddle_amt, g.sub(1.0, bank)), x=1000)
    color = g.lerp(color, g.mul(color, 0.82), marsh, x=1200)   # 0.55, then 0.72: dark charcoal pools; Godot marsh is olive, barely darker
    rough = g.lerp(rough, 0.2, marsh, x=1200)

    # Plough, roads, junctions, road puddles (ground_hlsl.GROUND_HLSL).
    rf_uv = g.div(g.sub(xy, g.node(unreal.MaterialExpressionConstant2Vector, -1400, r=ROAD_FIELD["origin_cm"][0],
                                    g=ROAD_FIELD["origin_cm"][1])),
                  g.node(unreal.MaterialExpressionConstant2Vector, -1400, r=ROAD_FIELD["size_cm"][0],
                         g=ROAD_FIELD["size_cm"][1]))
    rf = plain_tex(g, "RoadField", GROUND_TEX + "/T_RoadField", rf_uv)
    pc = plain_tex(g, "PloughCells", GROUND_TEX + "/T_PloughCells",
                   g.div(g.add(g.div(xy, 800.0), 12.5), 50.0))
    asph = g.tex("AsphaltMacro", GROUND_TEX + "/T_G_Road", "albedo", world_uv(g, xy, 30.0))
    dirt = g.tex("DirtMacro", GROUND_TEX + "/T_G_Dirt", "albedo", world_uv(g, xy, 20.0))
    pt = tex_object(g, "Plough", GROUND_TEX + "/T_G_Plough")
    params = [("AsphaltScale", 0.8), ("DirtScale", 0.8), ("FieldPuddle", 0.3), ("RoadPuddle", 1.0),
              ("CloseM", 7.0), ("PuddleRough", 0.35), ("AsphPudLo", 0.6), ("PuddleSky", 0.075),
              ("FieldPudSky", 0.1), ("EdgeWear", 1.0), ("JunctionMud", 1.0)]
    pnodes = [(n, g.scalar(n, v, "Ground")) for n, v in params]
    pspec = g.scalar("PuddleSpecular", 0.08, "Ground")
    pnodes.append(("PuddleSpecular", pspec))
    pnodes.append(("AsphaltTint", g.vector("AsphaltTint", (0.86, 0.97, 1.2), "Ground")))
    camz = g.mask(g.node(unreal.MaterialExpressionCameraVectorWS, 1000), b=True, x=1100)
    pnodes.append(("CamZ", camz))
    ptint = g.vector("PloughTint", (0.74, 0.73, 0.64), "Ground")

    def ground(sel):
        return custom(g, "Ground%d" % sel, gh.GROUND_HLSL, "CMOT_FLOAT4", [
            ("WP", xy), ("RF", (rf, "RGBA")), ("PC", (pc, "RGBA")), ("Ground", color), ("GRough", rough),
            ("Asph", (asph, "RGBA")), ("Dirt", (dirt, "RGBA")), ("PT", pt), ("Wet", wetness), ("Bank", bank),
            ("Sel", float(sel)), ("PloughTint", ptint)] + pnodes, x=1400)

    g0 = ground(0)
    g1 = ground(1)
    water = g.sat(g.add(g.mask(g1, r=True, x=1600), marsh), x=1700)
    road_n = g.tex("RoadNormal", GROUND_TEX + "/T_G_RoadN", "normal", world_uv(g, xy, 2.5))
    normal = g.lerp(normal, road_n, g.mul(g.mask(g1, g=True, x=1600), g.mask(g1, alpha=True, x=1600)), x=1800)
    normal = g.lerp(normal, ripple_normal(g, broad=0.15, rings=0.3, x=1600), water, x=1900)

    g.out(g.mask(g0, r=True, g=True, b=True, x=2000), "MP_BASE_COLOR")
    g.out(g.mask(g0, alpha=True, x=2000), "MP_ROUGHNESS")
    # Specular: asphalt mottle and puddles (GROUND_HLSL Sel 2); marsh pools as puddles.
    # Marsh pools are wet sedge, not open water: half the puddle specular drop (full drop read as charcoal).
    g.out(g.lerp(g.mask(ground(2), r=True, x=1600), pspec, g.mul(marsh, 0.5), x=2000), "MP_SPECULAR")
    g.out(normal, "MP_NORMAL")
    g.out(ao, "MP_AMBIENT_OCCLUSION")
    compile_or_raise(mat)

    layers = unreal.LandscapeEditorSubsystem.retrieve_target_layer_names_from_material(mat)
    got = sorted(str(n) for n in layers)
    want = sorted(spec["layer_order"])
    if got != want:
        raise RuntimeError("landscape material layers %s != landscape.json layers %s" % (got, want))
    log.info("landscape material samples layers %s" % got)
    # The landscape uses an instance so tints and wetness can be tuned live without a recompile.
    mi, _ = uu.create_asset("MI_RiverLandscape", MAT_DIR, unreal.MaterialInstanceConstant,
                            unreal.MaterialInstanceConstantFactoryNew())
    MEL.set_material_instance_parent(mi, mat)
    MEL.update_material_instance(mi)
    uu.save(mi)
    return mat


# --------------------------------------------------------------------------- props

def build_wet_function():
    mf, created = uu.create_asset("MF_WetSurface", MAT_DIR, unreal.MaterialFunction,
                                  unreal.MaterialFunctionFactoryNew())
    g = Graph(mf)
    T = unreal.FunctionInputType

    def fin(name, itype, preview, prio):
        e = g.node(unreal.MaterialExpressionFunctionInput, -900, input_name=name, input_type=itype,
                   sort_priority=prio, use_preview_value_as_default=True)
        # FVector4f preview value; Python type name for FVector4f is not confirmed.  # UNVERIFIED
        uu.set_props(e, {"preview_value": unreal.Vector4f(*preview)}, log, "MF input " + name)
        return e

    bc = fin("BaseColor", T.FUNCTION_INPUT_VECTOR3, (0.5, 0.5, 0.5, 0), 0)
    ro = fin("Roughness", T.FUNCTION_INPUT_SCALAR, (0.6, 0, 0, 0), 1)
    nm = fin("Normal", T.FUNCTION_INPUT_VECTOR3, (0, 0, 1, 0), 2)
    we = fin("Wetness", T.FUNCTION_INPUT_SCALAR, (0.55, 0, 0, 0), 3)
    po = fin("Porosity", T.FUNCTION_INPUT_SCALAR, (0.5, 0, 0, 0), 4)

    wp = g.mul(we, po)
    bc_w = g.mul(bc, g.lerp(1.0, 0.6, wp))                 # wet ground x0.6-0.7 (brief 3b)
    ro_w = g.lerp(ro, 0.3, we)                             # roofs 0.25-0.35 (brief #17)
    nm_w = g.lerp(nm, (0.0, 0.0, 1.0), g.mul(we, 0.4))

    for name, src, prio in (("BaseColor", bc_w, 0), ("Roughness", ro_w, 1), ("Normal", nm_w, 2)):
        o = g.node(unreal.MaterialExpressionFunctionOutput, 400, output_name=name, sort_priority=prio)
        g.link(src, o, "")
    MEL.layout_material_function_expressions(mf)
    MEL.update_material_function(mf, None)
    uu.save(mf)
    log.info("built MF_WetSurface")
    return mf


def call_function(g, mf, x=200):
    # MaterialEditingLibrary.CreateMaterialFunctionCall (5.9) creates the node and its pins.
    # Its inputs are then matched by input name without the type suffix
    # (GetInputNameWithType(i, false) in MaterialEditingLibrary.cpp), so "BaseColor" works.
    g.y += 140
    call = MEL.create_material_function_call(g.owner, mf, x, g.y)
    if call is None:
        raise RuntimeError("create_material_function_call(%s) failed" % mf.get_name())
    return call


def tmap_role(tmap, set_name, role):
    try:
        return tmap[set_name]["roles"][role]
    except KeyError:
        raise RuntimeError("texture %s/%s missing (run import_assets.py)" % (set_name, role))


def build_prop_material(tmap, mf):
    mat = new_material("M_PropWet")
    g = Graph(mat)
    uu.set_props(mat, {"used_with_instanced_static_meshes": True}, log, "M_PropWet")
    bc = g.tex("BaseColorTex", tmap_role(tmap, "concrete", "albedo"), "albedo")
    nm = g.tex("NormalTex", tmap_role(tmap, "concrete", "normal"), "normal")
    orm = g.tex("ORMTex", tmap_role(tmap, "concrete", "arm"), "arm")
    call = call_function(g, mf)
    g.link(bc, call, "BaseColor")
    g.link(g.mask(orm, g=True), call, "Roughness")
    g.link(nm, call, "Normal")
    g.link(g.scalar("Wetness", 0.55), call, "Wetness")
    g.link(g.scalar("Porosity", 0.5), call, "Porosity")
    g.out(call, "MP_BASE_COLOR", "BaseColor")
    g.out(call, "MP_ROUGHNESS", "Roughness")
    g.out(call, "MP_NORMAL", "Normal")
    g.out(g.mask(orm, r=True, src_output="R"), "MP_AMBIENT_OCCLUSION")
    compile_or_raise(mat)
    return mat


def build_road_material(tmap, mf):
    mat = new_material("M_RoadRibbon")
    uu.set_props(mat, {"blend_mode": unreal.BlendMode.BLEND_MASKED,
                       "used_with_spline_meshes": True}, log, "M_RoadRibbon")
    g = Graph(mat)
    tile = g.scalar("TileM", 4.0)
    wp = g.node(unreal.MaterialExpressionWorldPosition, -1800)
    xy = g.mask(wp, r=True, g=True)
    uv = g.div(xy, g.mul(tile, 100.0))
    bc = g.tex("AlbedoTex", tmap_role(tmap, "asphalt_04", "albedo"), "albedo", uv)
    nm = g.tex("NormalTex", tmap_role(tmap, "asphalt_04", "normal"), "normal", uv)
    arm = g.tex("ARMTex", tmap_role(tmap, "asphalt_04", "arm"), "arm", uv)
    ht = g.tex("HeightTex", tmap_role(tmap, "asphalt_04", "height"), "height", uv)
    # Opacity: distance from the ribbon centre (UV V) eroded by the height map, so edges are
    # irregular rather than a ruler line.
    tc = g.node(unreal.MaterialExpressionTextureCoordinate, -1200)
    v = g.mask(tc, g=True)
    centre = g.sub(1.0, _abs(g, g.sub(g.mul(v, 2.0), 1.0)))    # 1 on the centre line, 0 at the edges
    edge = g.sub(g.mul(centre, g.scalar("EdgeSharpness", 6.0)), g.mul(g.sub(1.0, g.mask(ht, r=True, src_output="R")), 0.8))
    g.out(g.sat(edge), "MP_OPACITY_MASK")
    # Wetness inline, not through MF_WetSurface: the function call compiled with the inputs'
    # preview values (flat 0.5 grey), so every road rendered as one uniform light-grey ribbon.
    wet = g.scalar("Wetness", 0.55)
    wp_ = g.mul(wet, g.scalar("Porosity", 0.4))
    base = g.mul(g.mul(bc, g.scalar("AlbedoScale", 1.0)), g.lerp(1.0, 0.6, wp_))
    rough = g.lerp(g.mask(arm, g=True), 0.6, wet)              # 0.3 mirrored the sky: roads read white
    # Wheel paths in road-local V (brief 5, ground-texture B4): two tracks at RutV from the centre,
    # RutWidth wide, darker (RutDark) and glossier; a grass strip on the crown of dirt tracks
    # (CentreGrass); puddles in the ruts where a 7 m world noise is high (30-50 % of the length).
    av = _abs(g, g.sub(v, 0.5))
    rut = g.sat(g.sub(1.0, g.div(_abs(g, g.sub(av, g.scalar("RutV", 0.25))), g.scalar("RutWidth", 0.08))))
    rut = g.mul(rut, rut)
    base = g.mul(base, g.lerp(1.0, g.scalar("RutDark", 0.8), rut))
    rough = g.lerp(rough, g.scalar("RutRough", 0.25), rut)
    grass = g.mul(g.sat(g.div(g.sub(0.09, av), 0.04)), g.scalar("CentreGrass", 0.0))
    base = g.lerp(base, g.mul(g.mask(bc, g=True), g.const3((0.36, 0.33, 0.2))), grass)
    noise = g.tex("PuddleNoise", tmap_role(tmap, "dirt_aerial_03", "albedo"), "albedo", g.div(xy, 700.0))
    puddle = g.mul(g.mul(rut, g.sat(g.mul(g.sub(g.mask(noise, g=True), 0.5), 10.0))), g.scalar("RutPuddles", 0.0))
    base = g.lerp(base, g.mul(base, 0.35), puddle)
    rough = g.lerp(rough, 0.03, puddle)
    # Bridge decks (the only ribbons left): worn wet asphalt, not a flat black slab (gate) - 3-7 m
    # wear mottle from the world noise, and expansion joints: a dark 6 cm steel strip across the
    # deck at the start of every segment flagged in custom primitive data 0 (build_level marks
    # the deck ends and every third 4 m segment).
    mott = g.sat(g.add(g.mul(g.sub(g.mask(noise, g=True), 0.45), 2.5), 0.5))
    base = g.mul(base, g.lerp(g.scalar("MottleLo", 0.75), g.scalar("MottleHi", 1.2), mott))
    rough = g.add(rough, g.mul(g.sub(mott, 0.5), g.scalar("MottleRough", 0.12)))
    cpd = g.scalar("JointHere", 0.0, "Deck")
    uu.set_props(cpd, {"use_custom_primitive_data": True, "primitive_data_index": 0}, log, "JointHere")
    u = g.mask(tc, r=True)
    joint = g.mul(g.sat(g.div(g.sub(g.scalar("JointU", 0.015), u), 0.004)), cpd)
    base = g.lerp(base, g.mul(base, 0.35), joint)
    rough = g.lerp(rough, 0.35, joint)
    # Phone: the west truss's deck stands 10 tiles past the board edge, and with no fog reaching
    # it there it read as a dark, aliased hull over the haze (critic s22-s30, "far water slab").
    fbase, fem = phone_edge_fog(g, base)
    g.out(fbase, "MP_BASE_COLOR")
    g.out(fem, "MP_EMISSIVE_COLOR")
    g.out(rough, "MP_ROUGHNESS")
    g.out(g.lerp(nm, ripple_normal(g, broad=0.3, rings=0.45), puddle), "MP_NORMAL")
    compile_or_raise(mat)

    # AlbedoScale: asphalt_04 is a light grey (mean sRGB 134); Godot's road reads dark.
    # Asphalt: wet wheel paths x0.80 at roughness 0.10, no grass (brief 3b). Dirt: twin ruts
    # dL* -8..-12, a grass crown and puddles in the ruts, base darkened to L* 30-35 (brief 3a).
    # Asphalt never has ruts (owner, Godot ground.gdshader: the rut term is weighted by the dirt
    # share); the ribbon is only the bridge decks now.
    road_params = {"MI_Road_Asphalt": {"RutV": 0.25, "RutWidth": 0.0001, "RutDark": 1.0, "RutRough": 0.6},
                   # Dirt ruts and their puddles come from the M_TankRuts decals (build_level.build_ruts).
                   "MI_Road_Dirt": {"RutDark": 1.0, "RutPuddles": 0.0, "CentreGrass": 0.85, "TileM": 5.0}}
    for inst, tset, scale, por in (("MI_Road_Asphalt", "asphalt_04", 0.2, 0.3),
                                   ("MI_Road_Dirt", "brown_mud_02", 0.8, 1.0)):
        mi, _ = uu.create_asset(inst, MAT_DIR, unreal.MaterialInstanceConstant,
                                unreal.MaterialInstanceConstantFactoryNew())
        MEL.set_material_instance_parent(mi, mat)
        for pname, role in (("AlbedoTex", "albedo"), ("NormalTex", "normal"), ("ARMTex", "arm"),
                            ("HeightTex", "height")):
            MEL.set_material_instance_texture_parameter_value(
                mi, pname, unreal.load_asset(tmap_role(tmap, tset, role)))
        MEL.set_material_instance_scalar_parameter_value(mi, "TileM", float(tmap[tset]["tile_m"]))
        MEL.set_material_instance_scalar_parameter_value(mi, "Porosity", por)
        MEL.set_material_instance_scalar_parameter_value(mi, "AlbedoScale", scale)
        for pname, pval in road_params[inst].items():
            MEL.set_material_instance_scalar_parameter_value(mi, pname, float(pval))
        MEL.update_material_instance(mi)
        uu.save(mi)
        log.info("built %s (%s)" % (inst, tset))
    return mat


def _abs(g, a):
    e = g.node(unreal.MaterialExpressionAbs)
    g.link(a, e, "")
    return e


def build_unlit(name, param, rgb):
    mat = new_material(name)
    uu.set_props(mat, {"shading_model": unreal.MaterialShadingModel.MSM_UNLIT,
                       "used_with_instanced_static_meshes": True}, log, name)
    g = Graph(mat)
    c = g.vector(param, rgb)
    g.out(g.mul(c, g.scalar("Brightness", 1.0)), "MP_EMISSIVE_COLOR")
    compile_or_raise(mat)
    return mat


def build_border_decal():
    """Dark-red board border (river_spec.md section 6), as a deferred decal so it hugs the terrain."""
    mat = new_material("M_BoardBorder")
    uu.set_props(mat, {"material_domain": unreal.MaterialDomain.MD_DEFERRED_DECAL,
                       "blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT}, log, "M_BoardBorder")
    g = Graph(mat)
    c = g.vector("BorderColor", rc.BORDER_COLOR_LINEAR)
    g.out(c, "MP_BASE_COLOR")
    g.out(g.mul(c, g.scalar("Brightness", 0.5)), "MP_EMISSIVE_COLOR")
    g.out(g.scalar("Opacity", 0.9), "MP_OPACITY")
    compile_or_raise(mat)
    return mat


def build_water_instance():
    parent = unreal.load_asset(WATER_RIVER_PARENT)
    if parent is None:
        log.warn("Water plugin river material %s not found; MI_RiverWater skipped" % WATER_RIVER_PARENT)
        return None
    mi, _ = uu.create_asset("MI_RiverWater", MAT_DIR, unreal.MaterialInstanceConstant,
                            unreal.MaterialInstanceConstantFactoryNew())
    MEL.set_material_instance_parent(mi, parent)
    vnames = [str(n) for n in MEL.get_vector_parameter_names(parent)]
    snames = [str(n) for n in MEL.get_scalar_parameter_names(parent)]
    log.info("Water_Material_River vector params: %s" % vnames)
    log.info("Water_Material_River scalar params: %s" % snames)
    # Parameter names of the Water material are not in C++; matched by keyword at run time.
    # Tea-brown, L* 14-26 overcast (river_spec.md section 5) [starting value]: blue absorbed
    # fastest, little scattering.  # UNVERIFIED (parameter names)
    targets = {"absorption": uu.lin(0.35, 0.55, 1.1), "scattering": uu.lin(0.020, 0.017, 0.010)}
    for n in vnames:
        for key, val in targets.items():
            if n.lower() == key:     # exact: "Foam Scattering" must keep its own value
                MEL.set_material_instance_vector_parameter_value(mi, n, val)
                log.info("MI_RiverWater %s = %s" % (n, val))
    MEL.update_material_instance(mi)
    uu.save(mi)
    return mi


# --------------------------------------------------------------------------- foliage cards

FOLIAGE_DIR = MAT_DIR + "/Foliage"
FOLIAGE_PREFIXES = ("forest_", "vegetation_")
# Phone bare-card albedo per foliage slot (M_FoliageCard PhoneBareAlbedo, default 0.85): one value
# could not serve both, the meadow and bank bushes read black (s45: L15-20 against the desktop's
# 28-35) while the yard's bare fruit trees and the forest's bare birches read pale (s46: L44
# against 29).
PHONE_BARE_ALBEDO = {"meadow_veg_late": 1.0, "bank_veg_late": 1.0, "yard_veg_late": 0.55,
                     "forest_broadleaf_late": 0.6}


def build_foliage_card():
    """Crowns and bushes of the Godot forest/vegetation libraries (forest_crown.gdshader, veg_body).

    Every card's four vertices sit at the tuft centre; UV2 (TEXCOORD_1) carries the corner offset in
    game units (1 = one tile = 800 cm) and the Godot vertex shader spreads it in VIEW space, scaled
    by the instance's horizontal scale, so a card always faces the camera. Without this the cards
    have zero area and only the trunks render (bare black trees). UV2 == 0 is bark.
    """
    mat = new_material("M_FoliageCard")
    uu.set_props(mat, {"blend_mode": unreal.BlendMode.BLEND_MASKED, "two_sided": True,
                       "used_with_instanced_static_meshes": True, "opacity_mask_clip_value": 0.33,
                       "tangent_space_normal": False},
                 log, "M_FoliageCard")
    g = Graph(mat)
    tex = g.node(unreal.MaterialExpressionTextureSampleParameter2D, -1000, parameter_name="Albedo",
                 texture=unreal.load_asset("/Engine/EngineResources/DefaultTexture"), group="Foliage")
    uv1 = g.node(unreal.MaterialExpressionTextureCoordinate, -1400, coordinate_index=1)
    off = g.node(unreal.MaterialExpressionAppendVector, -1200)
    g.link(uv1, off, "A")
    g.link(g.const(0.0), off, "B")
    to_world = g.node(unreal.MaterialExpressionTransform, -1000,
                      transform_source_type=unreal.MaterialVectorCoordTransformSource.TRANSFORMSOURCE_VIEW,
                      transform_type=unreal.MaterialVectorCoordTransform.TRANSFORM_WORLD)
    g.link(off, to_world, "")
    # Instance scale: length of local X in world space (includes the ISM instance transform).
    lx = g.node(unreal.MaterialExpressionTransform, -1000,
                transform_source_type=unreal.MaterialVectorCoordTransformSource.TRANSFORMSOURCE_LOCAL,
                transform_type=unreal.MaterialVectorCoordTransform.TRANSFORM_WORLD)
    g.link(g.const3((1.0, 0.0, 0.0)), lx, "")
    scale = g.node(unreal.MaterialExpressionLength, -800)
    g.link(lx, scale, "")
    unit = g.scalar("CardScale", rc.GLTF_UNIT_CM, "Foliage")
    billboard = g.mul(g.mul(to_world, scale), unit)
    # Tools/unfold_cards.py baked the corner at centre + (u, v, 0) glTF (Unreal's importer drops
    # zero-area triangles); glTF (x, y, z) imports as UE local (x, z, y), so the baked offset is
    # local (u, 0, v) x 800. Remove it (through the instance transform) and add the billboard.
    u_ = g.mask(uv1, r=True)
    v_ = g.mask(uv1, g=True)
    u0 = g.node(unreal.MaterialExpressionAppendVector, -1200)
    g.link(u_, u0, "A")
    g.link(g.const(0.0), u0, "B")
    u0v = g.node(unreal.MaterialExpressionAppendVector, -1200)
    g.link(u0, u0v, "A")
    g.link(v_, u0v, "B")
    baked = g.node(unreal.MaterialExpressionTransform, -1000,
                   transform_source_type=unreal.MaterialVectorCoordTransformSource.TRANSFORMSOURCE_LOCAL,
                   transform_type=unreal.MaterialVectorCoordTransform.TRANSFORM_WORLD)
    g.link(g.mul(u0v, unit), baked, "")
    # Wind sway (one wind with the rain and smoke, fx_niagara.WIND_CM_S, toward the north-east):
    # crowns and reed tufts lean and return gently, each instance in its own phase; trunks stay.
    vcw = g.node(unreal.MaterialExpressionVertexColor, -1400)
    crown_w = g.sat(g.mul(g.sub(g.mask(vcw, r=True), 0.55), 1.0 / 0.45))
    # Card test |u| + |v| > 0, scaled by 2e4. Not dot(UV2, UV2) x 1e8: mobile pixel shaders run in
    # half precision, where 1e8 is +inf (0 x inf made every trunk a card: white trunks on the
    # phone) and the fixed cards' UV2 = (1e-4, 0) squares to 1e-8, which flushes to 0 (the bare
    # bushes and reeds turned into bark: black). 1e-4 x 2e4 = 2 stays inside half range.
    def card_mask():
        return g.sat(g.mul(g.add(g.node_abs(g.mask(uv1, r=True)), g.node_abs(g.mask(uv1, g=True))), 20000.0))
    card_w = card_mask()
    rnd = g.node(unreal.MaterialExpressionPerInstanceRandom, -1400)
    tm = g.node(unreal.MaterialExpressionTime, -1400)
    sine = g.node(unreal.MaterialExpressionSine, -1000, period=1.0)
    g.link(g.add(g.mul(tm, 0.27), g.mul(rnd, 3.0)), sine, "")
    gust = g.add(g.mul(sine, 0.5), 0.5)
    sway = g.mul(g.mul(g.mul(gust, g.scalar("SwayCm", 14.0, "Foliage")), g.mul(scale, 1.0)), g.mul(card_w, g.lerp(0.4, 1.0, crown_w)))
    wpo = g.add(g.sub(billboard, baked), g.mul(g.const3((0.7071, -0.7071, 0.0)), sway))
    g.out(wpo, "MP_WORLD_POSITION_OFFSET")
    # Shading: tufts darker low in the crown (vertex colour R 0.55 bottom .. 1 top), bark darker.
    vc = g.node(unreal.MaterialExpressionVertexColor, -1400)
    crown = g.sat(g.mul(g.sub(g.mask(vc, r=True), 0.55), 1.0 / 0.45))
    is_card = card_mask()
    occ = g.lerp(g.scalar("BarkDark", 0.45, "Foliage"), g.lerp(0.85, 1.0, crown), is_card)
    rgb = g.mask(tex, r=True, g=True, b=True)
    # Per-instance crown tone like Godot's instance data: part of the broadleaf crowns warm rust,
    # part olive-grey, each a little brighter or darker (WarmVariation 0 on conifers).
    # Gate F3: one rust-only tone left the broadleaf forest a uniform dark mass; Godot's late
    # forest mixes orange, ochre and still-green crowns. Per instance: 40 % orange, 30 % ochre,
    # 30 % olive-green; WarmVariation 0 (conifers, reeds) keeps the atlas colour.
    rnd_c = g.node(unreal.MaterialExpressionPerInstanceRandom, -1400)
    to_ochre = g.sat(g.mul(g.sub(rnd_c, 0.4), 50.0))
    to_green = g.sat(g.mul(g.sub(rnd_c, 0.7), 50.0))
    autumn = g.lerp(g.lerp(g.const3((1.45, 0.95, 0.55)), g.const3((1.3, 1.12, 0.62)), to_ochre),
                    g.const3((0.86, 1.1, 0.78)), to_green)
    # Vertex alpha 0 marks the bare twig cards of Tools/bare_veg: a leafless crown has no autumn
    # hue to vary, and the orange/olive tint turned their grey twigs into rust or moss. Not B: the
    # leafy forest crowns carry grey vertex colour (B up to 1), and gating on B dulled them.
    warm = g.mul(g.scalar("WarmVariation", 1.0, "Foliage"), g.mask(vc, r=True, src_output="A"))
    hue = g.lerp(g.const3((1.0, 1.0, 1.0)), autumn, warm)
    frac = g.node(unreal.MaterialExpressionFrac, -1000)
    g.link(g.mul(rnd_c, 7.31), frac, "")
    gain = g.lerp(0.88, 1.14, frac)
    tone = g.lerp(g.const3((1.0, 1.0, 1.0)), g.mul(hue, gain), is_card)
    base = g.mul(g.mul(g.mul(rgb, occ), g.vector("FoliageTint", (1.0, 1.0, 1.0), "Foliage")), tone)
    # Phone only (ES3_1 pin): no Lumen there to shade a tree from inside, so the trees read pale
    # against the ground. Baked per-tree shading instead: the crown darkens toward its inside and
    # bottom (vertex colour R), bark sits in its crown's shade; the same term goes to AO, which on
    # mobile scales the sky light, the key light of the overcast River.
    tree_ao = g.lerp(g.scalar("PhoneBarkShade", 0.6, "Foliage"),
                     g.lerp(g.scalar("PhoneCrownInner", 0.5, "Foliage"), 1.0, crown), is_card)
    # Crown albedo, critic s30: the crowns read pastel and light (p50 47-51 against the desktop's
    # 34-39): about a quarter darker, more so inside and underneath (a 15% desaturation of s30
    # went the wrong way and is gone).
    phone_base = g.mul(base, g.lerp(g.scalar("PhoneBarkAlbedo", 0.75, "Foliage"),
                                    g.lerp(g.scalar("PhoneCrownInnerAlbedo", 0.42, "Foliage"), g.scalar("PhoneCrownAlbedo", 0.72, "Foliage"), crown), is_card))
    # Bare twig cards (vertex alpha 0: leafless trees, bushes, reeds) read pale lilac-grey on the
    # phone (critic s12: reeds L71 against the desktop's 49, bare trees bright): darker, and darker
    # still low in the tuft, where the desktop's Lumen shades the inside of a bush.
    # Since then the crown darkening and the rim darkening below stacked on them too, and the z6
    # bushes went to black silhouettes (s42: L15-20 against the desktop's grey twigs at L45-55):
    # bare cards take neither and their own albedo goes back up. That overshot and lost the dark
    # inside (critic s47: centre L46 against 31, top 75 against 43, mauve under the cool sky):
    # the inside is back at about half, the top held to 0.75, and the lavender cast is warmed out.
    bare = g.mul(is_card, g.sub(1.0, g.mask(vc, r=True, src_output="A")))
    leafy_base = phone_base
    bare_base = g.mul(g.mul(base, g.const3((1.06, 1.0, 0.86))),
                      g.mul(g.scalar("PhoneBareAlbedo", 0.85, "Foliage"),
                            g.lerp(g.scalar("PhoneBareInner", 0.45, "Foliage"), g.scalar("PhoneBareTop", 0.75, "Foliage"), crown)))
    # The pale rim of the cards: the atlas colour beside the leaves is light, and at a distance the
    # mips blend it into the texels just over the clip, which read frosted over the haze and pale
    # and stair-stepped on the reeds (critic s30). Texels near the clip are darkened instead.
    edge = g.sat(g.mul(g.sub(g.mask(tex, r=True, src_output="A"), 0.33), 1.0 / 0.35))
    phone_base = g.lerp(g.mul(leafy_base, g.lerp(0.5, 1.0, edge)), bare_base, bare)
    sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -200)
    g.link(base, sw, "Default")
    g.link(phone_base, sw, "ES3_1")
    fbase, fem = phone_edge_fog(g, sw)
    g.out(fbase, "MP_BASE_COLOR")
    g.out(fem, "MP_EMISSIVE_COLOR")
    sw_ao = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -200)
    g.link(g.const(1.0), sw_ao, "Default")
    g.link(tree_ao, sw_ao, "ES3_1")
    g.out(sw_ao, "MP_AMBIENT_OCCLUSION")
    g.out(g.scalar("Roughness", 0.85, "Foliage"), "MP_ROUGHNESS")
    # Phone: the cards fade out of their clip in the edge fog. Fogged to the haze colour they still
    # stood as blocky grey cut-outs against the real height fog behind them (critic s45, reeds on
    # the far bank at z20): from fog 0.35 to 0.75 the mask drops below the clip (from 0.55 the
    # bushes at the fog edge still went cream, s47).
    a_card = g.mask(tex, r=True, src_output="A")
    sw_m = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -200)
    g.link(a_card, sw_m, "Default")
    g.link(g.mul(a_card, g.sat(g.mul(g.sub(0.75, g.last_edge_fog), 2.5))), sw_m, "ES3_1")
    g.out(sw_m, "MP_OPACITY_MASK")
    # Card normal as in the Godot shader: facing the camera, rounded outward by the corner
    # direction (card_round 0.7) and tilted up (card_up 1.2), so a crown lights like a dome.
    # The imported card normals are horizontal and the back faces of the two-sided cards went black.
    cam = g.node(unreal.MaterialExpressionCameraVectorWS, -1400)
    corner = g.node(unreal.MaterialExpressionNormalize, -800)
    g.link(g.add(to_world, g.const3((0.0, 0.0, 1e-4))), corner, "")
    up = g.const3((0.0, 0.0, 1.0))
    n_card = g.node(unreal.MaterialExpressionNormalize, -600)
    g.link(g.add(g.add(cam, g.mul(corner, 0.7)), g.mul(up, 1.2)), n_card, "")
    vn = g.node(unreal.MaterialExpressionVertexNormalWS, -1400)
    # Two-sided: UE negates the world normal on back faces. The card normal is built to face the
    # camera already, so on a back face it ended up facing away and down: unlit. Lumen filled that
    # in on the desktop; on the phone those cards (the bare twig fans, Tools/bare_veg, whose cards
    # face away from this camera) went black. TwoSidedSign cancels the flip on the phone only.
    tss = g.node(unreal.MaterialExpressionTwoSidedSign, -800)
    nsw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, -400)
    g.link(n_card, nsw, "Default")
    g.link(g.mul(n_card, tss), nsw, "ES3_1")
    g.out(g.lerp(vn, nsw, is_card), "MP_NORMAL")
    compile_or_raise(mat)
    return mat


PHONE_HAZE = (0.105, 0.135, 0.150)          # the phone's haze grey (phone_assets M_PhoneHazeFloor)
PHONE_EXPOSURE_INV = 1.2 * 2.0 ** (11.0 - 3.5)  # fx_materials.SCENE_EXPOSURE_INV


# The phone's edge haze at distance D past the board edge, for a pixel R cm from the camera: the
# ring's own curve (clear to 2.5 tiles, solid by 11.5), and a steeper one (1 to 7 tiles) only far
# from the camera, where the view ray runs long through the ring's haze (critic s22: far props and
# river crisp against it; s30: near off-board crowns frosted by the steep curve alone). Up to 0.97:
# at 0.9 every far shape (the west truss, s35/s37) still stood ~8 L darker than the haze.
EDGE_FOG_HLSL = ("max(smoothstep(2.5 * 800.0, 11.5 * 800.0, D), "
                 "smoothstep(1.0 * 800.0, 7.0 * 800.0, D) * smoothstep(12000.0, 30000.0, R))")


def phone_edge_fog(g, base, emissive=None, x=-300):
    """Phone (ES3_1) only: the ring haze past the board edge. The local fog volumes of the ring do
    not reach the phone's opaque props and trees, which stood as coloured blobs over the hazy skirt
    (critic, final2 at ~40 s). A curve steeper than the ring's own (river_common.ring_fog_volumes:
    clear to 2.5 tiles out, solid by 11.5), steeper far from the camera (EDGE_FOG_HLSL); it fades
    base colour to black and the emissive to the haze grey.
    Returns (base colour, emissive), each a FeatureLevelSwitch with the desktop pin untouched."""
    bx0, by0, bx1, by1 = rc.BOARD_EXTENT_CM
    fog = custom(g, "PhoneEdgeFog", (
        "float2 o = max(float2(%.1f, %.1f) - WP.xy, WP.xy - float2(%.1f, %.1f));\n"
        "float D = length(max(o, 0.0));\n"
        "float R = length(WP - C);\n"
        "return " + EDGE_FOG_HLSL + " * 0.97;") % (bx0, by0, bx1, by1),
        "CMOT_FLOAT1", [("WP", g.node(unreal.MaterialExpressionWorldPosition, x - 300)),
                        ("C", g.node(unreal.MaterialExpressionCameraPositionWS, x - 300))], x=x)
    # Per instance: the far west truss lost its chords in the full haze (critic s52, p5-p95 spread
    # 6 against the desktop's 14); phone_map gives that bridge instances at 0.5.
    fog = g.mul(fog, g.scalar("PhoneEdgeFogScale", 1.0, "Phone"))
    g.last_edge_fog = fog          # for a caller that fades its opacity mask with the fog too
    em0 = emissive if emissive is not None else g.const3((0.0, 0.0, 0.0))
    haze = g.mul(g.mul(g.const3(PHONE_HAZE), PHONE_EXPOSURE_INV), fog)
    out = []
    for desk, mob in ((base, g.mul(base, g.sub(1.0, fog))), (em0, g.add(em0, haze))):
        sw = g.node(unreal.MaterialExpressionFeatureLevelSwitch, x + 100)
        g.link(desk, sw, "Default")
        g.link(mob, sw, "ES3_1")
        out.append(sw)
    return out[0], out[1]


def build_foliage_shade():
    """Soft shading blob under a plant (veg_shade.gdshader): black, alpha = vertex R x atlas alpha."""
    mat = new_material("M_FoliageShade")
    uu.set_props(mat, {"blend_mode": unreal.BlendMode.BLEND_TRANSLUCENT,
                       "shading_model": unreal.MaterialShadingModel.MSM_UNLIT, "two_sided": True,
                       "used_with_instanced_static_meshes": True}, log, "M_FoliageShade")
    g = Graph(mat)
    tex = g.node(unreal.MaterialExpressionTextureSampleParameter2D, -1000, parameter_name="Albedo",
                 texture=unreal.load_asset("/Engine/EngineResources/DefaultTexture"), group="Foliage")
    vc = g.node(unreal.MaterialExpressionVertexColor, -1000)
    g.out(g.const3((0.0, 0.0, 0.0)), "MP_EMISSIVE_COLOR")
    g.out(g.mul(g.mask(vc, r=True), g.mask(tex, r=True, src_output="A")), "MP_OPACITY")
    compile_or_raise(mat)
    return mat


def _albedo_of(mi):
    for pname in ("Albedo", "BaseColorTexture"):
        try:
            t = MEL.get_material_instance_texture_parameter_value(mi, pname)
        except Exception:  # noqa: BLE001
            t = None
        if t is not None:
            return t
    return None


def assign_foliage_materials(card, shade):
    """Point every slot of the forest/vegetation library meshes at a card or shade instance."""
    path = os.path.join(rc.STATE_DIR, "asset_map.json")
    if not os.path.isfile(path):
        log.warn("asset_map.json missing; foliage materials not assigned")
        return
    amap = rc.load_json(path)
    uu.ensure_dir(FOLIAGE_DIR)
    made, meshes = {}, 0
    for key, rec in sorted(amap["assets"].items()):
        if not key.startswith(FOLIAGE_PREFIXES):
            continue
        for mpath in rec["meshes"].values():
            mesh = unreal.load_asset(mpath)
            changed = False
            for i, slot in enumerate(mesh.static_materials):
                src = slot.get_editor_property("material_interface")
                if src is None:
                    continue
                slot_name = str(slot.material_slot_name)
                parent = shade if "shade" in slot_name.lower() else card
                tex = _albedo_of(src)
                if tex is None:
                    log.warn("%s slot %s: no albedo texture" % (mpath, slot_name))
                    continue
                mi_name = "MI_" + slot_name
                mi = made.get(mi_name)
                if mi is None:
                    mi, _ = uu.create_asset(mi_name, FOLIAGE_DIR, unreal.MaterialInstanceConstant,
                                            unreal.MaterialInstanceConstantFactoryNew())
                    MEL.set_material_instance_parent(mi, parent)
                    MEL.set_material_instance_texture_parameter_value(mi, "Albedo", tex)
                    # Warm tone variation is for tree crowns only: on reeds and bank bushes it
                    # turned whole clumps orange.
                    if parent == card and ("conifer" in key or key.startswith("vegetation_")):
                        MEL.set_material_instance_scalar_parameter_value(mi, "WarmVariation", 0.0)
                    if parent == card and "conifer" in key:
                        # The spruce atlas under the cool sky read blue-teal (gate F3).
                        MEL.set_material_instance_vector_parameter_value(
                            mi, "FoliageTint", unreal.LinearColor(0.95, 1.05, 0.8, 1.0))
                    if parent == card and key.startswith("vegetation_"):
                        MEL.set_material_instance_scalar_parameter_value(mi, "SwayCm", 20.0)
                    bare_alb = PHONE_BARE_ALBEDO.get(slot_name)
                    if parent == card and bare_alb is not None:
                        MEL.set_material_instance_scalar_parameter_value(mi, "PhoneBareAlbedo", bare_alb)
                    MEL.update_material_instance(mi)
                    uu.save(mi)
                    made[mi_name] = mi
                if src != mi:
                    mesh.set_material(i, mi)
                    changed = True
            if changed:
                uu.save(mesh)
                meshes += 1
    log.info("foliage: %d instances %s, %d meshes reassigned" % (len(made), sorted(made), meshes))


# --------------------------------------------------------------------------- units

def build_unit_material():
    """Units: the GLBs carry COLOR_0 as a data mask (mostly black; green/blue marks), which the
    Interchange glTF material multiplies into the base colour per the glTF spec, so every unit
    rendered black. Godot does not use it as albedo; this material ignores vertex colour."""
    mat = new_material("M_Unit")
    g = Graph(mat)
    def tp(name, sampler):
        e = g.node(unreal.MaterialExpressionTextureSampleParameter2D, -1000, parameter_name=name,
                   texture=unreal.load_asset(UNIT_DEFAULT_TEX[name]), group="Unit")
        uu.set_props(e, {"sampler_type": getattr(unreal.MaterialSamplerType, sampler)}, log, name)
        return e
    bc = tp("BaseColorTex", "SAMPLERTYPE_COLOR")
    orm = tp("ORMTex", "SAMPLERTYPE_LINEAR_COLOR")
    nm = tp("NormalTex", "SAMPLERTYPE_NORMAL")
    # Tint / RoughnessScale: the burnt wreck instance (build_level.build_wreck) chars the hull.
    g.out(g.mul(bc, g.vector("Tint", (1.0, 1.0, 1.0), "Unit")), "MP_BASE_COLOR")
    g.out(g.mul(g.mask(orm, g=True), g.scalar("RoughnessScale", 1.0, "Unit")), "MP_ROUGHNESS")
    g.out(g.mask(orm, b=True), "MP_METALLIC")
    g.out(nm, "MP_NORMAL")
    compile_or_raise(mat)
    return mat


UNIT_DEFAULT_TEX = {
    "BaseColorTex": "/Game/Imported/Units/units_set1_medium_tank/medium_tank/Textures/albedo",
    "ORMTex": "/Game/Imported/Units/units_set1_medium_tank/medium_tank/Textures/orm",
    "NormalTex": "/Game/Imported/Units/units_set1_medium_tank/medium_tank/Textures/normal",
}
GLTF_TEX_PARAM = {"BaseColorTex": "BaseColorTexture", "ORMTex": "MetallicRoughnessTexture",
                  "NormalTex": "NormalTexture"}


def assign_unit_materials(parent):
    amap = rc.load_json(os.path.join(rc.STATE_DIR, "asset_map.json"))
    unit_dir = MAT_DIR + "/Units"
    uu.ensure_dir(unit_dir)
    n = 0
    for key, rec in sorted(amap["assets"].items()):
        if not key.startswith("units_"):
            continue
        for mpath in rec["meshes"].values():
            mesh = unreal.load_asset(mpath)
            for i, slot in enumerate(mesh.static_materials):
                src = slot.get_editor_property("material_interface")
                if src is None:
                    continue
                mi_name = "MI_" + key
                mi, _ = uu.create_asset(mi_name, unit_dir, unreal.MaterialInstanceConstant,
                                        unreal.MaterialInstanceConstantFactoryNew())
                if src == mi:
                    continue
                MEL.set_material_instance_parent(mi, parent)
                for mine, theirs in GLTF_TEX_PARAM.items():
                    try:
                        t = MEL.get_material_instance_texture_parameter_value(src, theirs)
                    except Exception:  # noqa: BLE001
                        t = None
                    if t is not None and "/InterchangeAssets/" not in t.get_path_name():
                        MEL.set_material_instance_texture_parameter_value(mi, mine, t)
                MEL.update_material_instance(mi)
                uu.save(mi)
                mesh.set_material(i, mi)
                uu.save(mesh)
                n += 1
    log.info("units: %d slots now use M_Unit instances" % n)


# --------------------------------------------------------------------------- river surface

def build_river_surface():
    """Opaque, glossy, tea-brown turbid river surface for the spline-mesh ribbon in build_level.

    The Water plugin's WaterBodyRiver builds its water-mesh tiles here (r.Water.WaterMesh.ShowTileBounds
    draws them along the river) but draws no pixels in this 5.9 Linux/Vulkan editor, with the plugin
    river material or ours; a single-layer-water test plane does draw. Until that is solved the
    visible surface is this ribbon: Lumen reflects the overcast sky in it like Godot's water.
    """
    mat = new_material("M_RiverSurface")
    uu.set_props(mat, {"used_with_spline_meshes": True}, log, "M_RiverSurface")
    g = Graph(mat)
    g.out(g.vector("WaterColor", (0.045, 0.05, 0.05), "Water"), "MP_BASE_COLOR")
    g.out(g.scalar("Roughness", 0.12, "Water"), "MP_ROUGHNESS")
    g.out(g.scalar("Specular", 0.5, "Water"), "MP_SPECULAR")
    # Swell from Godot's two water normal maps scrolling against each other (a cosine-sum swell
    # repeats every ~5 m and reads as a diamond lattice), plus rain rings (brief 4 #9).
    import fx_materials
    fx_materials.log = log
    fx_materials.import_water_normals()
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
    g.link(ripple_normal(g, broad=0.0, rings=0.4), comb, "R")
    # 0.22 read as a choppy, wind-whipped river (gate F8): half that, calm and rain-dimpled.
    g.link(g.scalar("SwellStrength", 0.11, "Water"), comb, "S")
    g.out(comb, "MP_NORMAL")
    compile_or_raise(mat)
    return mat


# --------------------------------------------------------------------------- entry points

REQUIRED = ["M_RiverLandscape", "MF_WetSurface", "M_PropWet", "M_RoadRibbon", "MI_Road_Asphalt",
            "MI_Road_Dirt", "M_HazeSkirt", "M_BoardBorder", "M_FoliageCard", "M_FoliageShade",
            "M_RiverSurface", "M_Unit"]


def all_present():
    return all(uu.eal().does_asset_exist(MAT_DIR + "/" + n) for n in REQUIRED)


def ensure_all(log_=None, force=False):
    global log
    own_log = log_ is None
    log = log_ or uu.make_log("materials")
    try:
        if all_present() and not force:
            log.info("materials present; skipping (force=True or RIVER_FORCE_MATERIALS=1 rebuilds)")
            return
        uu.ensure_dir(MAT_DIR)
        tmap = texture_map()
        if os.environ.get("RIVER_MATERIALS_ONLY") == "foliage":
            build_foliage_card()
            return
        build_landscape_material(tmap)
        if os.environ.get("RIVER_MATERIALS_ONLY") == "landscape":
            return
        mf = build_wet_function()
        build_prop_material(tmap, mf)
        build_road_material(tmap, mf)
        build_unlit("M_HazeSkirt", "HazeColor", rc.HAZE_COLOR_LINEAR)
        build_border_decal()
        build_water_instance()
        assign_foliage_materials(build_foliage_card(), build_foliage_shade())
        assign_unit_materials(build_unit_material())
        build_river_surface()
        import fx_materials
        fx_materials.build_all(log, Graph, tmap)
    finally:
        if own_log:
            log.close()


if __name__ == "__main__" or os.environ.get("RIVER_RUN_MATERIALS") == "1":
    ensure_all(force=os.environ.get("RIVER_FORCE_MATERIALS", "1") == "1")
    if os.environ.get("RIVER_QUIT") == "1":
        unreal.SystemLibrary.quit_editor()
