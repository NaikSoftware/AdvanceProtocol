"""Import the River prototype's meshes and CC0 textures into RiverProto.

Run inside the editor (full editor preferred; a commandlet also works for imports):
    UnrealEditor RiverProto.uproject -ExecutePythonScript=/abs/Tools/ue/import_assets.py
    UnrealEditor-Cmd RiverProto.uproject -run=pythonscript -script=/abs/Tools/ue/import_assets.py -unattended
or through Python remote execution (MODE_EXEC_FILE).

What it does (idempotent: existing assets are kept unless RIVER_FORCE_REIMPORT=1):
  1. Builds three Interchange glTF pipeline assets under /Game/Imported/Pipelines
     (combined + Nanite, combined without Nanite, per-node library without Nanite),
     all with ImportOffsetUniformScale = 8 (1 glTF unit = 1 tile = 800 uu).
  2. Imports every GLB referenced by Tools/out/placements.json `assets`, straight from
     the read-only Godot repo (loose sibling textures resolve by filename), into
     /Game/Imported/<Category>/<asset_key>/.
  3. Verifies the glTF->UE axis on the medium tank's bounding box and writes the
     yaw correction and any residual scale to Tools/ue/state/asset_map.json.
  4. Imports the CC0 textures listed in SourceAssets/manifest.json (kind == texture)
     into /Game/Textures/<set>/ with correct sRGB / compression / green flip, and writes
     Tools/ue/state/texture_map.json for materials.py.
Optional: RIVER_IMPORT_CC0_MODELS=1 also imports the Poly Haven glTF models (huge, opt-in).
Optional: RIVER_QUIT=1 quits the editor when done.
"""

import json
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import river_common as rc  # noqa: E402
import ue_util as uu       # noqa: E402

if os.path.dirname(_HERE) not in sys.path:
    sys.path.insert(0, os.path.dirname(_HERE))
import unfold_cards        # noqa: E402

FORCE = os.environ.get("RIVER_FORCE_REIMPORT") == "1"
# Reimport only the GLB meshes (textures kept): the first run left the meshes' materials unsaved.
FORCE_MESHES = FORCE or os.environ.get("RIVER_FORCE_MESHES") == "1"
ONLY = set(filter(None, os.environ.get("RIVER_IMPORT_ONLY", "").split(",")))   # asset keys
PIPE_DIR = rc.CONTENT_IMPORTED + "/Pipelines"
BARE_DIR = os.path.join(os.path.dirname(_HERE), "out", "glb_bare")
SRC_GLTF_ASSETS_PIPE = "/Interchange/Pipelines/DefaultGLTFAssetsPipeline"   # from BaseEngine.ini stack
SRC_GLTF_PIPE = "/Interchange/Pipelines/DefaultGLTFPipeline.DefaultGLTFPipeline"

PIPELINES = {
    # name: (combine_all, nanite)
    "PL_Glb_Combined_Nanite": (True, True),
    "PL_Glb_Combined_NoNanite": (True, False),
    "PL_Glb_Library": (False, False),
}

log = uu.make_log("import_assets")


# --------------------------------------------------------------------------- pipelines

