#!/usr/bin/env python3
"""Build hosted web package: wasm gzip + base64 chunks, pck base64 chunks.
Loader answers engine fetch() from memory; no binary fetch, no COOP/COEP."""
import base64, gzip, hashlib, json, os, re, shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEB = os.path.join(ROOT, "export/web")
OUT = os.path.join(ROOT, "export/hosting-p0")
ASSETS = os.path.join(OUT, "assets")
os.makedirs(ASSETS, exist_ok=True)

def chunks(data_b64: str, n: int):
    # split into n parts, each length multiple of 4 (independent atob)
    per = (len(data_b64) // n // 4) * 4
    parts, i = [], 0
    for k in range(n - 1):
        parts.append(data_b64[i:i+per]); i += per
    parts.append(data_b64[i:])
    assert all(len(p) % 4 == 0 for p in parts)
    assert "".join(parts) == data_b64
    return parts

# Guard (P0.6.1 white-screen root cause): duplicate class_name scripts
# inside the project (e.g. backups/ copies) hijack the global class
# cache; export excludes backups/, so every EOK* type vanishes at
# runtime and the game white-screens. Refuse to package that state.
_cache = os.path.join(ROOT, ".godot/global_script_class_cache.cfg")
if os.path.exists(_cache):
    _txt = open(_cache).read()
    assert "backups" not in _txt, "global class cache polluted by backups/ - move backups out of project and reimport"
_seen = {}
for _dp, _dn, _fs in os.walk(ROOT):
    if "/.godot" in _dp or "/export" in _dp:
        continue
    for _f in _fs:
        if _f.endswith(".gd"):
            for _line in open(os.path.join(_dp, _f), errors="ignore"):
                if _line.startswith("class_name "):
                    _cn = _line.split()[1].strip()
                    assert _cn not in _seen, f"duplicate class_name {_cn}: {_seen.get(_cn)} vs {os.path.join(_dp,_f)}"
                    _seen[_cn] = os.path.join(_dp, _f)
print("class cache guard ok:", len(_seen), "global classes")

wasm = open(os.path.join(WEB, "index.wasm"), "rb").read()
wasm_gz = gzip.compress(wasm, compresslevel=9, mtime=0)
pck = open(os.path.join(WEB, "index.pck"), "rb").read()

wasm_parts = chunks(base64.b64encode(wasm_gz).decode(), 8)
pck_parts = chunks(base64.b64encode(pck).decode(), 1)

sizes = {}
for i, p in enumerate(wasm_parts):
    s = f'window.__WASM_B64_PARTS=window.__WASM_B64_PARTS||[];window.__WASM_B64_PARTS[{i}]="{p}";\n'
    open(os.path.join(ASSETS, f"wasm-b64-{i}.js"), "w").write(s)
    sizes[f"wasm-b64-{i}.js"] = len(s.encode())
for i, p in enumerate(pck_parts):
    s = f'window.__PCK_B64_PARTS=window.__PCK_B64_PARTS||[];window.__PCK_B64_PARTS[{i}]="{p}";\n'
    open(os.path.join(ASSETS, f"pck-b64-{i}.js"), "w").write(s)
    sizes[f"pck-b64-{i}.js"] = len(s.encode())

worklets = {}
for name in ("index.audio.worklet.js", "index.audio.position.worklet.js"):
    worklets[name] = open(os.path.join(WEB, name)).read()
ws = "window.__WORKLET_SRC=" + json.dumps(worklets) + ";\n"
open(os.path.join(ASSETS, "worklet-src.js"), "w").write(ws)
sizes["worklet-src.js"] = len(ws.encode())

for name in ("index.js", "index.png"):
    shutil.copy(os.path.join(WEB, name), os.path.join(ASSETS, name))
    sizes[name] = os.path.getsize(os.path.join(ASSETS, name))

# verify round-trip
assert base64.b64decode("".join(wasm_parts)) == wasm_gz
assert gzip.decompress(wasm_gz) == wasm
assert base64.b64decode("".join(pck_parts)) == pck

meta = {
    "wasm_bytes": len(wasm), "wasm_gzip_bytes": len(wasm_gz),
    "pck_bytes": len(pck),
    "pck_sha256": hashlib.sha256(pck).hexdigest(),
    "wasm_chunk_file_bytes": [sizes[f"wasm-b64-{i}.js"] for i in range(8)],
    "pck_chunk_file_bytes": [sizes[f"pck-b64-{i}.js"] for i in range(len(pck_parts))],
    "worklet_bytes": sizes["worklet-src.js"], "index_js_bytes": sizes["index.js"],
}
json.dump(meta, open(os.path.join(OUT, "hosting-meta.json"), "w"), indent=1)
print(json.dumps(meta, indent=1))
print("total hosting bytes:", sum(os.path.getsize(os.path.join(dp, f))
      for dp, _, fs in os.walk(OUT) for f in fs))

# sync loader constants in index.html with actual chunk sizes
idx = os.path.join(OUT, "index.html")
html = open(idx).read()
html = re.sub(r"var PCK_BYTES = \d+;", f"var PCK_BYTES = {len(pck)};", html)
html = re.sub(r"var PCK_CHUNK_BYTES = \[[^\]]*\];",
              f"var PCK_CHUNK_BYTES = {meta['pck_chunk_file_bytes']};", html)
html = re.sub(r"var WASM_GZIP_BYTES = \d+;", f"var WASM_GZIP_BYTES = {len(wasm_gz)};", html)
html = re.sub(r"var WASM_BYTES = \d+;", f"var WASM_BYTES = {len(wasm)};", html)
html = re.sub(r"var WASM_CHUNK_BYTES = \[[^\]]*\];",
              f"var WASM_CHUNK_BYTES = {meta['wasm_chunk_file_bytes']};", html)
open(idx, "w").write(html)
print("loader constants synced")
