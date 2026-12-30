# blood_router

The service `hero_router`, written in [Blood](https://github.com/anomalyco/blood). It has the same contract
(`services/hero_router`, 21 domains, 596 methods) and a name of its own, so it runs **beside** the Rust router. It does
not replace it yet: see [what works](#what-works).

```sh
make run                 # build, install as ~/hero/bin/hrouter, start it through hero_proc
hrouter --status
hrouter services         # every service here, and whether its methods have the ids we give them
hrouter call hero_proc system ping
hrouter call hero_router services service_probe '{"req":{"service":"hero_db"}}'
```

## What works

| Part | State |
| --- | --- |
| JSON to packed calls and back, for any service, from its own definitions (`lib/json_wire`) | done; the same method ids as each running service |
| `services` | list, find, get, OpenRPC and probe, from the sockets that are here. Not: metadata, happs, documents, kill, stale list, manifest sync |
| `router` | status, info, whoami, surfaces (methods only, not pages). Not: logs, MCP, drive, upgrade, restart |
| `sessions` | open, get, may, close. Not: another Hero, groups, the rights of another machine (it has none until `remoting` is written) |
| `users` | the rows with their rules, `user_view_*`, `user_mine`. Not: connecting devices, guest passes, callers |
| `aimodels`, `deployer`, `droppool`, `remoting`, `secrets` | closed, also their generated row methods: without their rules a secret would be stored as plain text |
| `catalog`, `codegen`, `intent`, `lazy`, `messages`, `mycelium`, `servicedir`, `signing`, `sshkeys`, `uicache`, `usage`, `vault` | not written: every method says so |
| The TCP door: `/<node>/<service>/api/<domain>/rpc`, pages, MCP, live streams | not written |

A method that is not written answers `` `name` is not written yet `` (-32601).

## Who may call

`may_call` in `server/main.blood` is closed: only this Hero and its admins may call, except for the methods in `OPEN`.
A new method is therefore closed until somebody opens it. The five methods of `sessions` take no session, because a
program asks them before it has one; only programs of this Hero can open the socket.

Who a session belongs to is asked at `hero_router`, as every Blood service does. Before this program can take over that
name, `lib/rpcbin` needs a way to look in our own table: a router that asks its own socket can wait for itself.

## Differences from Rust

- The title and description of a service come from what the service carries, not from a checkout.
- A service is one that has a socket now. Rust also lists those that were declared or seen before.
- Changing `user_key` of a user is ignored; Rust refuses it.

## Tests

| Command | What it shows |
| --- | --- |
| `make check` | generated code, linter, unit tests. They need no service |
| `make test-integration` | the program under hero_proc as `test_hero_router_blood`, asked over its socket |
| `make test-compat` | the same questions to `hero_router` and `blood_router`, both running |
| `make -C integration_tests clean` | takes the test service and its databases away |

## Layout

`server/` is the service (`<domain>_live.blood` is ours, `gen/` is generated), `bin/` its `main`, `lib/json_wire` our
library, the rest of `lib/` a copy of `blood_lib` that `make` fetches. `make contract` copies the contract again.