def ensure_pipelines():
    uu.ensure_dir(PIPE_DIR)
    out = {}
    for name, (combine_all, nanite) in PIPELINES.items():
        path = PIPE_DIR + "/" + name
        pipe = uu.load(path)
        if pipe is None:
            pipe = uu.eal().duplicate_asset(SRC_GLTF_ASSETS_PIPE, path)
            if pipe is None:
                raise RuntimeError("could not duplicate %s (is the Interchange plugin enabled?)"
                                   % SRC_GLTF_ASSETS_PIPE)
            log.info("created pipeline %s" % path)
        # UInterchangeGenericAssetsPipeline properties (read in InterchangeGenericAssetsPipeline.h).
        # Python names are derived (b-prefix dropped, snake_case); set_props logs a wrong one.  # UNVERIFIED
        uu.set_props(pipe, {"import_offset_uniform_scale": 8.0,
                            "import_offset_rotation": unreal.Rotator(0, 0, 0)}, log, name)
        mesh = uu.get_prop(pipe, "mesh_pipeline")
        common = uu.get_prop(pipe, "common_meshes_properties")
        if mesh is not None:
            uu.set_props(mesh, {
                "import_static_meshes": True,
                "import_skeletal_meshes": False,
                "build_nanite": nanite,
                "combine_static_meshes_behavior": (
                    unreal.InterchangeCombineStaticMeshesBehavior.ALL if combine_all
                    else unreal.InterchangeCombineStaticMeshesBehavior.DO_NOT_COMBINE),
                "collision": False,
            }, log, name + ".mesh_pipeline")
        else:
            log.warn("%s has no mesh_pipeline subobject" % name)
        if common is not None:
            uu.set_props(common, {
                "force_all_mesh_as_type": unreal.InterchangeForceMeshType.IFMT_STATIC_MESH,
                "bake_meshes": True,
            }, log, name + ".common_meshes_properties")
        uu.save(pipe)
        out[name] = path + "." + name
    return out


# --------------------------------------------------------------------------- mesh import

def static_meshes_in(folder):
    meshes = {}
    for p in uu.eal().list_assets(folder, recursive=True, include_folder=False):
        obj_path = p.split(".")[0]
        obj = unreal.load_asset(obj_path)
        if isinstance(obj, unreal.StaticMesh):
            meshes[obj_path.rsplit("/", 1)[-1]] = obj_path
    return meshes


def interchange_import(src_file, dest_folder, pipeline_paths):
    mgr = unreal.InterchangeManager.get_interchange_manager_scripted()
    source = unreal.InterchangeManager.create_source_data(src_file)
    params = unreal.ImportAssetParameters()
    params.is_automated = True
    params.replace_existing = True
    params.override_pipelines = [unreal.SoftObjectPath(p) for p in pipeline_paths]  # UNVERIFIED (Python attr name)
    result = mgr.import_asset(dest_folder, source, params)
    # bool + one out param: Python returns None on failure, the out array on success (PyGenUtil PackReturnValues).
    ok = result is not None
    objs = list(result or [])
    return ok, objs


def bbox_of(mesh):
    box = mesh.get_bounding_box()
    return ([box.min.x, box.min.y, box.min.z], [box.max.x, box.max.y, box.max.z])


def set_nanite(mesh, enabled):
    sme = unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)
    settings = sme.get_nanite_settings(mesh)
    if bool(settings.enabled) != bool(enabled):
        settings.enabled = bool(enabled)
        sme.set_nanite_settings(mesh, settings, True)
        return True
    return False


