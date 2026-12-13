#!/usr/bin/env python3
"""Run one of the Tools/ue scripts inside the running editor through the MCP python tool.

usage: run_in_editor.py <script.py> [ENV=VAL ...]
The script runs with __file__ set and __name__ == "__main__"; env vars are set in the editor
process first. The call blocks the editor's game thread until the script returns.
"""
import json, os, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__))
script = os.path.abspath(os.path.join(here, sys.argv[1]) if not os.path.isabs(sys.argv[1]) else sys.argv[1])
env = dict(a.split("=", 1) for a in sys.argv[2:])
code = (
    "import os, sys, traceback\n"
    "_env = %r\n"
    "_old = {k: os.environ.get(k) for k in _env}\n"
    "os.environ.update(_env)\n"
    "sys.path.insert(0, %r) if %r not in sys.path else None\n"
    "for _m in ('river_common', 'ue_util', 'materials', 'unfold_cards', 'fx_materials', 'river_water', 'fx_niagara', 'ground_hlsl'):\n"
    "    sys.modules.pop(_m, None)\n"
    "_g = {'__file__': %r, '__name__': '__main__'}\n"
    "try:\n"
    "    exec(compile(open(%r).read(), %r, 'exec'), _g)\n"
    "    _r = 'OK'\n"
    "except BaseException as _e:\n"
    "    _r = 'FAILED: ' + traceback.format_exc()[-4000:]\n"
    "for _k, _v in _old.items():\n"
    "    os.environ.pop(_k, None) if _v is None else os.environ.__setitem__(_k, _v)\n"
    "_r\n" % (env, here, here, script, script, script))
mcp = os.path.join(os.path.dirname(here), "mcp_call.py")
sys.exit(subprocess.call([sys.executable, mcp, "py", "-c", code]))
