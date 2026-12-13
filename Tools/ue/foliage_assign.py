"""Point the foliage library meshes at the M_FoliageCard / M_FoliageShade instances again.

A reimport (import_assets.py RIVER_FORCE_MESHES=1) gives the meshes Interchange's own materials;
this re-runs materials.assign_foliage_materials with the existing parents, without rebuilding
every other material.  run_in_editor.py foliage_assign.py [RIVER_REBUILD_FOLIAGE_CARD=1]
"""
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import materials as m  # noqa: E402
import ue_util as uu   # noqa: E402

m.log = uu.make_log("foliage_assign")
try:
    # RIVER_REBUILD_FOLIAGE_CARD=1 rebuilds M_FoliageCard from materials.py first (graph changes).
    card = m.build_foliage_card() if os.environ.get("RIVER_REBUILD_FOLIAGE_CARD") == "1" else \
        unreal.load_asset(m.MAT_DIR + "/M_FoliageCard")
    shade = unreal.load_asset(m.MAT_DIR + "/M_FoliageShade")
    if card is None or shade is None:
        raise RuntimeError("M_FoliageCard / M_FoliageShade missing: run materials.py")
    m.assign_foliage_materials(card, shade)
finally:
    m.log.close()
