#!/usr/bin/env python3
"""
download_assets.py -- fetch Poly Haven textures/models and AmbientCG packs.

Stdlib only (urllib, json, zipfile, hashlib, concurrent.futures +
argparse/os/sys/time/tempfile).

  * --dry-run : print planned files and total bytes per asset, download
                nothing, write no manifest.
  * default   : download into ROOT, skip files already present with matching
                size/md5 (resumable), retry each HTTP request 3 times, at most
                4 downloads in flight, then write <root>/manifest.json.

Always exits 0 (failures are logged per asset and listed as FAILED at the end).
"""

import argparse
import concurrent.futures
import hashlib
import json
import os
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile

ROOT = "/home/naik/Dev/UE/RiverProto/SourceAssets"
UA = "asset-fetch/1.0"
RETRIES = 3
MAX_WORKERS = 4
HTTP_TIMEOUT = 120

POLYHAVEN_TEX_4K = [
    "dirt_aerial_03", "coast_sand_05", "aerial_asphalt_01",
]
POLYHAVEN_TEX_2K = [
    "sparse_grass", "withered_grass", "brown_mud_02", "farm_soil",
    "forest_ground_04", "river_small_rocks", "burned_ground_01", "asphalt_04",
    "red_brick_plaster_patch_02", "large_red_bricks", "worn_plaster_wall",
    "concrete", "corrugated_iron_02", "pine_bark", "bark_willow_02",
]
POLYHAVEN_MODELS = [
    "pine_tree_01", "fir_tree_01", "pine_sapling_medium", "dead_tree_trunk",
    "dead_tree_trunk_02", "tree_stump_01", "dry_branches_medium_01",
    "rock_moss_set_01", "grass_medium_01", "concrete_road_barrier",
]
AMBIENTCG = [
    "Ground051", "Ground050", "Asphalt025C", "Gravel035",
    "CorrugatedSteel005", "Bark014",
]

# texture maps to fetch (AO is intentionally not downloaded)
TEX_MAPS = ["Diffuse", "nor_gl", "arm", "Rough", "Displacement"]


def log(msg):
    print(msg, flush=True)


def make_request(url):
    req = urllib.request.Request(url)
    req.add_header("User-Agent", UA)
    return req


def http_get(url, binary=False):
    """GET with User-Agent and 3 attempts. Returns bytes (or str)."""
    last = None
    for attempt in range(1, RETRIES + 1):
        try:
            with urllib.request.urlopen(
                    make_request(url), timeout=HTTP_TIMEOUT) as resp:
                data = resp.read()
            return data if binary else data.decode("utf-8")
        except Exception as exc:  # URLError, HTTPError, timeout, ...
            last = exc
            if attempt < RETRIES:
                time.sleep(2 * attempt)
    raise RuntimeError("GET failed after %d attempts: %s (%s)"
                       % (RETRIES, url, last))


def http_get_json(url):
    return json.loads(http_get(url))