def import_meshes(placements, pipes, state):
    # Plus the comparison build's substitutes that the generator never places (river_common.EXTRA_ASSETS).
    assets = dict(placements["assets"], **rc.EXTRA_ASSETS)
    used = sorted({it["asset"] for it in placements["items"]})
    missing_keys = [k for k in used if k not in assets]
    if missing_keys:
        log.error("placements items reference unknown asset keys: %s" % missing_keys)
    state.setdefault("assets", {})
    for key in sorted(assets):
        entry = assets[key]
        src = os.path.join(rc.GODOT_REPO, entry["path"])
        dest = "%s/%s/%s" % (rc.CONTENT_IMPORTED, rc.asset_category(key), key)
        if ONLY and key not in ONLY:
            continue
        prev = state["assets"].get(key)
        if prev and not FORCE_MESHES and all(uu.eal().does_asset_exist(p) for p in prev["meshes"].values()):
            log.info("skip %s (already imported, %d meshes)" % (key, len(prev["meshes"])))
            continue
        # Tools/bare_veg/build.py rebuilds the bare bushes and bare crowns of these libraries
        # (fixed twig-fan cards instead of camera-facing berry/branch cards); prefer its copy.
        bare = os.path.join(BARE_DIR, os.path.basename(src))
        from_bare = os.path.isfile(bare)
        if from_bare:
            src = bare
        if not os.path.isfile(src):
            log.error("missing source GLB for %s: %s" % (key, src))
            continue
        if key.startswith(("forest_", "vegetation_")):
            # Card corners collapsed at the tuft centre are dropped by the importer as degenerate:
            # import an unfolded copy instead (Tools/unfold_cards.py, M_FoliageCard undoes it).
            src = unfold_cards.unfold(src)[0]
            log.info("  unfolded foliage cards -> %s" % src)
        library = rc.is_library_asset(key)
        nanite = rc.wants_nanite(key)
        pipe = pipes["PL_Glb_Library"] if library else (
            pipes["PL_Glb_Combined_Nanite"] if nanite else pipes["PL_Glb_Combined_NoNanite"])
        log.info("import %s <- %s (library=%s nanite=%s)" % (key, src, library, nanite))
        ok, objs = interchange_import(src, dest, [pipe, rc_gltf_pipe()])
        if not ok:
            log.error("Interchange import failed for %s" % key)
            continue
        # Interchange leaves the materials and textures it creates unsaved (dirty packages); only
        # saving the meshes below lost them on the next editor start and every mesh came back
        # with empty material slots. Save the whole destination folder.
        uu.eal().save_directory(dest, only_if_is_dirty=False, recursive=True)
        meshes = static_meshes_in(dest)
        if not meshes:
            log.error("no StaticMesh produced for %s (objects=%s)" % (key, [o.get_name() for o in objs]))
            continue
        rec = {"source": src, "folder": dest, "library": library, "nanite": nanite,
               "meshes": meshes, "bbox": {}}
        for name, path in meshes.items():
            m = unreal.load_asset(path)
            if set_nanite(m, nanite):
                log.info("  nanite=%s forced on %s" % (nanite, name))
            rec["bbox"][name] = bbox_of(m)
            uu.save(path)
        state["assets"][key] = rec
        log.info("  -> %d static meshes in %s" % (len(meshes), dest))
        if from_bare:
            reimport_atlas(dest, os.path.splitext(bare)[0] + ".png")


ATLAS_PROPS = ("srgb", "compression_settings", "lod_group", "mip_gen_settings", "filter",
               "virtual_texture_streaming", "never_stream", "address_x", "address_y")


def reimport_atlas(dest, png):
    """Interchange keeps the atlas Texture2D it made on the first import and never reads the new
    PNG next to a re-imported GLB, so the rebuilt meshes came in with the old sprites. Re-import
    the texture itself from the bare_veg PNG, keeping its settings."""
    name = os.path.splitext(os.path.basename(png))[0] + "_png"
    tex_path = None
    for p in uu.eal().list_assets(dest, recursive=True, include_folder=False):
        if p.split(".")[0].rsplit("/", 1)[-1] == name:
            tex_path = p.split(".")[0]
    if tex_path is None:
        log.error("no atlas texture %s under %s" % (name, dest))
        return
    tex = unreal.load_asset(tex_path)
    keep = {}
    for k in ATLAS_PROPS:
        try:
            keep[k] = tex.get_editor_property(k)
        except Exception:  # noqa: BLE001
            pass
    task = unreal.AssetImportTask()
    task.set_editor_property("filename", png)
    task.set_editor_property("destination_path", tex_path.rsplit("/", 1)[0])
    task.set_editor_property("destination_name", name)
    task.set_editor_property("replace_existing", True)
    task.set_editor_property("automated", True)
    task.set_editor_property("save", False)
    uu.asset_tools().import_asset_tasks([task])
    tex = unreal.load_asset(tex_path)
    uu.set_props(tex, keep, log, name)
    uu.save(tex_path)
    log.info("  atlas %s <- %s" % (tex_path, png))


def rc_gltf_pipe():
    return SRC_GLTF_PIPE


# --------------------------------------------------------------------------- axis check

