"""Call Unreal MCP toolset tools from outside the editor and get their structured results.

    from mcp_tools import tool
    res = tool("NiagaraToolsets.NiagaraToolset_System.GetSystemSummary", {...})
Calls run one at a time on the editor's game thread; never run two clients in parallel.
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import mcp_call  # noqa: E402

_ready = False


def _init():
    global _ready
    if not _ready:
        mcp_call.init()
        _ready = True


def tool(full_name, args=None, check=True, retries=200):
    _init()
    ts, _, tn = full_name.rpartition(".")
    for _ in range(retries):
        resp = mcp_call.call("call_tool", {"toolset_name": ts, "tool_name": tn, "arguments": args or {}})
        res = resp.get("result", resp)
        # A slow task (shader compile, save) blocks every tool and makes no change: wait and retry.
        if res.get("isError") and "slow task" in json.dumps(res):
            time.sleep(3)
            continue
        break
    if check and (res.get("isError") or "error" in resp):
        txt = json.dumps(resp)[:3000]
        raise RuntimeError("%s failed: %s" % (full_name, txt))
    sc = res.get("structuredContent")
    if sc is not None:
        return sc.get("returnValue", sc) if isinstance(sc, dict) else sc
    texts = [c.get("text", "") for c in res.get("content", []) if c.get("type") == "text"]
    try:
        return json.loads(texts[0]) if texts else None
    except ValueError:
        return texts


def describe(*names):
    _init()
    resp = mcp_call.call("describe_tools", {"tool_names": list(names)})
    return json.loads(resp["result"]["content"][0]["text"])
