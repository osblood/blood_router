# Overview

Blood Router (`hrouter`) is the single entry door of a Hero node: it discovers local services, enforces caller access, routes JSON-RPC, MCP, and AI model requests, safeguards encrypted secrets, connects peers over an embedded Mycelium overlay network, and isolates app workspaces into vaults.

> **Part of Hero OS.** [Hero OS](https://bloodos.twin.tf/hero-os/) is all our apps together: one place to work for people and agents, on a machine that is yours. `hrouter` is one of them. It is the door that every call goes through.

Written in Blood, `blood_router` implements the complete `hero_router` contract — all **21 domains** and **596 RPC methods** — in one self-contained ~24 MB binary. It can run side by side with the legacy Rust `hero_router` for testing, or replace it in place with automatic verification and rollback (`make take-over`).

<!-- mdbooklet:image width="100%" align="center" caption="Figure 1: The Hero Router Overview screen in Hero Navigator, summarizing live services, reachable peers, hourly AI traffic, and actionable health alerts." -->
![Hero Router Overview dashboard](./img/01_overview.png)

## What Hero Router Does for You

Every interactive app, CLI tool, AI agent, and remote Hero talks through the router rather than wiring directly into dozens of individual service sockets.

<!-- mdbooklet:avoid-break-start -->
| Area | What it manages | Where you use it |
|---|---|---|
| **Services & Routing** | Auto-discovers local service sockets, translates JSON to packed binary RPC calls, streams SSE events, and sleeps/wakes idle services | Router app → *Services*, *Sleep*; `hrouter call` |
| **AI Models & Failover** | Centralizes cloud and local AI providers, ordered failover roles (`fast`, `pro`, `expert`, `embed`), and OpenAI/Anthropic HTTP endpoints | Router app → *AI models*; `/v1/chat/completions`, `/v1/messages` |
| **Secrets & Signing** | Stores encrypted credentials (ChaCha20-Poly1305), manages OpenPGP/NEAR signing masters, audit logs, and SSH `authorized_keys` | Router app → *Secrets*, *Signing*, *SSH keys* |
| **Peers & Overlay Network** | Pairs with other Heroes via 64-hex keys, enforces per-peer grants, and runs an embedded Mycelium TCP/QUIC overlay with Drop Pools | Router app → *Access*, *Network* |
| **MCP & Service Catalog** | Indexes every local and remote method in SQLite, serves MCP tools to AI agents, and matches plain-language intent queries | Router app → *MCP and catalog*; `/local/mcp` |
| **Isolated Vaults** | Separates personal, project, and company workspaces by mapping Foundry and Git repositories per `X-VID` vault | Vaults app (`happs2/vaults`) |
| **Apps on a Ledger** | One address for an app at many nodes of a ledger: signs for you within limits, asks you for the rest, and goes around a node that is gone | `ledgers` domain, `/<group>/<app>/api/...` |
<!-- mdbooklet:avoid-break-end -->

## Two Built-In Navigator Apps

Blood Router carries two native Hero Navigator (`hnav`) applications inside `services/hero_router/happs2/`:

- **Router (`happs2/router`)** — the full operator and end-user console for monitoring services, checking *Needs attention* alerts, managing AI providers and failover roles, pairing peers, inspecting secrets, browsing the MCP catalog, and watching Mycelium links.
- **Vaults (`happs2/vaults`)** — a focused workspace manager for creating, previewing, inspecting, archiving, and removing isolated data vaults on your Hero.

Both apps include a live node switcher in the top bar (*This Hero (local)* and any reachable remote peer) so you can inspect local and remote Heroes from the same window.

## Key Differences from the Rust Router

Blood Router preserves wire and contract compatibility with `hero_router` while simplifying deployment and runtime overhead:

- **Audited OpenSSL 3 encryption for secrets:** Secrets use ChaCha20-Poly1305 through system OpenSSL 3 (`libcrypto.so.3` on Linux; statically linked inside `hrouter` on macOS). The master key lives beside the database in `<database>.key` (mode `0600`) and is sealed by the macOS Secure Enclave when available.
- **No Foundry startup cycle:** Vault definitions and OSIS storage paths are kept directly in the router's SQLite database so the router boots cleanly before Foundry starts.
- **Live discovery and fresh codegen:** Listed services reflect active sockets right now, and Python/JavaScript/hflow clients are generated fresh from the live schema on every request rather than served from stale disk caches.
- **Smaller, faster binary:** At ~24 MB on disk and ~49 MB RSS at rest, `hrouter` compiles from scratch in roughly 30 seconds and delivers 4×–11× higher forwarded RPC throughput under concurrency (see [Architecture and Performance](./04_architecture.md)).
