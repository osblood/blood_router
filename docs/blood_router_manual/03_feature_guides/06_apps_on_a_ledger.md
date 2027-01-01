# Apps on a Ledger

**An app on a ledger has one address at your router, and is called as any other service.** The router signs for you, takes the fastest node, and takes another one when that is gone. The ledger itself is `blood_ledger`, still a prototype.

| Without a group | With a group |
|---|---|
| you make a key, sign each call with a number, and choose a node | you call `/ledgerabc/coin/api/coin/rpc`, or the socket `ledgerabc/coin` |
| a node that falls out is your problem | the router goes to the next one, and looks first whether the call was done |

## Make a group

```bash
hrouter call hero_router ledgers ledger_group_set '{"data":{
  "name": "ledgerabc",
  "ledger": "hledger",
  "nodes": [{"hero": "", "service": "hledger", "apps": "{app}"}],
  "apps": ["coin"],
  "rules": [{"method": "coin/transfer", "amount": "input.amount",
             "ask_above": 1000, "most_a_day": 20000, "calls_a_day": 500}]}}'
```

| Field | What it says |
|---|---|
| `name` | the first part of the address: small letters, digits and `_`. It cannot be the name of another Hero |
| `nodes` | where to begin. `hero` is the key of another Hero, and empty for this one. Of nodes on this Hero one is enough: it names the others. Nodes at other Heroes are all named here |
| `apps` | which apps you want. Leave it empty for all that are on the ledger: new ones then come by themselves, within half a minute. Nodes at another Hero must let yours call `node/apps` for that |
| `apps` in a node | the service name of an app there, with `{app}` and `{node}` in it |
| `rules` | what may be signed without asking you |

`group_copies` shows all copies, the fastest first, and why one cannot be used. For a node at another Hero, the owner there gives your Hero access to the service of the app.

## What is signed, and what is asked

**A method without a rule is always asked.** Reading needs no signature, and is never asked.

| Rule | Then it asks |
|---|---|
| `ask_above` | when the number at `amount` is larger |
| `most_a_day` | when all of today together would be more |
| `calls_a_day` | when there were so many calls today |

The program that called gets error -32090 with the number of the question, and you get a notice. Say yes or no with `call_answer`, then the program makes the same call again. A yes is for that one call, once, and stands for ten minutes. A no gives -32091.

`calls_last` shows what was signed: the call, the amount, and the block it is in.

## More than one identity

**A router has one key, so it is one identity.** `hledger client add NAME --own` runs a second router beside this one, with its own key and its own network node, and gives it a name. See *Clients* in the manual of Blood Ledger.

## The screens

**`hnav --app hero_router/ledgers` shows your address, what waits for your yes, how the nodes are, and what was signed last.**

An app can bring a screen of its own: `hnav --app ledgerabc:coin/money`. The router passes it on. It believes a node of this Hero first, since its binary was checked by its hash. Of nodes elsewhere, more than half must carry the same screen.

Such a screen can call the apps of its ledger, and read your address and your last calls on it. It cannot say yes, change limits, or call anything else of this Hero. It asks at `/ledgerabc/hero_router/`, where nothing more is there.

## The key

**There is one key for all groups, and it is made at the first use.** It signs in two ways, Ed25519 and ML-DSA-65, and both must be good. `key_address` gives its address.

```bash
hrouter call hero_router ledgers key_copy '{"password":"some long words"}'
```

Keep that text somewhere else. Without it, a lost disk is the loss of all that is on the address. `key_restore` puts it back.

## Who can use it

- Programs on this Hero, and its own admins. Never another Hero, whatever access it has here.
- **Every program that runs under your account can call it.** It can spend up to the limits. So set the limits to what you can miss.
- One signed call at a time goes through a group. The next one waits for its block, which was about a tenth of a second in our tests.

## When a node falls out

A call that may have arrived is never simply made again. The router first asks another node what came of it. In `integration_tests/ledger.sh` a client made 280 payments while all nodes got a new binary, copies were killed, one hung and a node disappeared. Each payment was done once; the slowest took 3 seconds.
