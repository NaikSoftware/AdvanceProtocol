#!/usr/bin/env python3
"""Minimal client for the Unreal Editor's built-in MCP server (Streamable HTTP, port 8011).

Usage:
  mcp_call.py list                          # tools/list (meta tools)
  mcp_call.py toolsets                      # call list_toolsets
  mcp_call.py describe <Toolset>            # describe_toolsets
  mcp_call.py tool <Toolset.Tool> '<json>'  # call_tool with JSON arguments
  mcp_call.py py <file.py> | py -c '<code>'  # execute_python in the editor
  mcp_call.py raw <method> '<json params>'
Images in results are saved to $UE_MCP_OUT (default ./mcp_images) and their paths printed.
Calls run one at a time on the editor's game thread: never run two clients in parallel.
"""
import base64, json, os, sys, urllib.request

URL = os.environ.get("UE_MCP_URL", "http://127.0.0.1:8011/mcp")
OUT = os.environ.get("UE_MCP_OUT", "mcp_images")
_session = None
PY_TS = "editor_toolset.toolsets.python_scripting.PythonScriptingTools"
_id = 0


def _post(method, params=None, notify=False):
    global _session, _id
    body = {"jsonrpc": "2.0", "method": method}
    if not notify:
        _id += 1
        body["id"] = _id
    if params is not None:
        body["params"] = params
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if _session:
        headers["Mcp-Session-Id"] = _session
    req = urllib.request.Request(URL, data=json.dumps(body).encode(), method="POST", headers=headers)
    with urllib.request.urlopen(req, timeout=float(os.environ.get("UE_MCP_TIMEOUT", "600"))) as r:
        _session = r.headers.get("Mcp-Session-Id") or _session
        ctype = r.headers.get("Content-Type", "")
        raw = r.read().decode()
    if notify or not raw.strip():
        return None
    if ctype.startswith("text/event-stream"):
        msgs = [json.loads(l[5:]) for l in raw.splitlines() if l.startswith("data:")]
        mine = [m for m in msgs if m.get("id") == body.get("id")] or msgs
        return mine[-1]
    return json.loads(raw)


def init():
    _post("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                         "clientInfo": {"name": "riverproto-cli", "version": "1"}})
    _post("notifications/initialized", notify=True)


def call(name, args):
    return _post("tools/call", {"name": name, "arguments": args})


def show(resp):
    res = resp.get("result", resp) if isinstance(resp, dict) else resp
    os.makedirs(OUT, exist_ok=True)
    for i, c in enumerate(res.get("content", []) if isinstance(res, dict) else []):
        if c.get("type") == "image":
            ext = c.get("mimeType", "image/png").split("/")[-1]
            path = os.path.abspath(os.path.join(OUT, "img_%d_%d.%s" % (os.getpid(), i, ext)))
            with open(path, "wb") as fh:
                fh.write(base64.b64decode(c["data"]))
            c["data"] = "<saved to %s>" % path
    print(json.dumps(resp, indent=1)[:200000])


def main(argv):
    init()
    cmd = argv[1] if len(argv) > 1 else "list"
    if cmd == "list":
        show(_post("tools/list", {}))
    elif cmd == "toolsets":
        show(call("list_toolsets", {}))
    elif cmd == "describe":
        show(call("describe_toolsets", {"toolset_names": argv[2:]}))
    elif cmd == "tool":
        ts, _, tn = argv[2].rpartition(".")
        show(call("call_tool", {"toolset_name": ts, "tool_name": tn,
                                "arguments": json.loads(argv[3]) if len(argv) > 3 else {}}))
    elif cmd == "py":
        # py <file.py | -c code>: runs code in the editor through PythonScriptingTools.execute_python
        code = argv[3] if argv[2] == "-c" else open(argv[2]).read()
        resp = call("call_tool", {"toolset_name": PY_TS, "tool_name": "execute_python",
                                  "arguments": {"script": {"content": code, "language": "Python"}}})
        res = resp.get("result", resp)
        sc = res.get("structuredContent") if isinstance(res, dict) else None
        if sc is not None and not res.get("isError"):
            rv = sc.get("returnValue", sc)
            print(rv if isinstance(rv, str) else json.dumps(rv, indent=1))
        else:
            show(resp)
    elif cmd == "raw":
        show(_post(argv[2], json.loads(argv[3]) if len(argv) > 3 else {}))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