def md5_of_file(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def safe_join(base, rel):
    """Join base/rel; return None if the resolved path escapes base."""
    base = os.path.abspath(base)
    full = os.path.abspath(os.path.join(base, rel))
    if full != base and not full.startswith(base + os.sep):
        return None
    return full


def res_rank(res):
    """'2k' -> 2 (scale rank); unparseable -> -1."""
    try:
        return int(str(res).rstrip("kK"))
    except ValueError:
        return -1


def pick_gltf_res(res_map):
    """Wanted res is '2k'; else highest res below it; else lowest available."""
    if "2k" in res_map:
        return "2k"
    below = [r for r in res_map if 0 < res_rank(r) < res_rank("2k")]
    if below:
        return max(below, key=res_rank)
    return min(res_map, key=res_rank)


# --------------------------------------------------------------------------
# planning: turn an asset id into a list of planned files + metadata
# --------------------------------------------------------------------------


def _polyhaven_meta(asset_id, kind, res, is_model):
    """Fetch https://api.polyhaven.com/info/<id> for real-world size."""
    meta = dict(
        name=asset_id,
        source="polyhaven",
        kind=kind,
        url="https://polyhaven.com/a/" + asset_id,
        licence="CC0",
        resolution=res,
        real_world_size_m=None,
        dir="polyhaven/" + asset_id,
    )
    try:
        info = http_get_json("https://api.polyhaven.com/info/" + asset_id)
        dims = info.get("dimensions") or []
        if dims:
            meta["real_world_size_m"] = dims[0] / 1000.0
            if is_model and len(dims) >= 3:
                meta["size_m_xyz"] = [d / 1000.0 for d in dims[:3]]
    except Exception as exc:
        log("  warn: info API failed for %s: %s" % (asset_id, exc))
    return meta


def plan_polyhaven_texture(asset_id, res):
    """Returns (files, meta). files: list of (url, dest, size, md5)."""
    data = http_get_json("https://api.polyhaven.com/files/" + asset_id)
    files = []
    for mapname in TEX_MAPS:
        fmts = (data.get(mapname) or {}).get(res) or {}
        if not fmts:
            continue  # skip a map silently if missing
        if "jpg" in fmts:
            fmt, info = "jpg", fmts["jpg"]
        elif "png" in fmts:
            fmt, info = "png", fmts["png"]
        else:
            continue
        dest = os.path.join(
            ROOT, "polyhaven", asset_id,
            "%s_%s_%s.%s" % (asset_id, mapname, res, fmt))
        files.append((info["url"], dest, info.get("size"), info.get("md5")))
    meta = _polyhaven_meta(asset_id, "texture", res, is_model=False)
    return files, meta


def plan_polyhaven_model(asset_id):
    data = http_get_json("https://api.polyhaven.com/files/" + asset_id)
    res_map = data.get("gltf") or {}
    if not res_map:
        raise RuntimeError("no gltf entries in files API for %s" % asset_id)
    res = pick_gltf_res(res_map)
    gltf = (res_map[res] or {}).get("gltf")
    if not gltf:
        raise RuntimeError("no gltf entry at res %s for %s" % (res, asset_id))
    base_dir = os.path.join(ROOT, "polyhaven", asset_id)
    files = []
    gltf_name = os.path.basename(urllib.parse.urlparse(gltf["url"]).path)
    if not gltf_name:
        gltf_name = asset_id + ".gltf"
    files.append((gltf["url"], os.path.join(base_dir, gltf_name),
                  gltf.get("size"), gltf.get("md5")))
    for relpath, inc in (gltf.get("include") or {}).items():
        full = safe_join(base_dir, relpath)
        if full is None:
            raise RuntimeError("include path escapes asset dir: %s" % relpath)
        files.append((inc["url"], full, inc.get("size"), inc.get("md5")))
    meta = _polyhaven_meta(asset_id, "model", res, is_model=True)
    return files, meta


def plan_ambientcg(asset_id):
    url = ("https://ambientcg.com/api/v2/full_json?id=%s"
           "&include=downloadData,dimensionsData"
           % urllib.parse.quote(asset_id))
    data = http_get_json(url)
    assets = data.get("foundAssets") or []
    if not assets:
        raise RuntimeError("asset not found in AmbientCG API: %s" % asset_id)
    asset = assets[0]
    dim_x = asset.get("dimensionX") or 0
    cats = ((asset.get("downloadFolders") or {}).get("default") or {}).get("downloadFiletypeCategories") or {}
    downloads = (cats.get("zip") or {}).get("downloads") or []
    pick = None
    for d in downloads:
        if d.get("attribute") == "2K-JPG":
            pick = d
            break
    if pick is None:
        raise RuntimeError("no 2K-JPG zip download for %s" % asset_id)
    base_dir = os.path.join(ROOT, "ambientcg", asset_id)
    meta = dict(
        name=asset_id,
        source="ambientcg",
        kind="texture",
        url="https://ambientcg.com/a/" + asset_id,
        licence="CC0",
        resolution="2k",
        real_world_size_m=(dim_x / 100.0) if dim_x else None,
        dir="ambientcg/" + asset_id,
    )
    return base_dir, pick, meta


# --------------------------------------------------------------------------
# downloading
# --------------------------------------------------------------------------


def download_file(url, dest, size=None, md5=None):
    """Download url to dest, skipping if dest already has matching size/md5.
    Returns (status, bytes) with status in skipped/downloaded/replaced."""
    existed = os.path.isfile(dest)
    if existed:
        cur = os.path.getsize(dest)
        size_ok = size is None or cur == size
        md5_ok = md5 is None or md5_of_file(dest).lower() == str(md5).lower()
        if size_ok and md5_ok:
            return "skipped", cur
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    tmp = dest + ".part"
    data = http_get(url, binary=True)
    with open(tmp, "wb") as f:
        f.write(data)
    if size is not None and len(data) != size:
        os.remove(tmp)
        raise RuntimeError("size mismatch for %s (got %d, expected %s)"
                           % (url, len(data), size))
    if md5 is not None and md5_of_file(tmp).lower() != str(md5).lower():
        os.remove(tmp)
        raise RuntimeError("md5 mismatch for %s" % url)
    os.replace(tmp, dest)
    return ("replaced" if existed else "downloaded"), len(data)


def extract_zip(zip_path, dest_dir):
    """Extract zip into dest_dir, rejecting entries that escape dest_dir."""
    os.makedirs(dest_dir, exist_ok=True)
    base = os.path.abspath(dest_dir)
    with zipfile.ZipFile(zip_path) as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            full = safe_join(base, info.filename)
            if full is None:
                raise RuntimeError("zip entry escapes target dir: %s"
                                   % info.filename)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with zf.open(info) as src, open(full, "wb") as dst:
                while True:
                    chunk = src.read(1 << 20)
                    if not chunk:
                        break
                    dst.write(chunk)


def list_dir_files(base_dir):
    """Sorted relative paths of all regular files under base_dir."""
    out = []
    for dirpath, _dirnames, filenames in os.walk(base_dir):
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            if os.path.isfile(full) and not fn.endswith(".part"):
                out.append(os.path.relpath(full, base_dir))
    return sorted(out)


def dir_total_bytes(base_dir, files_rel):
    return sum(os.path.getsize(os.path.join(base_dir, f))
               for f in files_rel)


# --------------------------------------------------------------------------
# per-asset execution
# --------------------------------------------------------------------------


def run_polyhaven_texture(asset_id, res, dry_run):
    files, meta = plan_polyhaven_texture(asset_id, res)
    planned_bytes = sum(f[2] or 0 for f in files)
    if dry_run:
        for _url, dest, size, _md5 in files:
            log("  [dry-run] %-60s %s"
                % (os.path.relpath(dest, ROOT), size))
        return meta, planned_bytes
    for url, dest, size, md5 in files:
        status, nbytes = download_file(url, dest, size, md5)
        log("  %s: %s (%d bytes)"
            % (status, os.path.relpath(dest, ROOT), nbytes))
    base_dir = os.path.join(ROOT, "polyhaven", asset_id)
    files_rel = list_dir_files(base_dir)
    return meta, dir_total_bytes(base_dir, files_rel)


def run_polyhaven_model(asset_id, dry_run):
    files, meta = plan_polyhaven_model(asset_id)
    planned_bytes = sum(f[2] or 0 for f in files)
    if dry_run:
        for _url, dest, size, _md5 in files:
            log("  [dry-run] %-60s %s"
                % (os.path.relpath(dest, ROOT), size))
        return meta, planned_bytes
    for url, dest, size, md5 in files:
        status, nbytes = download_file(url, dest, size, md5)
        log("  %s: %s (%d bytes)"
            % (status, os.path.relpath(dest, ROOT), nbytes))
    base_dir = os.path.join(ROOT, "polyhaven", asset_id)
    files_rel = list_dir_files(base_dir)
    return meta, dir_total_bytes(base_dir, files_rel)


def run_ambientcg(asset_id, dry_run):
    base_dir, pick, meta = plan_ambientcg(asset_id)
    planned_bytes = pick.get("size") or 0
    if dry_run:
        log("  [dry-run] ambientcg/%s/%s (zip, %s bytes)"
            % (asset_id, pick.get("fileName"), planned_bytes))
        return meta, planned_bytes
    zip_path = os.path.join(tempfile.gettempdir(),
                            "dl_assets_%s.zip" % asset_id)
    try:
        status, nbytes = download_file(pick["downloadLink"], zip_path,
                                       pick.get("size"))
        log("  %s: %s (%d bytes)" % (status, pick.get("fileName"), nbytes))
        extract_zip(zip_path, base_dir)
    finally:
        if os.path.isfile(zip_path):
            os.remove(zip_path)
    files_rel = list_dir_files(base_dir)
    return meta, dir_total_bytes(base_dir, files_rel)


def run_asset(task, dry_run):
    """task: (name, run_fn). Returns (name, meta, bytes, error)."""
    name, run_fn = task
    log("[%s] %s" % ("dry-run" if dry_run else "download", name))
    try:
        meta, total = run_fn(dry_run)
        return name, meta, total, None
    except Exception as exc:
        log("  FAILED: %s" % exc)
        return name, None, 0, str(exc)


# --------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------


def make_tex_run(aid, res):
    return lambda dry: run_polyhaven_texture(aid, res, dry)


def make_model_run(aid):
    return lambda dry: run_polyhaven_model(aid, dry)


def make_amb_run(aid):
    return lambda dry: run_ambientcg(aid, dry)


def build_tasks():
    tasks = []
    for asset_id in POLYHAVEN_TEX_4K:
        tasks.append(("polyhaven/texture/%s@4k" % asset_id,
                      make_tex_run(asset_id, "4k")))
    for asset_id in POLYHAVEN_TEX_2K:
        tasks.append(("polyhaven/texture/%s@2k" % asset_id,
                      make_tex_run(asset_id, "2k")))
    for asset_id in POLYHAVEN_MODELS:
        tasks.append(("polyhaven/model/%s" % asset_id,
                      make_model_run(asset_id)))
    for asset_id in AMBIENTCG:
        tasks.append(("ambientcg/%s" % asset_id, make_amb_run(asset_id)))
    return tasks


def main():
    parser = argparse.ArgumentParser(
        description="Download Poly Haven + AmbientCG assets into %s" % ROOT)
    parser.add_argument("--dry-run", action="store_true",
                        help="only print planned files and total bytes; "
                             "download nothing and write no manifest")
    args = parser.parse_args()
    dry_run = args.dry_run

    tasks = build_tasks()
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as pool:
        futures = [(pool.submit(run_asset, task, dry_run), task[0])
                   for task in tasks]
        for fut, _name in futures:
            results.append(fut.result())

    # keep manifest in the canonical task order
    order = dict((name, (meta, total, err))
                 for name, meta, total, err in results)
    failed = []
    manifest = []
    total_bytes = 0
    for name, _run in tasks:
        meta, total, err = order[name]
        if err is not None:
            failed.append(name)
            continue
        total_bytes += total
        if dry_run:
            log("%s: planned %d bytes" % (name, total))
        else:
            entry = dict(meta)
            base_dir = os.path.join(ROOT, meta["dir"])
            entry["files"] = list_dir_files(base_dir)
            entry["bytes"] = total
            manifest.append(entry)

    if not dry_run:
        manifest_path = os.path.join(ROOT, "manifest.json")
        os.makedirs(ROOT, exist_ok=True)
        with open(manifest_path, "w") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
        log("manifest written: %s (%d assets)" % (manifest_path, len(manifest)))

    log("TOTAL_BYTES=%d" % total_bytes)
    if failed:
        log("FAILED (%d):" % len(failed))
        for name in failed:
            log("  - %s" % name)
    else:
        log("FAILED (0): none")
    return 0


if __name__ == "__main__":
    sys.exit(main())
