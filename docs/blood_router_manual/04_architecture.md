# Architecture and Performance

Blood Router packs the entire `hero_router` control plane, data plane, and Mycelium overlay into a single native Blood executable (`hrouter`) with non-blocking parked-call concurrency and low memory overhead.

## System Map

The diagram below maps how Blood Router's ingress doors, core engine, overlay transport, and Navigator apps fit together.

```mindmap
# Blood Router (hrouter)
- Ingress Doors
  - Binary Unix socket (rpc_bin.sock)
  - HTTP Unix socket (rpc.sock)
  - Loopback TCP :9988 (guards + SSE)
  - OpenAI / Anthropic /v1/*
  - MCP Gateway (/local/mcp)
- Core Engine
  - JSON to packed binary codec (json_wire)
  - Parked async calls (30 ms fast path)
  - SQLite state + Catalog DB
  - ChaCha20-Poly1305 Secrets (OpenSSL 3)
  - Closed-by-default access (may_call)
- Overlay and Storage
  - Embedded Mycelium (TCP + QUIC + Babel)
  - Noise_IKpsk1 peer pairing
  - Remote sockets ($PATH_SOCKETS/<peer>)
  - Drop Pools (BLAKE3 /drops/<hash>)
  - Isolated Vaults (X-VID registry)
- Navigator Apps (happs2)
  - Router console (happs2/router)
  - Vaults manager (happs2/vaults)
  - Ledgers (happs2/ledgers)
```

## Key Differences from the Rust Router

Blood Router has the contract of `hero_router`: **22 domains** and **629 RPC methods** on 1 January 2027 (`hrouter services` counts them), in one program of some 26 MB. It can run beside the Rust router for testing, or [take its place](05_cli_and_operations.md#taking-over-from-rust-hero_router). What it does otherwise:

- **OpenSSL 3 for secrets:** Secrets use ChaCha20-Poly1305 through system OpenSSL 3 (`libcrypto.so.3` on Linux; statically linked inside `hrouter` on macOS). The master key lives beside the database in `<database>.key` (mode `0600`) and is sealed by the macOS Secure Enclave when available.
- **No Foundry startup cycle:** Vault definitions and OSIS storage paths are kept directly in the router's SQLite database so the router boots cleanly before Foundry starts.
- **Live discovery and fresh codegen:** Listed services reflect active sockets right now, and Python/JavaScript/hflow clients are generated fresh from the live schema on every request rather than served from stale disk caches.
- **Smaller and faster to build:** See the measurements below.

## Non-Blocking Parked Calls

Long-running RPCs, remote peer calls, and AI completions can stay open for minutes while fast local queries must still complete in sub-millisecond time. Blood Router keeps worker threads free using two complementary mechanisms:

- **30 ms parking (`server/parked.blood`):** When a worker forwards a call to a local service or remote Hero, it waits up to 30 ms for an immediate reply. If the reply has not arrived yet, the call is parked onto a single shared listener task and the worker thread immediately serves the next request.
- **Bounded waiting pools:** Operations that must hold a worker (remote page fetches, AI inference calls capped at 32 concurrent waiters, and long-wait RPCs such as `catalog_service_wait`, `job_wait`, and `ensure_wait`) are gated so burst traffic queues cleanly without starving health checks or interactive screens.

## Performance: Blood Router vs. Rust `hero_router`

Both routers were benchmarked side by side in identical two-core containers (`make -C integration_tests/e2e performance`, 785,412 verified responses with zero errors; full methodology in `docs/performance.md`).

```chart
type  = "bar"
title = "Forwarded RPC Throughput (requests/sec, median of 4 runs)"
x     = ["1 conn", "8 conns", "64 conns", "256 conns"]

[[series]]
name = "Rust hero_router"
data = [735, 1444, 1928, 1399]

[[series]]
name = "Blood Router (hrouter)"
data = [3303, 6904, 21698, 11476]
```

```chart
type  = "bar"
title = "Footprint Comparison (MB, lower is better)"
x     = ["Memory at rest", "Memory after load", "Binary size"]

[[series]]
name = "Rust hero_router"
data = [184, 158, 141]

[[series]]
name = "Blood Router (hrouter)"
data = [49, 65, 24]
```

### Latency, CPU, and Overlay Summary

<!-- mdbooklet:avoid-break-start -->
| Metric | Rust `hero_router` | Blood Router (`hrouter`) | Improvement |
|---|--:|--:|--:|
| Forwarded call, 64 connections (p50 / p99) | 33.64 / 69.24 ms | **5.28 / 21.05 ms** | 6.4× lower p50 |
| Router CPU per forwarded call (64 conns) | 693 µs | **95 µs** | 7.3× less CPU |
| `/health` latency while a service hangs | 43 ms | **8 ms** | 5.4× faster |
| Clean release compile time (16-CPU host) | 585 s | **27–34 s** | ~18× faster |
| Direct Mycelium RTT, 64 B / 64 kB (`pair`) | 2 ms / 10 ms (via relay) | **0.26 ms / 0.78 ms** | Direct LAN link |
<!-- mdbooklet:avoid-break-end -->

> **Benchmark note:** The Rust release build in the comparison was compiled with `opt-level = "z"` for size and includes extra legacy features (per-service web servers and WebSockets) not carried by `blood_router`. The direct Mycelium comparison reflects local LAN discovery enabled in Blood versus public relay routing in the live Rust comparison (`docs/mycelium_performance.md`).
