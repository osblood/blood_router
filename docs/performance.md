# Performance: Blood and Rust router side by side

Measured 2026-12-30 by `make -C integration_tests/e2e performance`; this page is written by it. Rust: hero_router 0.2.1, the release build installed here. Blood: `target/hrouter`.

| Case | Connections | Rust requests/s | Blood requests/s | Blood / Rust | Rust p50 / p99 ms | Blood p50 / p99 ms | Rust CPU µs | Blood CPU µs |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| small call, forwarded | 1 | 735 (318 to 1,268) | 3,303 (1,746 to 5,020) | 4.5× | 1.00 / 6.76 | 0.18 / 3.87 | 941 | 239 |
| small call, forwarded | 8 | 1,444 (1,054 to 1,775) | 6,904 (3,961 to 9,462) | 4.8× | 4.21 / 20.86 | 0.71 / 8.15 | 708 | 141 |
| small call, forwarded | 64 | 1,928 (1,142 to 3,970) | 21,698 (5,614 to 47,176) | 11.3× | 33.64 / 69.24 | 5.28 / 21.05 | 693 | 95 |
| small call, forwarded | 256 | 1,399 (1,278 to 2,208) | 11,476 (10,280 to 20,340) | 8.2× | 172.60 / 270.44 | 20.34 / 56.19 | 748 | 93 |
| the router's own method | 1 | 986 (728 to 1,088) | 2,682 (1,178 to 3,444) | 2.7× | 0.78 / 5.55 | 0.18 / 3.90 | 857 | 310 |
| the router's own method | 64 | 2,119 (1,627 to 2,176) | 15,795 (11,308 to 18,098) | 7.5× | 29.30 / 54.14 | 3.56 / 11.32 | 655 | 115 |
| answer of 64 kB, forwarded | 8 | 858 (741 to 1,016) | 2,214 (2,075 to 2,357) | 2.6× | 7.91 / 30.19 | 2.94 / 11.82 | 960 | 269 |
| params of 64 kB, forwarded | 8 | 474 (342 to 503) | 1,877 (1,598 to 2,250) | 4.0× | 15.87 / 35.84 | 3.70 / 12.93 | 3038 | 476 |
| unknown method | 64 | 2,322 (2,100 to 2,636) | 15,219 (10,865 to 23,100) | 6.6× | 26.85 / 64.33 | 3.45 / 17.59 | 486 | 59 |

Each number is the median of 4 runs, with the lowest and highest. 785,412 answers were read; 0 were wrong or missing. CPU is that of the router for one request.

| | Rust | Blood |
|---|--:|--:|
| From start to the first forwarded call, ms | 1253 | 1247 |
| Memory at rest, MB | 184 | 49 |
| Memory after the load, MB | 158 | 65 |
| of that its own (not program file) | 69 | 40 |
| CPU at rest, % of one processor | 0 | 1.4 |
| Threads | 12 | 224 |
| Open files after the load | 194 | 188 |
| `/health` while a service hangs, ms | 43 | 8 |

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
