#!/usr/bin/env python3
"""Many short connections to a router, for settings.sh: the numbers of closed sockets are given out again at once, so one that
is closed twice hits somebody else. settings.py SOCKET SECONDS"""
import socket, sys, threading, time
end, bad, good = time.time() + float(sys.argv[2]), [], [0] * 24


def run(n):
    while time.time() < end:
        try:
            s = socket.socket(socket.AF_UNIX)
            s.settimeout(5)
            s.connect(sys.argv[1])
            s.sendall(b"GET /health HTTP/1.1\r\nhost: localhost\r\nconnection: close\r\n\r\n")
            a = b""
            while b := s.recv(65536): a += b
            s.close()
            if a.startswith(b"HTTP/1.1 200"): good[n] += 1
            else: bad.append(repr(a[:80]))
        except OSError as e: bad.append(str(e))


all_ = [threading.Thread(target=run, args=(n,)) for n in range(24)]
for t in all_: t.start()
for t in all_: t.join()
print(sum(good), "short connections,", len(bad), "without an answer", sorted(set(bad))[:3])
sys.exit(1 if bad else 0)
