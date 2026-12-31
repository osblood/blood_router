"""A service that becomes a newer build while the router runs: a method keeps its name and gets another shape, so another id.

changed.py SERVICE     Asks the test router SERVICE. The service that changes is this program, on a socket of its own name.
"""
import http.client, json, os, socket, struct, sys, threading, time

SERVICE = sys.argv[1]
if not SERVICE.startswith("test_"): sys.exit("only for a test router")
SOCKETS = os.path.expanduser("~/hero/var/sockets/local")
NAME = f"test_changed_{os.getpid()}"
FOLDER = f"{SOCKETS}/{NAME}"
PATH = f"{FOLDER}/rpc_bin.sock"
TEXT, NUMBER, YES = {"type": "string"}, {"type": "integer", "format": "uint32"}, {"type": "boolean"}
# What each build says of `pick`: its params and its result, and the bytes of the answer.
BUILDS = [([("a", TEXT)], TEXT, b"\x03one"), ([("a", TEXT), ("n", NUMBER)], TEXT, b"\x03two"), ([("a", TEXT), ("n", NUMBER)], YES, b"\x01"), ([("b", TEXT)], TEXT, b"\x04four")]
now = {"build": 0, "wait": 0, "none": False}
ids, ran, asked = {}, [], []


def contract():
    params, result, _ = BUILDS[now["build"]]
    return json.dumps({"main": {"openrpc": "1.3.2", "info": {"title": NAME, "version": "1"}, "components": {"schemas": {}}, "methods": [{
        "name": "pick", "params": [{"name": n, "required": True, "schema": s} for n, s in params], "result": {"name": "result", "schema": result}}]}}).encode()


def answer(m):
    if m[0] == 0x2F: return b"\0\x01\0\x10" + bytes([now["build"] + 1]) * 16 + bytes([len(NAME)]) + NAME.encode() + b"\0\x011"
    if m[0] == 0x26: return b"\0" + (contract() if m[1] == 1 else b"")
    if m[0] != 0x22: return b"\x06\0\0\0"
    key = m[17:33]
    asked.append(key)
    time.sleep(now["wait"] / 1000)
    # An id that another build was called with is wrong here. The router works the ids out itself, so any other is right.
    if now["none"] or key in [k for b, k in ids.items() if b != now["build"]]: return b"\x0e\0\0\x07unknown"
    ids[now["build"]] = key
    ran.append(key)
    return b"\0" + BUILDS[now["build"]][2]


def serve(c):
    with c, c.makefile("rb") as f:
        while len(head := f.read(4)) == 4:
            out = b"\x23" + answer(f.read(struct.unpack("<I", head)[0]))
            c.sendall(struct.pack("<I", len(out)) + out)


def listen(s):
    while True:
        try: c = s.accept()[0]
        except OSError: return
        threading.Thread(target=serve, args=(c,), daemon=True).start()


def ask(path, method, params, more={}):
    c = http.client.HTTPConnection("x"); c.sock = socket.socket(socket.AF_UNIX); c.sock.settimeout(20); c.sock.connect(f"{SOCKETS}/{SERVICE}/rpc.sock")
    try:
        c.request("POST", path, json.dumps({"jsonrpc": "2.0", "id": 7, "method": method, "params": params}), {"content-type": "application/json", **more})
        r = c.getresponse()
        return {**json.loads(r.read()), "session": r.getheader("mcp-session-id")}
    finally: c.close()


def pick(params): return ask(f"/local/{NAME}/api/main/rpc", "pick", params)
def by_mcp(params):
    guest = ask(f"/local/{NAME}/mcp", "initialize", {})["session"]
    return ask(f"/local/{NAME}/mcp", "tools/call", {"name": "pick", "arguments": params}, {"mcp-session-id": guest})


def newer(build):
    now["build"] = build
    ran.clear(); asked.clear()


bad = 0
def check(what, answer, good):
    global bad
    print(f"{'ok   ' if good else 'WRONG'} {what}" + ("" if good else f": {answer}; asked {len(asked)}, ran {len(ran)}"))
    bad += not good


os.makedirs(FOLDER)
door = socket.socket(socket.AF_UNIX)
try:
    door.bind(PATH); door.listen(64)
    threading.Thread(target=listen, args=(door,), daemon=True).start()
    for wait in (0, 150):
        how = " when the answer takes long" if wait else ""
        newer(0); now["wait"] = wait
        r = pick({"a": "x"}); check("the first build" + how, r, r.get("result") == "one" and len(ran) == 1)
        newer(1)
        r = pick({"a": "x", "n": 5}); check("one more param" + how, r, r.get("result") == "two" and len(ran) == 1)
        newer(2)
        r = pick({"a": "x", "n": 5}); check("another result, seen only from the id" + how, r, r.get("result") is True and len(ran) == 1 and len(asked) == 2)
        r = pick({"a": "x", "n": 5}); check("and then at once" + how, r, r.get("result") is True and len(asked) == 3)
        newer(3)
        r = pick({"b": "x"}); check("a param with another name" + how, r, r.get("result") == "four" and len(ran) == 1)
        r = pick({}); check("a param that is missing is still told" + how, r, r["error"]["code"] == -32602 and len(asked) == 1)
        now["none"] = True; asked.clear()
        r = pick({"b": "x"}); check("a service that has no such method is asked once" + how, r, r["error"]["message"] == "unknown" and len(asked) == 1)
        now["none"] = False
    newer(1); now["wait"] = 0
    pick({"a": "x", "n": 5}); newer(2)
    r = by_mcp({"a": "x", "n": 5}); check("over MCP", r, "true" in json.dumps(r.get("result")) and len(ran) == 1)
    newer(1)
    pick({"a": "x", "n": 5}); newer(2)
    out = []
    many = [threading.Thread(target=lambda: out.append(pick({"a": "x", "n": 5}).get("result"))) for _ in range(40)]
    [t.start() for t in many]; [t.join() for t in many]
    check("forty at once", out, out == [True] * 40 and len(ran) == 40)
finally:
    door.close(); os.path.exists(PATH) and os.unlink(PATH); os.rmdir(FOLDER)
sys.exit(bool(bad))
