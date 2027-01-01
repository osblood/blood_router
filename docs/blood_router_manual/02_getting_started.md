# Getting Started

You can inspect your Hero's services, open both Navigator apps, and run your first routed RPC call in under five minutes.

## Prerequisites

Before starting, confirm that the `hrouter` and `hnav` binaries are installed in `~/hero/bin`:

```bash
hrouter --version
hrouter --status
```

If `hrouter` is not built yet, compile and start it from the `blood_router` repository:

```bash
cd ~/hero/code/blood_router
make run
```

`make run` compiles the optimized binary, installs it to `~/hero/bin/hrouter`, and starts it under `hero_proc` (falling back to `screen` if `hero_proc` is not running).

## 5-Minute Walkthrough

Follow these five steps to tour the core features end to end.

### Step 1: Open the Router and Vaults Apps in Hero Navigator

Launch either built-in app directly with `hnav`:

```bash
# Open the main Hero Router console
hnav --app ~/hero/code/blood_router/services/hero_router/happs2/router

# Open the Vaults workspace manager
hnav --app ~/hero/code/blood_router/services/hero_router/happs2/vaults
```

When **Router** opens, the **Overview** screen displays five live summary tiles (**Running**, **Not running**, **Known**, **Peers**, and **AI calls 1 h**), a **Needs attention** alert panel with direct repair links, and quick-access cards for running services.

Both apps have a node switcher in the top bar (*This Hero (local)* and any remote peer that can be reached), so you can look at another Hero from the same window. A third app, **Ledgers** (`hnav --app hero_router/ledgers`), is described in [Apps on a Ledger](03_feature_guides/06_apps_on_a_ledger.md).

### Step 2: Check Running Services and Surfaces

Click **Services** in the left sidebar to inspect every discovered service, its health pill, exposed surfaces (`api`, `mcp`, `ui`, `admin`), domain and method counts, and idle-sleep state.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 2: The Services view showing all discovered services, their health state, exposed surfaces (api, mcp), domain and method counts, and live Rescan controls." -->
![Services list in Hero Router](./img/02_services.png)

Use the **Running / Not running / All** pills or the filter box to narrow the list, or click **Rescan** after starting a new service to refresh socket discovery immediately.

### Step 3: Verify AI Model Roles

Click **AI models** in the left sidebar and open the **Roles** tab. Roles map friendly names such as `fast`, `pro`, `expert`, and `embed` onto ordered failover lists of concrete models. Click **Check…** beside any role to verify that its primary model answers, or switch to **Try it** to send a quick test prompt through the router.

### Step 4: Check Peer Reachability and Access

Click **Access** in the left sidebar:

1. On **This router**, copy your 64-hex public key whenever another Hero needs to pair with yours, and check your caller role (`box`, `admin`, `peer`, or `stranger`).
2. Switch to **Remotes** to view paired Heroes, live latency (`reachable · 182 ms`), and what access your Hero has been granted on each peer.

### Step 5: Review Encrypted Secrets and Vaults

1. Click **Secrets** in the left sidebar to see which API keys and credentials are `set` versus `not set`. Values are never listed in bulk; you reveal or copy one secret at a time.
2. Open the **Vaults** app (`happs2/vaults`) to inspect **This Hero** (the default vault) or click **New vault** to create a dedicated workspace for a project or company.

## Your First CLI Calls

You can query services and send JSON-RPC requests straight from the terminal using `hrouter`:

```bash
# List every local service and verify method IDs
hrouter services

# Inspect the methods of one service
hrouter services hero_db

# Ping hero_proc over the binary RPC socket
hrouter call hproc system ping

# Probe a service through hero_router
hrouter call hrouter services service_probe '{"req":{"service":"hero_db"}}'
```

Every `hrouter call` translates your JSON arguments into packed binary RPC frames using the target service's live OpenRPC contract and prints the decoded JSON response.
