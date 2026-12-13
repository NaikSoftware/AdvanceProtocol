"""Editor-side helpers shared by the River UE scripts (needs `import unreal`).

API provenance markers used across the scripts:
  * no marker      -> symbol read in the UE 5.9 source at /home/naik/Dev/UE/UnrealEngine-5.9
                      (UFUNCTION/UPROPERTY exposure checked); Python name derived by the
                      PythonScriptPlugin rules (PyGenUtil: ScriptName meta, else snake_case).
  * # UNVERIFIED   -> name or behaviour not confirmed in the 5.9 source.
"""

import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import river_common as rc  # noqa: E402


def make_log(name):
    return rc.Log(name, sink=unreal.log, warn_sink=unreal.log_warning, err_sink=unreal.log_error)


# --------------------------------------------------------------------------- subsystems

def actor_sub():
    return unreal.get_editor_subsystem(unreal.EditorActorSubsystem)


def level_sub():
    return unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)


def editor_sub():
    return unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)


def landscape_sub():
    # ULandscapeEditorSubsystem: new script API in 5.9 (UE_EXPERIMENTAL, PythonCallable).
    return unreal.get_editor_subsystem(unreal.LandscapeEditorSubsystem)


def asset_tools():
    return unreal.AssetToolsHelpers.get_asset_tools()


def eal():
    return unreal.EditorAssetLibrary


def editor_world():
    return editor_sub().get_editor_world()


# --------------------------------------------------------------------------- properties

def set_props(obj, props, log=None, what=None):
    """set_editor_property for each item; a wrong name is logged, not fatal.

    Used for every property whose Python name was derived rather than seen in a
    Python stub, so a rename in 5.9 degrades to a warning instead of a crash.
    """
    ok = True
    for k, v in props.items():
        try:
            obj.set_editor_property(k, v)
        except Exception as exc:  # noqa: BLE001
            ok = False
            if log:
                log.warn("set %s.%s failed: %s" % (what or obj.get_name(), k, exc))
    return ok


def get_prop(obj, name, default=None):
    try:
        return obj.get_editor_property(name)
    except Exception:  # noqa: BLE001
        return default


def vec(x, y, z):
    return unreal.Vector(float(x), float(y), float(z))


def rot(pitch, yaw, roll=0.0):
    return unreal.Rotator(pitch=float(pitch), yaw=float(yaw), roll=float(roll))


def lin(r, g, b, a=1.0):
    return unreal.LinearColor(float(r), float(g), float(b), float(a))


# --------------------------------------------------------------------------- assets

def ensure_dir(path):
    if not eal().does_directory_exist(path):
        eal().make_directory(path)


def load(path):
    if eal().does_asset_exist(path):
        return eal().load_asset(path)
    return None


def create_asset(name, folder, cls, factory):
    path = folder + "/" + name
    existing = load(path)
    if existing:
        return existing, False
    ensure_dir(folder)
    obj = asset_tools().create_asset(name, folder, cls, factory)
    if obj is None:
        raise RuntimeError("create_asset failed for %s" % path)
    return obj, True


def save(path_or_obj):
    if isinstance(path_or_obj, str):
        eal().save_asset(path_or_obj, only_if_is_dirty=False)
    else:
        eal().save_loaded_asset(path_or_obj, only_if_is_dirty=False)


# --------------------------------------------------------------------------- actors

def tagged_actors(tag=rc.ACTOR_TAG):
    out = []
    for a in actor_sub().get_all_level_actors():
        try:
            if tag in [str(t) for t in a.tags]:
                out.append(a)
        except Exception:  # noqa: BLE001
            pass
    return out


def tag_actor(actor, label=None, folder=None, extra_tags=()):
    tags = list(actor.tags) + [unreal.Name(rc.ACTOR_TAG)] + [unreal.Name(t) for t in extra_tags]
    actor.set_editor_property("tags", tags)
    if label:
        actor.set_actor_label(label)
    if folder:
        actor.set_folder_path(unreal.Name(folder))
    return actor


def spawn(cls, location=(0, 0, 0), rotation=(0, 0, 0), label=None, folder=None, extra_tags=()):
    a = actor_sub().spawn_actor_from_class(cls, vec(*location), rot(*rotation))
    if a is None:
        raise RuntimeError("spawn_actor_from_class(%s) returned None" % cls)
    return tag_actor(a, label, folder, extra_tags)


def add_component(actor, comp_class, log=None):
    """Add an instance component through SubobjectDataSubsystem and return it.

    SubobjectDataSubsystem (UEngineSubsystem): K2_GatherSubobjectDataForInstance,
    AddNewSubobject(FAddNewSubobjectParams, FText& FailReason) and
    SubobjectDataBlueprintFunctionLibrary.GetData/GetObject were read in source.
    The Python return shape of AddNewSubobject (handle, fail_reason) tuple is
    inferred from the out-param rules. # UNVERIFIED (tuple shape)
    """
    sds = unreal.get_engine_subsystem(unreal.SubobjectDataSubsystem)
    handles = sds.k2_gather_subobject_data_for_instance(actor)
    if not handles:
        raise RuntimeError("no subobject handles for %s" % actor.get_name())
    # handles[0] is the actor itself, handles[1] its root component (order of the gather is
    # inferred, not read). Parent to the root so the component attaches. # UNVERIFIED (order)
    parent = handles[1] if len(handles) > 1 else handles[0]
    params = unreal.AddNewSubobjectParams(parent_handle=parent, new_class=comp_class,
                                          blueprint_context=None)
    result = sds.add_new_subobject(params)
    handle, fail = (result if isinstance(result, tuple) else (result, None))
    lib = unreal.SubobjectDataBlueprintFunctionLibrary
    data = lib.get_data(handle)
    comp = lib.get_object(data)
    if comp is None:
        raise RuntimeError("add_new_subobject(%s) failed: %s" % (comp_class, fail))
    return comp
