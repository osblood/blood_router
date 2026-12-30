"""Another Hero goes away while many calls to it wait, and more come. What is for this Hero must not feel it.

away.py DOOR SOCKETS HERO SESSION WAIT_ID LOCAL_SERVICE FAR_SERVICE [CALLS]     FAR_SERVICE is stopped in hero_proc
"""
import http.client
import json
import socket
import struct
import subprocess
import sys
import threading
import time

door, sockets, hero, session, wait_id, here, far = sys.argv[1:8]
CALLS = int(sys.argv[8]) if len(sys.argv) > 8 else 60
if not far.startswith("test_"):
    sys.exit("only a test router is stopped")


def http_call(path, body=None, headers={}):
    c = http.client.HTTPConnection("localhost")
    c.sock = socket.socket(socket.AF_UNIX)
    c.sock.settimeout(60)
    c.sock.connect(door)
    c.request("POST" if body else "GET", path, json.dumps(body) if body else None, {"content-type": "application/json", **headers} if body else {})
    r = c.getresponse()
    r.read()
    c.close()
    return r.status


ends = {}


def wait():
    try:
        e = http_call(f"/{hero}/hero_router/api/catalog/rpc", {"jsonrpc": "2.0", "id": 7, "method": "catalog_service_wait", "params": {"req": {"location": "local", "service": "test_nowhere", "timeout_ms": 60000}}}, {"x-mesh-reply-timeout-secs": "12"})
    except Exception as x:
        e = type(x).__name__
    ends[e] = ends.get(e, 0) + 1


def packed():
    """It waits as long as the router does; its program leaves it at the end."""
    s = socket.socket(socket.AF_UNIX)
    s.connect(f"{sockets}/{hero}/hero_router/rpc_bin.sock")
    body = b"\x22" + bytes.fromhex(session) + bytes.fromhex(wait_id) + b"\x01" + b"\x05local\x0ctest_nowhere\xe0\xd4\x03"
    s.sendall(struct.pack("<I", len(body)) + body)
    return s


crew, lines = [], []


def more():
    for _ in range(CALLS):
        t = threading.Thread(target=wait)
        t.start()
        crew.append(t)
        lines.append(packed())


slowest, bad, n = 0, 0, 0


def look(secs):
    global slowest, bad, n
    end = time.time() + secs
    while time.time() < end:
        for f in (lambda: http_call(f"/local/{here}/api/router/rpc", {"jsonrpc": "2.0", "id": 1, "method": "router_info", "params": {}}), lambda: http_call("/heroservice.json")):
            t = time.time()
            status = f()
            slowest = max(slowest, time.time() - t)
            n += 1
            bad += status != 200
        time.sleep(0.02)


more()
look(1)
subprocess.run(["hero_proc", "-q", "service", "stop", far], timeout=30)
look(1)
more()
look(12)
for t in crew:
    t.join()
for s in lines:
    s.close()
look(1)
print(json.dumps({"calls": 2 * len(crew), "ends": ends, "others": n, "not_well": bad, "slowest_ms": round(slowest * 1000)}))
