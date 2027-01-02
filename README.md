# blood_router

The service `hero_router`, written in [Blood](https://github.com/anomalyco/blood). It has the same contract
(`services/hero_router`, 22 domains, 629 methods on 1 January 2027) and a name of its own, so it can run **beside** the Rust router, and it can
take its place: since 30 December 2026 it is `hero_router` on the accounts builder and root. See [what works](#what-works).

```sh
make run                 # build, install as ~/hero/bin/hrouter, start it through hero_proc
hrouter --status
hrouter services         # every service here, and whether its methods have the ids we give them
hrouter call hproc system ping
hrouter call hrouter services service_probe '{"req":{"service":"hero_db"}}'
```

In the place of `hero_router` on an account:

```sh
make rehearse            # on a copy of what is stored, under a test name: do both say the same?
make take-over           # rehearses, keeps a copy, swaps, compares 31 answers, and goes back by itself when it does not serve
make give-back           # the kept hero_router in Rust again, with its store of before
```

`make take-over` also puts a new version in place. Tests with servers are in `integration_tests` (`make -C integration_tests`):
`steps`, `signing`, `network`, `drops`, `settings`, `crowd` (many new sessions at once) and `doorway` (many calls that wait).

## Calls that wait

A call may wait for minutes, and there are only so many threads. So a worker that sends a call on waits 30 ms for its answer
and then parks it (`server/parked.blood`): one task listens for the answers of all parked calls. That is so at the doors
(`server/lane.blood`), for calls from other Heroes (`server/near.blood`) and for calls to them (`server/lines_out.blood`).
What still waits with a worker has a limit, so that others always find one free: pages of other Heroes, models and tools at the
doors, and this router's own `catalog_service_wait`, `job_wait` and `ensure_wait`. Such calls wait in line when there are many.

## What works

| Part | State |
| --- | --- |
| JSON to packed calls and back, for any service, from its own definitions (`lib/json_wire`) | done; the same method ids as each running service |
| `services` | list, find, get, OpenRPC and probe, from the sockets that are here; the reference in markdown; what each service carries (files, apps, flows), read from the service itself; sockets nobody listens on; the registry, through `lab services sync`. `service_kill` and `discovery_clean` are written, but no test runs them, since they take away sockets of this Hero. `service_html` is one page with its styles and script inside; those come from the store that `hero_router` fills (`~/hero/var/cache/webserver/static`), because nothing is fetched from the internet here |
| `router` | status, info, whoami, the placed pages somebody may open, surfaces (methods only, not pages), restart, shutdown (`hero_proc` starts it again after both), the log of MCP and of addresses that led nowhere, which are in memory. The network drive (`drive_open`): files of a person's vaults as WebDAV on 127.0.0.1, with a key in the address; real files were not tried yet. `router_upgrade` has hero_reflex build and install other services; it refuses this router itself, which the farm does not build, and a real upgrade was not tried |
| `sessions` | complete. More here than in Rust: `session_caller` says which program of this machine asked, for a call that the router passed to `hero_proc`; `hero_proc` writes that in its log. A session for another Hero gives its services a socket here, `$PATH_SOCKETS/<that Hero>/<service>/rpc_bin.sock`: packed calls go over the network as they are, large ones in pieces, in the frames of `hero_router`, and other Heroes may call here the same way. Tried in both directions between two of these, and towards a `hero_router`. Nobody is in a group: `hero_router` keeps groups in memory and nothing there fills them, so both say no |
| `users` | the rows with their rules, views, devices and their grants, who is behind a call, guest passes. `user_connect`: a device of a person connects with a signature of their working key; `user_connect_out/_to`: this Hero does the same at another, as the person who owns it. Removed devices stay out until they pair again |
| `remoting` | the other Heroes this one knows, what each may do here (grants, `ADMINS`, rules, the open methods), profile, views. Pairing with a one-time password or an invite (`Noise_IKpsk1`, as in `hero_router`), with the key of the node. Other Heroes are asked every quarter of an hour what we may do there. `connection_open`: another Hero at a port of its own on this machine. |
| `vault` | the registry and where each app keeps its data in a vault, all in the database of this router, `vault_watch`, and `?vid=` or `X-VID` at the door. **Not as `hero_router`:** Foundry is never asked, because Foundry needs a router to start. `vault_osis` gives an app its place at the first ask (repository, `_osis/<category>/<instance>`), also the communicator in every vault, and the app makes both in Foundry itself; `vault_instance_create` sets another place, for data that came with a repository; an entry whose patterns name the address goes before one with `*`. Methods about what is in Foundry (`vault_foundry_*`, `vault_collections`) refuse and say so; `vault_repo_add` adds only the entry, and `vault_reset` takes away vaults, never repositories. A name given to a repository, and the number of a vault, are not given to a later vault: apps remember a vault by its number for some seconds. Sharing is refused, as in Rust |
| `secrets` | the encrypted store, the log of who did what, encrypted copies out and in (the format of hero_router), which services use a secret, giving one from another Hero, the code that opens them to one browser for ten minutes, and sharing them with other Heroes of the same person: the key goes through a sealed talk, the secrets through a Foundry repository, in the files of `hero_router`. Only a router with the name `hero_router` makes that repository, so the tests do the group and not the files. Not: taking over what hero_proc or `hero_router` had |
| Notices to the owner | who paired, connected, got or lost access, invites, secrets, installs, a Hero that is away for half an hour, services that came, went or stopped: told through hero_communicator, with the words of `hero_router`. Only the router with the name `hero_router` tells; another writes it in its log. That a person really gets one was not tried: hero_communicator does not run here. Services are followed by what `hero_proc` says, not by their sockets, and a name in the contacts of a person is not looked for |
| `export`, `seed`, `apply`, `plan` | of `users`, `remoting` and `secrets` they are made, with the same files as `hero_router`. An `export` is only for a caller of this Hero itself. What was applied is remembered in the database, not in a file beside it. Translations in a file are not stored |
| `aimodels` | all of it, with the doors `/v1/chat/completions`, `/v1/messages` and `/v1/models`. Tested with a real model: chat, streams, tools, failover, the test of a model. Never tried, for lack of a key or a service here: vectors, order, speech, pictures, films, realtime, the search of the web, and the form of Anthropic towards Anthropic itself. A Hero reached by `peer:` goes through `hero_router`. At most 32 callers wait for a model at the same time; `ai_chat_start` waits for its turn |
| `droppool` | all: drops (files named by their BLAKE3 hash), pools of Heroes that keep copies for each other, invitations, the log all nodes agree on, repair and deletion, and `/drops/<hash>` at the door, whole or by range. The folders, files and messages are those of `hero_router`. Tried between two of these over the network, and reading out of a pool of Heroes with `hero_router`; a pool with nodes of both kinds was not tried (`make -C integration_tests drops`). A drop above 4 MiB is streamed without `content-length`; its size is in `x-hero-drop-size`. Only the router with the name `hero_router` uses `~/hero/var/drops` |
| `deployer` | all: nodes over SSH, in containers and those that joined already; stacks, deploys and their state, warm pools, claims, the pane of a node, and the Heroes of persons, which go when nobody used them for an hour. The scripts that run on a node are those of `hero_router`, letter for letter. Compared with it are the lists, the stacks and every refusal, and a Hero of ours was added, probed and removed as a node. **Not tried: making a Hero** in a container or over SSH, an install, a pool that fills, a claim. A script on another node goes through `hero_proc`, which asks `hero_router` for the way: a router with another name refuses that. Only the router with the name `hero_router` removes idle Heroes of persons and containers without a label |
| `intent` | all: which service, domain or method fits a request in plain words |
| `sshkeys` | all. Only the router with the name `hero_router` keeps `~/.ssh/authorized_keys`; any other refuses, because it would write back a key that was taken away in the first |
| `messages` | messages to another Hero on a topic, and those that come here: publish, receive, reply, state, live. For this Hero itself and its admins; who may write here is in `remoting`. Not: topics that a manifest gives to a service (no repo has one), and the node takes in messages on topics nobody asked for, so their sender hears nothing |
| `uicache` | all: the screens of another Hero are copied into `~/hero/var/<name>/uicache` as they are asked for, at our door and at the port of that Hero, and compared with it again every ten minutes. `hero_router` keeps its list of copies in the database, here it is read from the folder. Two that ask for the same new file at once both bring it |
| `mycelium`, `usage` | calls, pages, definitions and event streams of other Heroes at `/<name>/...`, or with `destination` in a call, and theirs here: each by the key of its node and by what `remoting` gives it. A Hero with `hero_router` in Rust and one with this understand each other. The node of Mycelium is in this program: the library `mycelium_node` of [blood_mycelium](https://forge.ourworld.tf/blood_code/blood_mycelium), where it is changed and tested. It has links over TCP and QUIC with the nodes of ThreeFold, those of `extra_peers` and those it finds on its own network (`discovery`), the ways of Babel, packets for others passed on, and messages of up to 16 MiB. It works with `mycelium_server` and the node in the Rust router. `traffic_get` and the page Mycelium tell how many messages went to whom, how fast answers came and what was lost. Not used here: its network device (TUN). Not in it: private networks, DNS and the SOCKS proxy. Who called what is counted for 48 hours. Not: MCP, web sockets and admin pages of another Hero |
| `ledgers` | the apps of a ledger as services of this Hero, through a client of `blood_ledger` that runs here. The client signs; this only lets the owner through and brings a yes. Tested with `integration_tests/ledger.sh`; [how to use it](docs/blood_router_manual/03_feature_guides/06_apps_on_a_ledger.md) |
| `lazy` | all: idle services are stopped, and the next request through the door starts them again, with what they need first. Only the router with the name `hero_router` stops and starts services. The table and the wake plans are compared with `hero_router`; a real sleep and wake was not tried yet |
| `codegen` | the clients and interfaces in Python and JavaScript, and the interface, the guides and the reference flow in hflow, jsflow and pyflow, all made anew for each call. `hero_router` keeps the clients on its disk and gives an old one after a service changed |
| `servicedir` | the services that can be here and what they do now, from the checkouts, the registry and `hero_proc`; named sets, tags and what a word stands for; jobs that start, stop, restart, delete and install, with their lines and a live stream. An install is always `lab`: the folder with ready builds of a supernode is not used. A refresh brings the registry, not the checkouts. The channel of the catalog is always development. `freshness_list` compares what is installed with the build farm, and `ensure_*` bring services up to date, one install after the other. The farm is another Hero: it is asked over the network, or through `hero_router` when this router does not use its own node. Not tried: `delete`, an install, a build that `ensure_run` asks for |
| `catalog` | what every service can do, in a database of its own (`<name>_catalog.sqlite`) where each method and type is there once: services, domains, documents, schemas with and without `$ref`, search by word and by type, versions, intent, and questions in SQL. Those run in a process of their own that is stopped after 2 seconds. A service is read again when its commit, version or methods change; hero_router keeps older texts as long as the methods are the same. A service that is gone stays, as one that does not run. Only this Hero. `location_rescan_repos` makes the documents of services that do not run here from the schemas of all checkouts, in some 5 seconds |
| `signing` | people (masters), their keys, signing, checking, messages, requests, policies, and approving a key of another device. The files are those of `hero_router`; it and `gpg` accept what we sign, and we read what `gpg` encrypts (`make -C integration_tests signing`). Keys are in the software vault or, on a Mac, in its Secure Enclave, also those that `hero_router` made there (`make -C integration_tests one_enclave`): no TPM or other chip, and no RSA in a certificate. Keys for accounts on NEAR are there too: a transaction is read before it is signed. A new device is linked with a key to scan (bonds, also for guest Heroes), a key is asked for from a master on another Hero through a sealed talk (X25519 with ML-KEM-768, checked with a vector that the Rust library made), and a signed policy goes to other Heroes |
| The HTTP door on `rpc.sock`: `/local/<service>/api/<domain>/rpc`, its `openrpc.json`, `/health` | works. An access key (`hk_...`) is refused as invalid: nothing gives one out, in `hero_router` neither. Any other `Authorization` header is let pass and not handed to the service |
| MCP | every service as tools at `/local/<service>/mcp` and `/local/mcp/<service>[/<domain>]`, and `find_tool` at `/local/mcp`. The tool lists are the same as those of hero_router. There is no stream from us to the agent (`GET` is refused, as MCP allows), and a service is not told that an agent calls |
| The TCP port | on `127.0.0.1` and `[::1]` only, the first free one from 9988 (`HROUTER_PORT` says another first one; a router with another name than `hero_router` or `blood_router` has a port only then). Programs of this account and of root come in, others are told no (on macOS root is told no too, see below); so are another host name (`ROUTER_ALLOWED_HOSTS` adds some), what a page of another site sends, and who asks for secrets without a code. That another account is told no was not tried with a real other account |
| Pages | the web app of a service (compressed, by range, with its theme and `ETag`), `docs`, `api`, `html`, the clients and the flow files, at the addresses of `hero_router`; compared with it by `compatibility_test/door.sh`. Not: a service with a web server of its own (`web.sock`, `admin.sock`) and websockets |
| Live streams | `text/event-stream` at the addresses the definitions give, over both doors. One task of each door follows them all; a reader who leaves 4 MB lying is dropped; at most 256 at once for each door |

A method that is not written answers `` `name` is not written yet `` (-32601).

## Who may call

`may_call` in `server/main.blood` is closed: only this Hero and its admins may call, except for the methods in `OPEN`.
A new method is therefore closed until somebody opens it. The six methods of `sessions` take no session, because a
program asks them before it has one; only programs of this Hero can open the socket.

Who a session belongs to is asked at `hero_router`, as every Blood service does. In the place of `hero_router` it looks in its
own table instead: a router that asks its own socket can wait for itself.

Between Heroes there are links over TCP and over QUIC: a peer is `tcp://address:port` or `quic://address:port`. The router listens for both on the same port number, TCP and UDP. QUIC is for lines that lose packets: there one lost packet does not hold up the others.

## Differences from Rust

- Secrets are encrypted with ChaCha20-Poly1305 by the OpenSSL 3 of the system (`libcrypto.so.3` must be there; on macOS it is inside the program), because the cryptography of Blood says itself that it is not audited. Rust uses XChaCha20-Poly1305.
- The key is in a file beside the database, `<database>.key`, for this account only (mode 0600). Rust also seals its key with the TPM or the Secure Enclave when there is one; here only the Secure Enclave of a Mac does that. On Linux a copy of both files gives the secrets; on a Mac they open on that machine alone, so keep an `export` for another one. When the file is gone the secrets are locked, and no new key is made.
- An encrypted copy that asks for more than 10 million rounds is refused, because opening it would keep the router busy. An import is one transaction: all of it or nothing.
- The key that names this Hero in builds and vaults is asked at `hero_router` and then kept. In `remoting` it is the key of the node this router uses.
- The title and description of a service come from what the service carries, not from a checkout.
- A service is one that has a socket now. Rust also lists those that were declared or seen before.
- Changing `user_key` of a user is ignored; Rust refuses it.

## On macOS

It needs `brew install openssl@3` to build, and nothing of Homebrew to run. What is different:

- macOS tells only programs of Apple whose connection it is. So the TCP port looks for the other end in the processes of this account
  (`server/peer.c`): what is not found there is refused, also when it is of root. A connection from a program that was not there before costs some 4 ms, the next ones 0.01 ms.
- Whether the discovery of other Heroes on the own network works was tried between two sockets on one Mac, not between two machines.
- `integration_tests/mac.sh` has the few commands that the tests miss there. `live`, `pair` and the containers were not tried.

## Tests

| Command | What it shows |
| --- | --- |
| `make check` | generated code, linter, unit tests. They need no service |
| `make test-integration` | the program under hero_proc as `test_hero_router_blood`, asked over its socket |
| `make -C integration_tests drops` | drops and pools, alone and between two routers over the network |
| `make test-compat` | the same questions to `hero_router` and `blood_router`, both running |
| `make -C integration_tests live` | takes the place of `hero_router` on this Hero for about 10 seconds, asks every service something, and puts it back. First `make -C integration_tests start` |
| `lab test --hflow --scenario vaults .` | a Hero in a container with this router, blood_foundry, blood_business and blood_planner: apps on vaults, about 25 seconds |
| `make -C integration_tests/e2e performance` | both routers in containers under the same load, about 4 minutes; writes [docs/performance.md](docs/performance.md) |
| `make -C integration_tests clean` | takes the test service and its databases away |

In the place of `hero_router` (30 December 2026, 11 seconds, `make -C integration_tests live`) 19 of the 20 services that ran gave their
answer; hflow_planner was stopped by `hero_proc` together with `hero_router`. Drops, signing keys, logins and containers stayed as they were.

## Layout

`server/` is the service (`<domain>_live.blood` is ours, `gen/` is generated), `bin/` its `main`, `lib/json_wire` our
library, `lib/mycelium_node` that of `blood_mycelium`, and the rest of `lib/` a copy of `blood_lib`; `make` fetches both. `make contract` copies the contract again.

## Licence

Apache License 2.0, see [LICENSE](LICENSE). Copyright 2026 Incubaid NV, Belgium. What comes from others is in [NOTICE](NOTICE).
