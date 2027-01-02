# Overview

**Blood Router is the door of your Hero: it finds every service, looks who asks, and brings each call to where it belongs.** A Hero is a machine, or an account on one, with many small services. The app is called `hrouter`.

> **Part of Hero OS.** [Hero OS](https://bloodos.twin.tf/hero-os/) is all our apps together: one place to work for people and agents, on a machine that is yours. `hrouter` is one of them. It is the door for every call from outside.

## Why we made it

Most systems give each service a web server, a login, an API and documentation of its own. So the same hard things are made twenty times, and twenty times a bit wrong. And when you want to give a colleague one thing, or change your AI provider, you have to do it in each app.

Here a service only does its work. It has one Unix socket, which is a file on your machine and no port in the network. Who asks, from where, and in which language is the job of the router. We had such a router in Rust, `hero_router`. This one is written in Blood, answers to the same calls, and can take its place.

## What it does

| Area | What you get | More |
|---|---|---|
| **Services** | it finds what runs, and gives each service an address for JSON, documentation, and clients in Python and JavaScript | [Routing](03_feature_guides/01_routing_and_catalog.md) |
| **Agents** | each method is a tool for an AI agent (over MCP), with a search in plain words | [Routing](03_feature_guides/01_routing_and_catalog.md) |
| **AI models** | one place for your providers and their keys. An app asks for a role such as `fast` or `expert`, and the next model takes over when the first fails | [AI models](03_feature_guides/02_ai_models_and_failover.md) |
| **Secrets and keys** | passwords and keys, encrypted, with a log of who asked for one. Signing, and the keys for SSH | [Secrets](03_feature_guides/03_secrets_and_identity.md) |
| **Other Heroes** | you call the service of a friend as if it were here. You say what they may call at yours | [Peers](03_feature_guides/04_peers_and_remoting.md) |
| **Vaults** | the data of a project or a company apart from your own | [Vaults](03_feature_guides/05_vaults.md) |
| **Apps on a ledger** | an app at many nodes, called as a service here. A client of the ledger signs for you within your limits; the router passes on, and brings your yes | [Ledgers](03_feature_guides/06_apps_on_a_ledger.md) |

There are three screens for it in the Navigator, the window of Hero OS: **Router** for all of the above, **Vaults**, and **Ledgers**.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 1: The Hero Router Overview screen in Hero Navigator, summarizing live services, reachable peers, hourly AI traffic, and actionable health alerts." -->
![Hero Router Overview dashboard](./img/01_overview.png)

## How it fits together

<!-- mdbooklet:image width="100%" align="center" caption="Everybody comes in by one door, and the services behind it need no door of their own" -->
![Who calls the router, and what the router calls](svg/parts.svg)

1. A script, an agent or another Hero comes to the router, each in its own language.
2. The router looks who it is and what they may do. Then it makes the small binary call that every service knows.
3. The answer goes back the same way. When a call goes to another Hero, the router there looks again whether you may.
4. An app on this machine goes straight to the socket of a service. The service then asks the router who is calling.
5. What the router has to remember is in SQLite files on your disk. The network between Heroes, Mycelium, is inside the app.

More in [Architecture and Performance](04_architecture.md).

## What makes it different

- **A new service can be used at once.** It carries the description of its methods, and the router makes the rest from it. Nobody writes a tool for an agent by hand.
- **Closed until you open it.** A new method of the router is for this Hero and its admins only, until somebody opens it. Another Hero gets what you name: a service, a part of it, or one method.
- **No app holds the key of an AI provider.** So you change the provider in one place.
- **The network is in it.** Two Heroes find each other by their key, without an account at a company between them.
- **Light for each call.** With 64 connections it used 95 µs of processor time for a small call, and our Rust router 693. That was on two cores of a busy machine, and the Rust one is built to be small, not fast. [How it was measured](04_architecture.md).

The Rust router still does some things that this one does not: WebSockets, and services that have a web server of their own. It also runs with 12 threads, and this one with 224.

## How far it is

- **It works:** since 30 December 2026 it is the router of two of our accounts. In a test that put it in the place of the Rust one, 19 of the 20 services that ran gave their answer. The other one had been stopped.
- **You can go back:** `make take-over` keeps a copy of the old router and its data, and `make give-back` brings them back.
- **Look out on Linux:** the key of your secrets is a file beside the database. Who copies both files has your secrets. On a Mac the key is sealed by the chip of that machine.
- **Never tried:** making a new Hero in a container or over SSH, putting a service to sleep for real and waking it, and the network drive with real files. Of the models, speech, pictures and films were not tried.

The [README](https://forge.ourworld.tf/blood_code/blood_router) has the state of each part.

## Where to go

| You want to | Read |
|---|---|
| see it in five minutes | [Getting Started](02_getting_started.md) |
| find a service, or let an agent use it | [Routing, Services, and MCP Catalog](03_feature_guides/01_routing_and_catalog.md) |
| choose AI models | [AI Models and Failover](03_feature_guides/02_ai_models_and_failover.md) |
| keep a secret, or decide who may call | [Secrets, Signing, and Access](03_feature_guides/03_secrets_and_identity.md) |
| work with another Hero | [Peers, Remoting, and Mycelium](03_feature_guides/04_peers_and_remoting.md) |
| know how it is made, and how fast it is | [Architecture and Performance](04_architecture.md) |
| run it, or put it in the place of the Rust one | [CLI and Service Operations](05_cli_and_operations.md) |
| look up a method | [Schemas](06_schemas.md) |
