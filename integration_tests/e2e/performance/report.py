#!/usr/bin/env python3
"""Runs the scenario `performance` and writes docs/performance.md from what its flows gave. report.py [RUN_ID ...] reads
runs that are there already."""
import datetime, json, os, re, socket, statistics as st, subprocess, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../.."))
SOCKET = os.path.expanduser("~/hero/var/sockets/local/hero_router/rpc.sock")
def rpc(domain, method, params):
    out = subprocess.run(["curl", "-sS", "-m", "20", "--unix-socket", SOCKET, f"http://x/local/hero_reflex/api/{domain}/rpc", "--data-binary", "@-"],
                         input=json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}), capture_output=True, text=True).stdout
    d = json.loads(out)
    if "error" in d: sys.exit(f"{method}: {d['error']}")
    return d["result"]
ids = sys.argv[1:]
if not ids:
    p = subprocess.run(["lab", "test", "--hflow", "--scenario", "performance", ROOT], capture_output=True, text=True)
    for l in p.stdout.splitlines():
        if re.search(r"PASS|FAIL|SKIP|passed", l): print(l)
    ids = re.findall(r"\.hflow\s+run (\w+)", p.stdout)
    if p.returncode: print(p.stdout[-6000:], p.stderr[-2000:]); sys.exit(1)
rows, hold, start = [], {}, {}
def walk(v):
    if isinstance(v, dict):
        for k, x in v.items():
            if k in ("rust_start", "blood_start"): start[k[:-6]] = json.loads(x)
            else: walk(x)
    elif isinstance(v, list):
        for x in v: walk(x)
    elif isinstance(v, str) and v.startswith("{"):
        for l in v.splitlines():
            d = json.loads(l)
            if "case" in d: rows.append(d)
            elif "after_rss_mb" in d: hold[d["router"]] = d
for i in ids:
    r = rpc("run", "run_inspect", {"run_sid": i})
    ref = (r["run"].get("outputs") or {}).get("ref")
    if ref:
        p = rpc("run", "run_payload", {"req": {"run_sid": i, "ref": ref, "offset": 0, "limit": 4000000}})
        text = p.get("content") or p.get("data") or p.get("text") or json.dumps(p)
        walk(json.loads(text) if isinstance(text, str) else text)
names = {"small": "small call, forwarded", "own": "the router's own method", "big_answer": "answer of 64 kB, forwarded", "big_params": "params of 64 kB, forwarded", "unknown": "unknown method"}
def version(p): return subprocess.run([p, "--version"], capture_output=True, text=True).stdout.strip().splitlines()[0]
out = [f"# Performance: Blood and Rust router side by side", "",
       f"Measured {datetime.date.today()} by `make -C integration_tests/e2e performance`; this page is written by it. Rust: {version(os.path.expanduser('~/hero/bin/hero_router'))}, the release build installed here. Blood: `target/hrouter`.", ""]
g = {}
for d in rows: g.setdefault((d["case"], d["conns"]), {}).setdefault(d["router"], []).append(d)
m = lambda d, k: st.median(x[k] for x in d)
out += ["| Case | Connections | Rust requests/s | Blood requests/s | Blood / Rust | Rust p50 / p99 ms | Blood p50 / p99 ms | Rust CPU µs | Blood CPU µs |", "|---|--:|--:|--:|--:|--:|--:|--:|--:|"]
for (case, n), d in g.items():
    r, b = d["rust"], d["blood"]
    f = lambda d: f"{m(d,'per_second'):,.0f} ({min(x['per_second'] for x in d):,.0f} to {max(x['per_second'] for x in d):,.0f})"
    q = lambda d: f"{m(d,'p50_us')/1000:.2f} / {m(d,'p99_us')/1000:.2f}"
    out.append(f"| {names[case]} | {n} | {f(r)} | {f(b)} | {m(b,'per_second')/m(r,'per_second'):.1f}× | {q(r)} | {q(b)} | {m(r,'cpu_us'):.0f} | {m(b,'cpu_us'):.0f} |")
bad = sum(x["wrong"] + x["broken"] for x in rows)
out += ["", f"Each number is the median of {len(rows)//max(1,len(g))//2} runs, with the lowest and highest. {sum(x['good'] for x in rows):,} answers were read; {bad} were wrong or missing. CPU is that of the router for one request.", ""]
if start and hold:
    out += ["| | Rust | Blood |", "|---|--:|--:|"]
    for label, k, src in [("From start to the first forwarded call, ms", "start_ms", start), ("Memory at rest, MB", "idle_rss_mb", start), ("Memory after the load, MB", "after_rss_mb", hold), ("of that its own (not program file)", "after_anon_mb", hold), ("CPU at rest, % of one processor", "idle_cpu_percent", start), ("Threads", "threads", start), ("Open files after the load", "files", hold), ("`/health` while a service hangs, ms", "health_ms", hold)]:
        out.append(f"| {label} | {src['rust'][k]} | {src['blood'][k]} |")
note = os.path.join(os.path.dirname(__file__), "notes.md")
if os.path.exists(note): out += ["", open(note).read().strip()]
os.makedirs(f"{ROOT}/docs", exist_ok=True); open(f"{ROOT}/docs/performance.md", "w").write("\n".join(out) + "\n")
json.dump({"rows": rows, "hold": hold, "start": start}, open(f"{ROOT}/target/performance.json", "w"))
print("\n".join(out))
