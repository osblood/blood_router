# Apps on a Ledger

**An app on a ledger is called as any other service of your Hero.** A client of the ledger, `hledger client`, signs for you and finds the nodes. The router shows each client that runs here, and passes calls on to it. The router signs nothing. The ledger itself is `blood_ledger`, still a prototype.

| Who | Does |
|---|---|
| the client | has the key, signs, keeps the limits, asks you, finds the fastest node and goes around one that is gone |
| the router | lets only you through, gives the screens of the apps to the Navigator, tells you that something waits, and brings your yes |

## Start a client

```bash
hledger client add ledgerabc --start start.json --free 100 --pay-a-day 20000
```

That is all: within some seconds `/ledgerabc/coin/api/coin/rpc` works, for every app on that ledger. More about clients is in the manual of Blood Ledger, on the pages about clients and limits.

The name has small letters, digits and `_`. A client and another Hero cannot have the same name here. If they do, `/<name>/` is the Hero.

## What you can ask

| `hrouter call hero_router ledgers ...` | Gives |
|---|---|
| `ledger_group_list_full` | the clients here: address, apps and limits |
| `group_copies '{"name":"ledgerabc"}'` | every copy of every app, the fastest first |
| `calls_last '{"name":"ledgerabc"}'` | what it signed last, and the block it is in |
| `calls_asked` | what waits for your yes, at all clients |
| `call_answer '{"req":{"group":"ledgerabc","id":7,"yes":true}}'` | brings a yes or no |

A call above the limits gives error -32090, and you get a notice. After your yes, make the same call again: it goes through once, within ten minutes. A no gives -32091. Clients whose name begins with `test_` give no notices.

## The screens

**`hnav --app hero_router/ledgers` shows what waits for your yes, your addresses, how the nodes are, and what was signed last.**

An app can bring a screen of its own: `hnav --app ledgerabc:coin/money`. The client looks that enough nodes carry the same one, and the router passes it on.

Such a screen can call the apps of its ledger, and read your address and your last calls there. It cannot say yes, change limits, or call anything else of this Hero. It asks at `/ledgerabc/hero_router/`, where nothing more is there.

## Who can use it

- Programs on this Hero, and its own admins. Never another Hero, whatever access it has here, and nobody who comes in through a proxy.
- **Every program that runs under your account can call it**, up to the limits. So set the limits to what you can miss.

## The key of an earlier router

**Before version 0.2.0 of `ledgers` the router signed itself, with one key for all its groups.** That key is still here, sealed, and the router does not use it any more. Give it to a client, and you keep your address and all that is on it:

```bash
hrouter call hero_router ledgers key_out '{"req":{"text":"","password":""}}'
hledger client add NAME --start start.json --key FILE
rm FILE
```

The first line gives the path of `FILE`. Only your account can read it, and who has it can spend all that is on the address. So remove it when the client runs. With a text from the old `key_copy`, give that and its password in `text` and `password`.

The groups, their rules and their list of calls stay in the store of the router, and nothing reads them any more. A client has two limits, `--free` and `--pay-a-day`, and not one for each method.
