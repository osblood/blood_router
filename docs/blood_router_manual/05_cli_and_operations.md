# CLI and Service Operations

The `hrouter` binary combines the daemon (`--server`), `hero_proc` lifecycle commands, live service inspection, and ad-hoc JSON-RPC calls into a single executable.

## Command-Line Reference

<!-- mdbooklet:avoid-break-start -->
| Command | Purpose |
|---|---|
| `hrouter --server` | Run the router server in the foreground |
| `hrouter --server NAME FILE` | Run an isolated instance under a custom service name and SQLite database path (for testing) |
| `hrouter --start \| --stop \| --restart` | Manage the router through `hero_proc` (or `screen` if `hero_proc` is unavailable; add `--screen` to force `screen`) |
| `hrouter --status [--json]` | Check whether the router is running (exit code `0` running, `3` stopped) |
| `hrouter --health [--json]` | Query the running router's health endpoint |
| `hrouter --list [--json]` | List all running instances of this binary |
| `hrouter --logs [-n 200] [-f]` | Show the last `N` log lines or follow live logs |
| `hrouter --info [--json]` / `--version [--json]` | Print service identity, version, and embedded commit hash |
| `hrouter --meta` | Print embedded OSchemas, happs, happs2, and flows as JSON |
| `hrouter --register` / `--delete` | Register with or remove from `hero_proc` (preserves binary and data) |
| `hrouter services [NAME]` | List all local services with method-ID verification, or list every method and binary ID of one service |
| `hrouter call SERVICE DOMAIN METHOD [JSON]` | Send one JSON-RPC call to any local service as this Hero. `NAME/SERVICE` is one at another place in the folder of sockets, such as an app of a ledger: `christoph/coin` |
<!-- mdbooklet:avoid-break-end -->

## Environment Variables

Configure runtime behavior without recompiling by setting these environment variables before starting `hrouter`:

<!-- mdbooklet:avoid-break-start -->
| Variable | Default | Effect |
|---|---|---|
| `HROUTER_PORT` | `9988` (first free port) | Overrides the starting loopback TCP port (`127.0.0.1` / `[::1]`) |
| `ROUTER_ALLOWED_HOSTS` | Loopback only | Additional `Host` header values permitted on the local HTTP door |
| `ADMINS` | Empty (merged with `ADMINS` secret) | Comma-separated 64-hex public keys granted `admin` role |
| `HROUTER_OWN_SESSIONS` | `0` | Set to `1` to keep sessions in this router's own table during standalone tests |
| `HROUTER_STANDS_IN` | Unset | Set to `1` when standing in for `hero_router` during rehearsal or cutover |
| `PATH_VAR` | `~/hero/var` | Base data directory for SQLite stores, drops, and UI cache |
<!-- mdbooklet:avoid-break-end -->

## Taking Over from Rust `hero_router`

Blood Router provides a safe, reversible cutover workflow so you can migrate an existing Hero account without risking downtime or data loss:

```bash
cd ~/hero/code/blood_router

# 1. Rehearse on a copy of hero_router's database under a test name
make rehearse

# 2. Swap in Blood Router (rehearses, backs up store, compares 31 live answers,
#    and rolls back automatically if anything fails to answer)
make take-over

# 3. Revert to the saved Rust hero_router and its prior store at any time
make give-back
```

`make take-over` is also the standard way to upgrade an account already running Blood Router to a freshly built release.

## Testing and Verification Targets

Run the built-in test suites from the repository root:

```bash
make check                          # Schema gen check, linter, and unit tests (offline)
make test-integration               # Live integration tests against a test router instance
make test-compat                    # Side-by-side response comparison with Rust hero_router
make -C integration_tests drops     # Drop Pool replication tests across two routers
make docs-check                     # Validate manual page ordering
make docs-build                     # Build PDF and ebook into ~/Downloads/blood-router-manual/
```

## macOS Operational Notes

- **Building vs. running:** Compiling on macOS requires `brew install openssl@3` so `make openssl` can copy `libcrypto.a` statically into the binary. Once built, `hrouter` has zero runtime Homebrew dependency.
- **Process verification:** Because macOS restricts `SO_PEERCRED`-style socket owner checks on loopback TCP, `hrouter` verifies local TCP callers against the active user's process table (`server/peer.c`). First connection from a new process adds ~4 ms; subsequent connections add ~0.01 ms.
- **Secure Enclave backups:** Because `<database>.key` is sealed to the local Mac's Secure Enclave, always keep a passphrase-encrypted secret export (`Secrets → Backup…`) before migrating to another machine.
