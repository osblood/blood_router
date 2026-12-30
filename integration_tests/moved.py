"""A name of another Hero gets another key while a program holds its connection, as after a new box with an old name.

moved.py PROGRAM SERVICE SOCKET SESSION PING SID KEY NAME     The row SID (KEY, NAME) is deleted, then NAME gets a key that
nobody has, and then KEY again. The connections that were open must end each time, and a new one must reach the Hero.
"""
import json
import os
import socket
import struct
import subprocess
import sys

program, service, path, session, ping, sid, key, name = sys.argv[1:]
NOBODY = "7c" * 32


def call(domain, method, params):
    out = subprocess.run([program, "call", service, domain, method, json.dumps(params)], capture_output=True, text=True, timeout=60)
    if out.returncode:
        sys.exit(f"{method}: {out.stdout}{out.stderr}")
    return json.loads(out.stdout)


def connect():
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(5)
    s.connect(path)
    return s


def exactly(s, n):
    out = b""
    while len(out) < n:
        more = s.recv(n - len(out))
        if not more:
            raise ConnectionError
        out += more
    return out


def ask(s, body):
    """The status of the answer, or `closed`."""
    try:
        s.sendall(struct.pack("<I", len(body)) + body)
        return exactly(s, struct.unpack("<I", exactly(s, 4))[0])[1]
    except ConnectionError:
        return "closed"
    except TimeoutError:
        return "no answer"


def ended(s):
    """Whether the router closes it, without being asked anything."""
    try:
        return "closed" if s.recv(1) == b"" else "data"
    except ConnectionError:
        return "closed"
    except TimeoutError:
        return "open"


def named(k):
    return call("remoting", "remote_router_set", {"data": {"pubkey": k, "name": name, "ui_source_local": False}})


def opened():
    s = call("sessions", "session_open_local", {"req": {"service": "test", "hero": name, "clients": [{"service": "hero_proc", "commit": []}]}})
    return bytes(s["rpc_session"])


PING = lambda s: b"\x22" + s + bytes.fromhex(ping) + b"\x01"
out = {}
one = connect()
out["before"] = ask(one, PING(bytes.fromhex(session)))
call("remoting", "remote_router_delete", {"sid": sid})
out["held"] = ended(one)
out["socket_gone"] = not os.path.exists(path)
other = named(NOBODY)
opened()
two = connect()
assert ask(two, b"\x2f") == 0
call("remoting", "remote_router_delete", {"sid": other})
out["other"] = ended(two)
named(key)
last = opened()
out["back"] = ask(connect(), PING(last))
print(json.dumps(out))
