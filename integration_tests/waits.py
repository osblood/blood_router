"""Many calls to another Hero that wait, at the door and packed, and what comes through on the same roads meanwhile.

waits.py DOOR SOCKETS HERO SESSION WAIT_ID PING_ID [CALLS] [MS]     SESSION is for hero_proc and hero_router of HERO
"""
import http.client
import json
import socket
import struct
import sys
import threading
import time

door, sockets, hero, session, wait_id, ping_id = sys.argv[1:7]
CALLS, MS = int(sys.argv[7]) if len(sys.argv) > 7 else 40, int(sys.argv[8]) if len(sys.argv) > 8 else 3000


def varint(n):
    out = b""
    while n > 127:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])


def web(service, domain, method, params):
    c = http.client.HTTPConnection("localhost")
    c.sock = socket.socket(socket.AF_UNIX)
    c.sock.settimeout(90)
    c.sock.connect(door)
    c.request("POST", f"/{hero}/{service}/api/{domain}/rpc", json.dumps({"jsonrpc": "2.0", "id": 7, "method": method, "params": params}), {"content-type": "application/json"})
    a = json.loads(c.getresponse().read())
    c.close()
    return str(a.get("error") or "ok")


def exactly(s, n):
    out = b""
    while len(out) < n:
        more = s.recv(n - len(out))
        if not more:
            raise ConnectionError("closed")
        out += more
    return out


def packed(service, method, params=b""):
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(90)
    s.connect(f"{sockets}/{hero}/{service}/rpc_bin.sock")
    body = b"\x22" + bytes.fromhex(session) + bytes.fromhex(method) + b"\x01" + params
    s.sendall(struct.pack("<I", len(body)) + body)
    m = exactly(s, struct.unpack("<I", exactly(s, 4))[0])
    s.close()
    return "ok" if m[1] == 0 else m[2:].decode("utf8", "replace")


ends = []


def run(f, *a):
    try:
        ends.append(f(*a))
    except Exception as e:
        ends.append(repr(e))


ARGS = b"\x05local\x0ctest_nowhere" + varint(MS)
crew = [threading.Thread(target=run, args=(web, "hero_router", "catalog", "catalog_service_wait", {"req": {"location": "local", "service": "test_nowhere", "timeout_ms": MS}})) for _ in range(CALLS)]
crew += [threading.Thread(target=run, args=(packed, "hero_router", wait_id, ARGS)) for _ in range(CALLS)]
start = time.time()
for t in crew:
    t.start()
time.sleep(0.5)
slowest, bad, n = {"door": 0, "packed": 0}, [], 0
while time.time() - start < MS / 1000 + 2:
    for road, f in (("door", lambda: web("hero_proc", "system", "ping", {})), ("packed", lambda: packed("hero_proc", ping_id))):
        t = time.time()
        a = f()
        slowest[road] = max(slowest[road], time.time() - t)
        n += 1
        if a != "ok":
            bad.append(a[:200])
    time.sleep(0.05)
for t in crew:
    t.join()
right = sum("is not live after" in e for e in ends)
print(json.dumps({"calls": len(crew), "ended_well": right, "took": round(time.time() - start, 1), "others": n, "not_well": bad[:3], "slowest_ms": {k: round(v * 1000) for k, v in slowest.items()}, "other_ends": [e[:200] for e in ends if "is not live after" not in e][:2]}))
