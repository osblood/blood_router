"""Packed calls on a socket, as a program of this Hero makes them. Prints status, size and the text of an error.

packed.py SOCKET info | meta PART | call SESSION METHOD [TEXT] [TIMES]     TEXT: one text param; @N is N bytes of it
"""
import json
import socket
import struct
import sys


def varint(n):
    out = b""
    while n > 127:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])


def exactly(s, n):
    out = b""
    while len(out) < n:
        more = s.recv(min(n - len(out), 1 << 20))
        if not more:
            sys.exit(json.dumps({"status": -1, "text": "closed"}))
        out += more
    return out


path, what, *rest = sys.argv[1:]
times = 1
if what == "info":
    body = b"\x2f"
elif what == "meta":
    body = bytes([0x26, int(rest[0])])
else:
    text = rest[2] if len(rest) > 2 else ""
    data = b"a" * int(text[1:]) if text.startswith("@") else text.encode()
    params = varint(len(data)) + data if text else b""
    body = b"\x22" + bytes.fromhex(rest[0]) + bytes.fromhex(rest[1]) + b"\x01" + params
    times = int(rest[3]) if len(rest) > 3 else 1
s = socket.socket(socket.AF_UNIX)
s.settimeout(100)
s.connect(path)
for _ in range(times):
    s.sendall(struct.pack("<I", len(body)) + body)
    m = exactly(s, struct.unpack("<I", exactly(s, 4))[0])
out = {"status": m[1], "bytes": len(m) - 2, "times": times, "text": ""}
if m[1] != 0:
    out["text"] = m[2:].decode("utf8", "replace")
print(json.dumps(out))
