## How it is measured

- Two containers that differ in the router only, each with the installed `hero_proc` behind it. The router has two whole cores (4 processors), the load two others, `hero_proc` one core. So this is what a router does with two cores.
- The load is `load.c`, the same for both: each connection stays open and sends its next request when it has its answer. Every answer is looked at.
- For each case the runs go Rust, Blood, Blood, Rust, and that twice.

## Read it with care

- **The machine was busy with other work** (load average above 20 on 16 processors), so the numbers swing: look at the lowest and highest. The CPU time per request swings least, and says most.
- Both routers have all 21 domains. The Rust router still has some parts that Blood has not (services with a web server of their own, websockets, taking over older stores); none of them is in the way of these requests.
- The Rust release build is made for small size (`opt-level = "z"`), not for speed.
- It is the way over the Unix socket. The TCP port of both does more for a request (its guards), and is not compared.

## How long the router takes to compile

Measured 2026-12-30 on the same machine (16 processors).

| | Rust (hero_router) | Blood (blood_router) |
|---|--:|--:|
| Release, from nothing | 585 s | 27 to 34 s, with the machine at a load of 48; 107 s of processor time |
| Release, nothing changed | | 7 s |
| Release, one line changed | | 9 s |
| Debug, one line changed | | 5 s |
| The program | 141 MB | 24 MB |

Rust: `lab build` forced, not on the farm. On the build farm 53 builds of it in 14 days took 317 to 1,831 s, half of them more than 615 s. The Rust program holds the user interface and more code: about 85,000 lines for the router itself, without tests, comments and the interface, against 35,000 of Blood, whose lines are longer, so this is the time for each router as it is, not for equal code.
