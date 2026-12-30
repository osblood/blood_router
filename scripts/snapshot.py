#!/usr/bin/env python3
"""A copy of a SQLite file as it stands at one moment, also while a router writes to it. Only this account can read it.
snapshot.py FROM TO"""
import os, sqlite3, sys
from_, to = sys.argv[1:3]
os.close(os.open(to, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600))
a, b = sqlite3.connect(f"file:{from_}?mode=ro", uri=True), sqlite3.connect(to)
a.backup(b)
# One file, without a journal beside it.
b.execute("PRAGMA journal_mode=DELETE")
assert b.execute("PRAGMA integrity_check").fetchone() == ("ok",)
b.close()
