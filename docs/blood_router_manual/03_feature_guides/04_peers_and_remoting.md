# Peers, Remoting, and Mycelium

Blood Router turns isolated Hero machines into a mutually authenticated mesh. You name remote Heroes once, pair them cryptographically, grant least-privilege access rules, and then call their services or browse their UIs as naturally as local ones.

## Managing Peers and Remoting

Open **Access → Remotes** to view every remote Hero your router knows, its 64-hex router key, live reachability and round-trip latency, what access level you hold on that peer, and 48-hour call/error counts.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 6: The Access → Remotes view showing paired Hero peers, truncated 64-hex keys, live reachability and RTT, granted access levels, and 48-hour call metrics." -->
![Remotes and peer status in Hero Router](../img/04_remotes.png)

### Pairing and Least-Privilege Grants

- **Naming grants nothing:** Adding a peer under **Remotes** gives it a friendly URL prefix (`/<peer>/<service>/...`) so *you* can call *it*, without granting that peer any access back into your Hero.
- **One-time pairing & invites:** Pair two Heroes using one-time passwords or expiring invites over `Noise_IKpsk1` bound to each router's 64-hex key.
- **Automatic permission refresh:** Every 15 minutes, Blood Router refreshes what services and methods each reachable peer grants to your Hero.
- **Remote service sockets:** Active remote sessions materialize local Unix sockets at `$PATH_SOCKETS/<peer>/<service>/rpc_bin.sock`. Local tools and apps send packed binary RPC frames straight into that socket, and Blood Router chunks and forwards large payloads transparently across the network.

## Embedded Mycelium Overlay Network

Blood Router embeds the `mycelium_node` engine directly in the `hrouter` binary — no separate Mycelium daemon or TUN interface is required for Hero-to-Hero RPC and messaging. Open **Network → Mycelium** to monitor your node's overlay address, public key, and live peer connections.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 7: The Network → Mycelium view showing the embedded node status, overlay address, active TCP/QUIC peer links, and per-host traffic counters." -->
![Embedded Mycelium network view in Hero Router](../img/07_network.png)

Key capabilities of the embedded Mycelium engine:

- **TCP and QUIC transports:** Listens on both TCP and UDP on the same port (`tcp://addr:port` or `quic://addr:port`). Use QUIC on lossy links so a single dropped packet does not stall unrelated streams.
- **Automatic discovery and routing:** Connects to ThreeFold public relays, `extra_peers`, and LAN peers discovered automatically, computing optimal paths via Babel and forwarding up to 16 MiB messages directly between peers.
- **UI caching (`uicache`):** When you open a remote Hero's web screens through your router, static assets are cached under `~/hero/var/<name>/uicache` and revalidated every 10 minutes.

## Drop Pools and Topic Messages

Under the remaining tabs of **Network** (**Sockets**, **Messages**, and **Drop pools**):

- **Drop pools (`droppool`):** Content-addressed file storage keyed by BLAKE3 hash and served at `/drops/<hash>` (supporting byte-range reads and streaming without `Content-Length` for drops over 4 MiB). Heroes can form replicated pools with invitations, consensus logs, and automatic repair.
- **Topic messages (`messages`):** Publish, subscribe (`topic_watch`), and reply to structured messages between Heroes on named topics, governed by `remoting` write grants.
