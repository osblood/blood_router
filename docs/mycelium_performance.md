# Messages between two Heroes on one machine

Measured 2026-12-30 by `make -C integration_tests pair`: one blood_router of root and one of builder, on 16 processors that other work used too. Both had only the public nodes of ThreeFold and discovery. They found each other in 2 seconds, and the way between them is their own link.

| One message at a time, there and back | Blood, linked directly | Rust, the live routers of both accounts, over a public node |
|---|--:|--:|
| 64 bytes | 0.26 ms | 2 ms |
| 65,536 bytes | 0.78 ms | 10 ms |
| 1,000,000 bytes | 14 ms | 64 ms |

The two columns do not measure the programs alone: the live Rust routers have discovery off, so their messages leave the machine. Over a farther public node the Rust ones took 67, 642 and 3,294 ms an hour before.

| Calls through both Blood routers to hero_proc of root | Calls per second | Half within | 99% within |
|---|--:|--:|--:|
| 1 at a time | 2,163 | 0.39 ms | 1.5 ms |
| 8 at a time | 6,846 | 0.94 ms | 5.0 ms |
| 64 at a time | 7,230 | 7.8 ms | 22 ms |

81,195 calls, none wrong and none without an answer. 4 packets were sent twice.