def resolve_axes(placements, state):
    """Derive yaw correction and residual scale from the medium tank's bbox.

    Source facts: GLTF::ConvertVec3 maps glTF (x, y, z) -> UE (x, z, y), so the model
    front (glTF -Z) should land on UE -Y, and a +90 yaw turns it onto +X, which is what
    placements.json assumes. The tank's gun overhangs the nose (glTF z min -0.61 vs
    max +0.40), so the nose is the far end of the long axis.
    """
    tank_key = next((k for k in sorted(state["assets"]) if k.endswith("medium_tank")), None)
    if tank_key is None:
        raise RuntimeError("no medium_tank imported; cannot verify axes")
    rec = state["assets"][tank_key]
    (mn, mx) = next(iter(rec["bbox"].values()))
    ext = [mx[i] - mn[i] for i in range(3)]
    long_axis = 0 if ext[0] >= ext[1] else 1
    nose_positive = abs(mx[long_axis]) > abs(mn[long_axis])
    if long_axis == 1:
        yaw = -90.0 if nose_positive else 90.0
    else:
        yaw = 0.0 if nose_positive else 180.0
    expect_len = placements["assets"][tank_key]["bbox_tiles"][2] * rc.GLTF_UNIT_CM
    ratio = expect_len / max(ext[long_axis], 1e-3)
    extra_scale = 1.0 if 0.8 < ratio < 1.25 else round(ratio, 3)
    log.info("axis check on %s: extent=%s long_axis=%s nose_positive=%s -> yaw_offset %.0f; "
             "length %.1f cm vs expected %.1f cm -> extra_scale %.3f"
             % (tank_key, [round(e, 1) for e in ext], "XY"[long_axis], nose_positive, yaw,
                ext[long_axis], expect_len, extra_scale))
    if long_axis != 1 or yaw != 90.0:
        log.warn("axis differs from the source-derived expectation (long axis Y, nose -Y, yaw +90); "
                 "using the measured value")
    if extra_scale != 1.0:
        log.warn("ImportOffsetUniformScale did not land as expected; build_level will scale actors by %.3f"
                 % extra_scale)
    offsets = {"_default": yaw}
    for key, entry in placements["assets"].items():
        if rc.long_axis_is_gltf_x(entry):
            # glTF +X is the front rotated +90 yaw in UE, so this asset needs 90 less.
            offsets[key] = yaw - 90.0
    state["yaw_offsets"] = offsets
    state["extra_scale"] = extra_scale

    # Per-asset size sanity check (combined meshes only).
    for key, rec in state["assets"].items():
        if rec["library"] or key not in placements["assets"]:
            continue
        bt = placements["assets"][key].get("bbox_tiles") or [0, 0, 0]
        (mn, mx) = next(iter(rec["bbox"].values()))
        got = sorted([mx[0] - mn[0], mx[1] - mn[1]])
        want = sorted([bt[0] * rc.GLTF_UNIT_CM / extra_scale, bt[2] * rc.GLTF_UNIT_CM / extra_scale])
        if want[1] > 1 and abs(got[1] - want[1]) > 0.15 * want[1] + 5:
            log.warn("size mismatch %s: footprint %s cm vs bbox_tiles %s cm" %
                     (key, [round(g) for g in got], [round(w) for w in want]))


# --------------------------------------------------------------------------- textures

TEX_SETTINGS = {
    # role: (srgb, compression, flip_green)
    "albedo": (True, "TC_DEFAULT", False),
    "normal_gl": (False, "TC_NORMALMAP", True),     # Poly Haven nor_gl: OpenGL +Y -> flip for UE
    "normal_dx": (False, "TC_NORMALMAP", False),    # ambientCG NormalDX
    "arm": (False, "TC_MASKS", False),              # R=AO G=Rough B=Metal
    "rough": (False, "TC_GRAYSCALE", False),
    "height": (False, "TC_GRAYSCALE", False),
    "ao": (False, "TC_GRAYSCALE", False),
}


