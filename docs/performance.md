# Performance: Blood and Rust router side by side

Measured 2026-12-30 by `make -C integration_tests/e2e performance`; this page is written by it. Rust: hero_router 0.2.1, the release build installed here. Blood: `target/hrouter`.

| Case | Connections | Rust requests/s | Blood requests/s | Blood / Rust | Rust p50 / p99 ms | Blood p50 / p99 ms | Rust CPU µs | Blood CPU µs |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| small call, forwarded | 1 | 1,565 (1,074 to 2,352) | 5,764 (3,304 to 6,810) | 3.7× | 0.50 / 4.17 | 0.11 / 2.19 | 524 | 131 |
| small call, forwarded | 8 | 2,171 (2,036 to 3,472) | 19,323 (10,008 to 34,097) | 8.9× | 2.69 / 14.86 | 0.27 / 4.04 | 572 | 91 |
| small call, forwarded | 64 | 2,408 (1,996 to 2,655) | 22,400 (14,620 to 63,737) | 9.3× | 25.49 / 53.97 | 2.67 / 10.90 | 607 | 80 |
| small call, forwarded | 256 | 2,198 (1,972 to 2,507) | 16,778 (13,875 to 19,380) | 7.6× | 113.42 / 169.89 | 14.03 / 51.21 | 644 | 73 |
| the router's own method | 1 | 1,176 (1,122 to 1,324) | 4,869 (4,396 to 5,918) | 4.1× | 0.66 / 5.01 | 0.15 / 2.00 | 717 | 224 |
| the router's own method | 64 | 2,034 (1,913 to 3,838) | 24,010 (14,476 to 24,347) | 11.8× | 29.74 / 61.77 | 2.30 / 8.07 | 604 | 89 |
| answer of 64 kB, forwarded | 8 | 1,500 (1,246 to 1,971) | 4,650 (3,944 to 4,867) | 3.1× | 4.43 / 17.78 | 1.30 / 7.86 | 730 | 175 |
| params of 64 kB, forwarded | 8 | 927 (518 to 1,350) | 5,922 (3,862 to 10,826) | 6.4× | 7.53 / 24.11 | 1.05 / 5.78 | 2665 | 323 |
| unknown method | 64 | 4,108 (3,518 to 4,842) | 47,272 (30,408 to 64,153) | 11.5× | 14.09 / 42.97 | 1.15 / 5.78 | 426 | 44 |

Each number is the median of 4 runs, with the lowest and highest. 1,421,778 answers were read; 0 were wrong or missing. CPU is that of the router for one request.

| | Rust | Blood |
|---|--:|--:|
| From start to the first forwarded call, ms | 1230 | 1228 |
| Memory at rest, MB | 202 | 21 |
| Memory after the load, MB | 157 | 36 |
| of that its own (not program file) | 68 | 24 |
| CPU at rest, % of one processor | 0 | 0 |
| Threads | 11 | 77 |
| Open files after the load | 193 | 181 |
| `/health` while a service hangs, ms | 5 | 5 |

## How it is measured

- Two containers that differ in the router only, each with the installed `hero_proc` behind it. The router has two whole cores (4 processors), the load two others, `hero_proc` one core. So this is what a router does with two cores.
- The load is `load.c`, the same for both: each connection stays open and sends its next request when it has its answer. Every answer is looked at.
- For each case the runs go Rust, Blood, Blood, Rust, and that twice.

## Read it with care

- **The machine was busy with other work** (load average above 20 on 16 processors), so the numbers swing: look at the lowest and highest. The CPU time per request swings least, and says most.
- **The Rust router does more for a request.** It also limits rates, serves other Heroes, pages and keys, and knows 21 domains. Blood has a part of that; its lead will be smaller when the rest is there.
- The Rust release build is made for small size (`opt-level = "z"`), not for speed.
- It is the way over the Unix socket. The TCP door is not written in Blood, so it is not compared.
