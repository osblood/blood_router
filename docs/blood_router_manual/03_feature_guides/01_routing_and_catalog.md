# Routing, Services, and MCP Catalog

Blood Router exposes every local and remote Hero service through uniform node-first URLs, binary Unix sockets, live Server-Sent Events (SSE), and an automatic Model Context Protocol (MCP) gateway for AI agents.

## Node-First Routing and Ingress Doors

All callers address services with the same `<node>/<service>/<surface>` structure, whether calling locally or across the Mycelium overlay network:

<!-- mdbooklet:avoid-break-start -->
| Door | Endpoint / Path | Purpose |
|---|---|---|
| **Binary Unix socket** | `$PATH_SOCKETS/local/<svc>/rpc_bin.sock` | Fastest packed binary RPC for local Hero services and `hrouter call` |
| **HTTP Unix socket** | `rpc.sock` → `/local/<svc>/api/<domain>/rpc` | JSON-RPC 2.0, `openrpc.json`, and `/health` over local socket |
| **Local TCP port** | `127.0.0.1:9988` (or `HROUTER_PORT`) | Browser UIs, OpenAI/Anthropic `/v1/*` clients, MCP clients, and `/drops/<hash>` |
| **Remote peer calls** | `/<peer>/<svc>/api/<domain>/rpc` | Transparently forwards requests to paired Heroes by peer name or `destination` |
| **MCP gateway** | `/local/mcp`, `/local/<svc>/mcp`, `/local/mcp/<svc>[/<domain>]` | Exposes every OpenRPC method as an MCP tool plus `find_tool` discovery |
| **Live SSE streams** | `text/event-stream` on declared `@sse` routes | Streams vault changes, service jobs, AI tokens, and pub/sub topics (up to 256 concurrent streams per door) |
<!-- mdbooklet:avoid-break-end -->

### Local TCP Security Guards

The loopback TCP port (`127.0.0.1` and `[::1]`) enforces strict local isolation:

- **Process-owner verification:** Only processes owned by the same user account are permitted (on macOS, even `root` connections are rejected if they do not match the account's process table via `server/peer.c`).
- **Host and origin validation:** Requests with unrecognized `Host` headers (outside `localhost`, `127.0.0.1`, `[::1]`, or `ROUTER_ALLOWED_HOSTS`) or cross-site browser origins are rejected.
- **Secret unlock codes:** Browser requests for secret values require an explicit 10-minute unlock code issued by the router.

## Idle Sleep and Wake-on-Demand

Under **Services → Sleep**, Blood Router can stop idle non-core services after a configured period of inactivity to conserve RAM and CPU. When a new request arrives for a sleeping service, the router runs its dependency wake plan, starts the service through `hero_proc`, and forwards the held request once the socket answers. Any failed wake appears immediately in the **Overview → Needs attention** feed with a link to *Sleep history*.

## Service Catalog, MCP Gateway, and Global Search

Blood Router maintains a dedicated SQLite catalog (`<name>_catalog.sqlite`) that deduplicates every service, domain, method, and schema type across local and remote locations.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 3: The MCP and Catalog view showing indexed local and remote locations (19 local services, 175 domains, 4,020 methods) with interactive browsing." -->
![MCP and Catalog browser in Hero Router](../img/06_catalog.png)

Use the four tabs under **MCP and catalog** to discover and test APIs without leaving Navigator:

- **MCP gateway** — lists every service currently exposing MCP tools (e.g., 19 services serving 4,020 tools) and lets you inspect the exact tool schemas an AI agent sees.
- **Agent log** — shows recent in-memory MCP tool invocations and 404/unmatched paths for quick debugging.
- **Catalog** — browse indexed services, domains, and methods across `local` and scanned remote peers, toggle *Include declared, not running*, and inspect expanded input/output schemas.
- **Ask in plain words** — powered by the `intent` domain, matches everyday phrases (for example, *"list unpaid invoices"* or *"pair a peer"*) to the best service, domain, or method.

Press **⌘K** (or click the top search bar) from any screen in the Router app to run the same global search across services, methods, and peers.