def import_textures(state):
    tex_state = {}
    for entry in rc.load_manifest():
        if entry.get("kind") != "texture":
            continue
        name = entry["name"]
        folder = "%s/%s" % (rc.CONTENT_TEXTURES, name)
        rec = {"tile_m": rc.texture_tile_m(entry), "roles": {}}
        if entry.get("real_world_size_m") in (None, 0, 0.0):
            log.warn("%s has no real_world_size_m; tiling defaults to %.1f m" % (name, rec["tile_m"]))
        for f in entry["files"]:
            role = rc.classify_texture_file(f)
            if role is None or role in rec["roles"]:
                continue
            src = os.path.join(rc.SOURCE_ASSETS_DIR, entry["dir"], f)
            if not os.path.isfile(src):
                log.warn("missing texture file %s" % src)
                continue
            asset_name = rc.texture_asset_name(name, role)
            path = folder + "/" + asset_name
            if not uu.eal().does_asset_exist(path) or FORCE:
                task = unreal.AssetImportTask()
                task.set_editor_property("filename", src)
                task.set_editor_property("destination_path", folder)
                task.set_editor_property("destination_name", asset_name)
                task.set_editor_property("replace_existing", True)
                task.set_editor_property("automated", True)
                task.set_editor_property("save", False)
                uu.asset_tools().import_asset_tasks([task])
                if not uu.eal().does_asset_exist(path):
                    log.error("texture import failed: %s -> %s" % (src, path))
                    continue
                log.info("imported %s" % path)
            tex = unreal.load_asset(path)
            srgb, comp, flip = TEX_SETTINGS[role]
            uu.set_props(tex, {
                "srgb": srgb,
                "compression_settings": getattr(unreal.TextureCompressionSettings, comp),
                "flip_green_channel": flip,
                "virtual_texture_streaming": False,   # keep plain samplers in the landscape material
            }, log, asset_name)
            uu.save(path)
            rec["roles"][role] = path
        if "normal_gl" in rec["roles"] and "normal_dx" not in rec["roles"]:
            rec["roles"]["normal"] = rec["roles"]["normal_gl"]
        elif "normal_dx" in rec["roles"]:
            rec["roles"]["normal"] = rec["roles"]["normal_dx"]
        tex_state[name] = rec
    return tex_state


def import_cc0_models(pipes, state):
    for entry in rc.load_manifest():
        if entry.get("kind") != "model":
            continue
        gltf = next((f for f in entry["files"] if f.endswith(".gltf")), None)
        if not gltf:
            continue
        key = "cc0_" + entry["name"]
        dest = "%s/CC0/%s" % (rc.CONTENT_IMPORTED, entry["name"])
        if key in state["assets"] and not FORCE:
            continue
        src = os.path.join(rc.SOURCE_ASSETS_DIR, entry["dir"], gltf)
        log.info("import CC0 model %s (may need a lot of RAM)" % src)
        ok, _ = interchange_import(src, dest, [pipes["PL_Glb_Combined_Nanite"], rc_gltf_pipe()])
        meshes = static_meshes_in(dest)
        if not ok or not meshes:
            log.error("CC0 model import failed: %s" % src)
            continue
        state["assets"][key] = {"source": src, "folder": dest, "library": False, "nanite": True,
                                "meshes": meshes, "bbox": {}}


# --------------------------------------------------------------------------- main

def write_json(name, data):
    os.makedirs(rc.STATE_DIR, exist_ok=True)
    path = os.path.join(rc.STATE_DIR, name)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=1, sort_keys=True)
    log.info("wrote %s" % path)


def main():
    rc.check_generator_outputs()
    placements = rc.load_placements()
    state_path = os.path.join(rc.STATE_DIR, "asset_map.json")
    state = rc.load_json(state_path) if os.path.isfile(state_path) else {}
    pipes = ensure_pipelines()
    import_meshes(placements, pipes, state)
    if os.environ.get("RIVER_IMPORT_CC0_MODELS") == "1":
        import_cc0_models(pipes, state)
    resolve_axes(placements, state)
    write_json("asset_map.json", state)
    write_json("texture_map.json", import_textures(state))


try:
    main()
except Exception as exc:  # noqa: BLE001
    log.error("import_assets failed: %r" % (exc,))
    raise
finally:
    log.close()
    if os.environ.get("RIVER_QUIT") == "1":
        unreal.SystemLibrary.quit_editor()
