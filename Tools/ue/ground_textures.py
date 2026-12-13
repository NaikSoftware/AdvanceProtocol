"""Import the ground textures the landscape material draws fields and roads with.

  * Godot's own top-down macro textures (512 px, alpha = height) for meadow, plough, dirt track
    and asphalt, plus the field and road detail normals. They are what makes Godot's meadow read
    as tussocks and straw and its plough as furrows with clods; the CC0 close-up sets tinted down
    to olive read as flat blotches from the game camera. Copied from the Godot repo (read-only)
    to SourceAssets/godot_terrain/ first.
  * Tools/out/road_field.png and plough_cells.png from Tools/gen_ground_fields.py: data, linear,
    uncompressed (road_field keeps 16 bits as RGBA16F).

Run in the editor: python3 Tools/ue/run_in_editor.py ground_textures.py
"""
import os
import shutil
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import river_common as rc  # noqa: E402
import ue_util as uu       # noqa: E402

log = rc.Log("ground_textures", unreal.log, unreal.log_warning, unreal.log_error)
GODOT_TERRAIN = "/home/naik/Dev/AdvanceProtocol/assets/terrain"
SRC_DIR = os.path.join(rc.SOURCE_ASSETS_DIR, "godot_terrain")
DEST = "/Game/Textures/Ground"
TCS = unreal.TextureCompressionSettings

# asset name -> (source file, sRGB, compression, flip green, filter, address clamp, mips)
GODOT = {
    "T_G_Field0": ("macro/field_albedo_0.png", True, "TC_BC7", False),
    "T_G_Field1": ("macro/field_albedo_1.png", True, "TC_BC7", False),
    "T_G_Plough": ("macro/ploughed_albedo_0.png", True, "TC_BC7", False),
    "T_G_Dirt": ("macro/dirt_albedo_0.png", True, "TC_BC7", False),
    "T_G_Road": ("macro/road_albedo_0.png", True, "TC_BC7", False),
    "T_G_Marsh": ("macro/marsh_albedo_0.png", True, "TC_BC7", False),
    "T_G_FieldN": ("field_normal.png", False, "TC_NORMALMAP", True),
    "T_G_FieldDetail": ("field_albedo.png", True, "TC_BC7", False),
    "T_G_RoadN": ("road_normal.png", False, "TC_NORMALMAP", True),
}
DATA = {
    "T_RoadField": ("road_field.png", "TC_HDR", unreal.TextureFilter.TF_BILINEAR, True),
    "T_PloughCells": ("plough_cells.png", "TC_VECTOR_DISPLACEMENTMAP", unreal.TextureFilter.TF_NEAREST, False),
}


def _import(src, name):
    task = unreal.AssetImportTask()
    task.set_editor_property("filename", src)
    task.set_editor_property("destination_path", DEST)
    task.set_editor_property("destination_name", name)
    task.set_editor_property("replace_existing", True)
    task.set_editor_property("automated", True)
    task.set_editor_property("save", False)
    uu.asset_tools().import_asset_tasks([task])
    tex = unreal.load_asset(DEST + "/" + name)
    if tex is None:
        raise RuntimeError("import failed: %s" % src)
    return tex


def main():
    os.makedirs(SRC_DIR, exist_ok=True)
    for name, (rel, srgb, comp, flip) in GODOT.items():
        src = os.path.join(SRC_DIR, os.path.basename(rel).replace(".png", "") + ("_macro" if rel.startswith("macro/") else "") + ".png")
        shutil.copyfile(os.path.join(GODOT_TERRAIN, rel), src)
        tex = _import(src, name)
        uu.set_props(tex, {"srgb": srgb, "compression_settings": getattr(TCS, comp),
                           "flip_green_channel": flip, "virtual_texture_streaming": False,
                           "never_stream": True}, log, name)
        uu.save(tex)
        log.info("imported %s <- %s" % (name, rel))
    for name, (fname, comp, filt, mips) in DATA.items():
        tex = _import(rc.gen_path(fname), name)
        props = {"srgb": False, "compression_settings": getattr(TCS, comp), "filter": filt,
                 "address_x": unreal.TextureAddress.TA_CLAMP, "address_y": unreal.TextureAddress.TA_CLAMP,
                 "virtual_texture_streaming": False, "never_stream": True}
        if not mips:
            props["mip_gen_settings"] = unreal.TextureMipGenSettings.TMGS_NO_MIPMAPS
        uu.set_props(tex, props, log, name)
        uu.save(tex)
        log.info("imported %s <- %s" % (name, fname))


try:
    main()
finally:
    log.close()
