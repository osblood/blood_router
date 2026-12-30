"""Many programs at once, each with a session nobody has asked about yet. crowd.py SERVICE PROGRAM

A router that asks its own socket who a session belongs to stands still here for good. Never on a router that is in use."""
import json, multiprocessing, os, socket, struct, subprocess, sys, time

SERVICE, PROGRAM = sys.argv[1:]
if not SERVICE.startswith("test_"): sys.exit("only for a test router: this makes one that is not good stand still")
PATH = os.path.expanduser(f"~/hero/var/sockets/local/{SERVICE}/rpc_bin.sock")
IDS = dict(l.split()[:2] for l in subprocess.run([PROGRAM, "services", SERVICE], capture_output=True, text=True).stdout.splitlines() if len(l.split()) > 1)
PROGRAMS, EACH, ROUNDS = 12, 60, 4


def ask(s, session, method, params=b""):
    body = b"\x22" + session + bytes.fromhex(IDS[method]) + b"\x01" + params
    s.sendall(struct.pack("<I", len(body)) + body)


def answer(s):
    def take(n):
        out = b""
        while len(out) < n:
            more = s.recv(n - len(out))
            if not more: raise OSError("closed")
            out += more
        return out
    return take(struct.unpack("<I", take(4))[0])


def line():
    s = socket.socket(socket.AF_UNIX); s.settimeout(15); s.connect(PATH); return s


def program(method, bar, out):
    try: rounds(method, bar, out)
    except Exception as e: bar.abort(); out.put((0, 0.0)); print(f"{type(e).__name__}: {e}", flush=True)


def rounds(method, bar, out):
    good, slow = 0, 0.0
    opener = line()
    for _ in range(ROUNDS):
        sessions = []
        for _ in range(EACH):
            # LocalSession: a byte of flags, then by name clients, flow, service, vid.
            ask(opener, bytes(16), "sessions/session_open_local", bytes(3) + b"\x04test" + bytes(1))
            a = answer(opener); assert a[1] == 0, a[2:]
            assert a[-18] == 16  # rpc_session, before vault 0
            sessions.append(a[-17:-1])
        lines = [line() for _ in sessions]
        bar.wait(30); t = time.time()
        for s, x in zip(lines, sessions): ask(s, x, method)
        for s in lines:
            try: good += answer(s)[1] == 0
            except OSError: pass
            s.close()
        slow = max(slow, time.time() - t)
    out.put((good, slow))


def varint(n):
    out = b""
    while n > 127: out += bytes([n & 127 | 128]); n >>= 7
    return out + bytes([n])


def waiting(calls, ms):
    """`calls` at once that each wait `ms` for a service that never comes, and what a short question takes meanwhile."""
    lines = [line() for _ in range(calls)]
    for s in lines:
        s.settimeout(30)
        ask(s, SESSION, "catalog/catalog_service_wait", ARGS(ms))
    time.sleep(0.3)
    one, slowest, n, t = line(), 0.0, 0, time.time()
    while time.time() - t < ms / 1000:
        at = time.time(); ask(one, bytes(16), "sessions/session_open_local", bytes(3) + b"\x04test" + bytes(1)); answer(one)
        slowest = max(slowest, time.time() - at); n += 1; time.sleep(0.02)
    ended = sum(1 for s in lines if answer(s))
    return ended, n, slowest, time.time() - t


# ServiceWaitArgs, its fields by name: location, service, timeout_ms.
ARGS = lambda ms: b"\x05local" + b"\x0ctest_nowhere" + varint(ms)
s = line(); ask(s, bytes(16), "sessions/session_open_local", bytes(3) + b"\x04test" + bytes(1)); SESSION = answer(s)[-17:-1]
t = time.time(); ask(s, SESSION, "catalog/catalog_service_wait", ARGS(300)); print("one wait of 300 ms:", round(time.time() - t + 0 * len(a := answer(s)), 2), a[:2].hex(), a[2:][:90])

bad = False
for method in ["router/router_info", "lazy/lazy_list"]:
    bar, out = multiprocessing.Barrier(PROGRAMS), multiprocessing.Queue()
    all_ = [multiprocessing.Process(target=program, args=(method, bar, out)) for _ in range(PROGRAMS)]
    [p.start() for p in all_]; got = [out.get(timeout=70) for _ in all_]; [p.join() for p in all_]
    n, want = sum(g[0] for g in got), PROGRAMS * EACH * ROUNDS
    print(f"{method}: {n} of {want} answered, the slowest {EACH} after {max(g[1] for g in got):.2f} s")
    bad |= n != want
CALLS, MS = 100, 3000
ended, n, slowest, took = waiting(CALLS, MS)
print(f"{ended} of {CALLS} calls that wait {MS} ms ended after {took:.1f} s; meanwhile {n} short questions, the slowest {slowest * 1000:.0f} ms")
bad |= ended != CALLS or n < 50 or slowest > 0.5
sys.exit(bad)
