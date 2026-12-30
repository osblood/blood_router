"""Many calls at the door that wait, and what comes through meanwhile and after. doorway.py SERVICE [CALLS] [MS]"""
import http.client, json, os, socket, sys, threading, time
SERVICE, CALLS, MS = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 200, int(sys.argv[3]) if len(sys.argv) > 3 else 6000
if not SERVICE.startswith("test_"): sys.exit("only for a test router")
PATH = os.path.expanduser(f"~/hero/var/sockets/local/{SERVICE}/rpc.sock")


def ask(path, body=None, most=60):
    c = http.client.HTTPConnection("x"); c.sock = socket.socket(socket.AF_UNIX); c.sock.settimeout(most); c.sock.connect(PATH)
    t = time.time()
    try:
        c.request("POST" if body else "GET", path, json.dumps(body) if body else None, {"content-type": "application/json"} if body else {})
        r = c.getresponse(); r.read(); return r.status, time.time() - t
    except OSError: return 0, time.time() - t
    finally: c.close()


call = lambda domain, method, params: ask(f"/local/{SERVICE}/api/{domain}/rpc", {"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
page, short = lambda: ask("/heroservice.json", most=20), lambda: call("router", "router_info", {})
print("quiet: a page %d in %.3f s, a call %d in %.3f s" % (*page(), *short()))
ends = []
def wait(): ends.append(call("catalog", "catalog_service_wait", {"req": {"location": "local", "service": "test_nowhere", "timeout_ms": MS}}))
all_ = [threading.Thread(target=wait) for _ in range(CALLS)]; t0 = time.time(); [t.start() for t in all_]; time.sleep(0.5)
seen = []
while time.time() - t0 < MS / 1000 - 0.5: seen += [page(), short()]; time.sleep(0.1)
[t.join() for t in all_]; took = time.time() - t0
slowest = max(s for _, s in seen)
print(f"{CALLS} calls that wait {MS} ms: {sum(s == 200 for s, _ in ends)} answered, all after {took:.1f} s; meanwhile {len(seen)} others, the slowest {slowest:.2f} s, not well {sum(s != 200 for s, _ in seen)}")
print("after it: a page %d in %.3f s, a call %d in %.3f s" % (*page(), *short()))
sys.exit(slowest > 1 or any(s != 200 for s, _ in seen))
