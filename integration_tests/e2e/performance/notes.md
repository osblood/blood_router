## How it is measured

- Two containers that differ in the router only, each with the installed `hero_proc` behind it. The router has two whole cores (4 processors), the load two others, `hero_proc` one core. So this is what a router does with two cores.
- The load is `load.c`, the same for both: each connection stays open and sends its next request when it has its answer. Every answer is looked at.
- For each case the runs go Rust, Blood, Blood, Rust, and that twice.

## Read it with care

- **The machine was busy with other work** (load average above 20 on 16 processors), so the numbers swing: look at the lowest and highest. The CPU time per request swings least, and says most.
- **The Rust router does more for a request.** It also limits rates, serves other Heroes, pages and keys, and knows 21 domains. Blood has a part of that; its lead will be smaller when the rest is there.
- The Rust release build is made for small size (`opt-level = "z"`), not for speed.
- It is the way over the Unix socket. The TCP door is not written in Blood, so it is not compared.
