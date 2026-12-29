# adapton-swift

[Run the type checker and explore the experiment drivers](EXAMPLES.md)

Demand-driven incremental computation in Swift.

```swift
import Adapton

let graph = Engine()
let x = graph.cell("input", 2)
let odd = graph.thunk("odd", x) { g in g.get(x) % 2 == 1 }
assert(!graph.force(odd))
graph.put(x, 3)
assert(graph.force(odd))
```

Add the Adapton library product to your Swift package. Each Engine owns one
synchronous graph. Use the graph argument inside thunk bodies to avoid
retaining the engine through a closure. Keep handles in their original
graph, with one type and kind per name. Use cellAt to resolve an absolute name in a graph.
Cross-graph access, invalid bindings and cycles trap.

Use immutable Equatable values and include every changing capture in the
thunk key. Equal keys under the same name must imply interchangeable bodies.
Use getAt for projected reads. Reserve peek for observers outside the graph.
Engine(history: true) retains all history records for JSON export.

## Install with Swift Package Manager

Version 0.2.0 supports [Adapton standard v9](https://github.com/Adapton/adapton-consensus/tree/v9), including Standing Demand. Use Swift 6.0 or later.

In `Package.swift`, add the package dependency below, then add
`.product(name: "Adapton", package: "adapton-swift")` to your target's dependencies.

```swift
.package(url: "https://github.com/Adapton/adapton-swift.git", exact: "0.2.0")
```

## Crossover plots

For 32,768 values and 16 edits, the DCG ran 3.08× as fast as repeated sorting for **full output**
(12.37 vs 38.13 ms). Requesting just the first 256 took 2.93 ms.

Each point includes the initial demand and all subsequent edits and demands.
The dashed orange line sorts the whole input from scratch each time.
Solid blue lines use the demanded computation graph (DCG). Lines connect
measured medians. The vertical scale varies by panel.

| 4,096 values | 8,192 values |
|---|---|
| ![4,096 values](bench/4096.svg) | ![8,192 values](bench/8192.svg) |
| **16,384 values** | **32,768 values** |
| ![16,384 values](bench/16384.svg) | ![32,768 values](bench/32768.svg) |

The first three result columns give the earliest **measured edit count**
at which the median DCG time beats a full sort and stays ahead at every
later sample. Zero includes the initial build. A dash means no sustained
crossover through edit 16. The last four columns are total milliseconds at edit 16.

| Values | First 256 | First 10% | All | Sort ms | 256 ms | 10% ms | All ms |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 4,096 | 1 | 1 | 2 | 3.17 | 0.80 | 0.86 | 1.74 |
| 8,192 | 1 | 1 | 1 | 7.64 | 1.19 | 1.54 | 2.89 |
| 16,384 | 1 | 1 | 1 | 18.02 | 1.83 | 2.73 | 6.56 |
| 32,768 | 0 | 1 | 1 | 38.13 | 2.93 | 5.09 | 12.37 |

This [benchmark](bench/) uses a balanced merge tree with 256-value leaves.
It follows the [Rust crossover plots](https://github.com/Adapton/adapton-rs#crossover-plots)
in presentation. The fixed blocks and point replacements differ from report 94
and the shared consensus experiments. Prefix comparisons combine reduced demand
and reuse. Only the full-output comparison asks both strategies for the same result.

<details>
<summary>Method, raw timings and reproduction</summary>

Each leaf sorts its block. Each internal thunk merges up to the requested
prefix length. Each edit replaces one block with a copy whose first value is
a new minimum. This changes every requested prefix. The baseline uses
Array.sorted. Both start with prepared blocks and edits.
Timing includes applying edits and retaining each output, excludes input
generation and verification, and uses history off. Every prefix was checked
element for element against the corresponding fresh sort after timing.

For each size, [the runner](bench/run.py) discards one warm-up round and measures
five seeds (11–15), rotating strategy order and shuffling checkpoints.
Each checkpoint starts a fresh graph. Input values follow the Park–Miller
recurrence (multiplier 48271). Edit i, starting at zero, writes −i−1 to
block (11 + 37i) modulo the block count. The 10% demand rounds down.
[Raw nanoseconds](bench/samples.csv) include runtime and GC noise.

Measured on a shared Linux Xeon Platinum 8573C host with Swift 6.0.3 on Linux.
Use these results for comparisons within this port. Near ties can change
across runs. From the repository root, with Python 3.12 available, run

```sh
swift build -c release --target Adapton
swiftc -O -I .build/release/Modules bench/main.swift .build/release/Adapton.build/*.o -o /tmp/swperf
python3 bench/run.py /tmp/swperf
python3 bench/plot.py
```

The plot script regenerates the SVGs and prints the replacement table rows.
</details>

## Consensus

CI uses [`consensus-ref`](consensus-ref) to select the [adapton-consensus](https://github.com/Adapton/adapton-consensus) checkout.
Run the shared experiments with that checkout to reproduce the check. The checker compares
outputs with fresh computations and normalized DCG histories with the standard.
Timing and crossover points are measured separately.

This port is a **Secondary** member. Once the Core implementations agree on a change,
Secondary ports can advance independently by updating their reference and rerunning the checks.
See the [adoption process](https://github.com/Adapton/adapton-consensus/blob/main/WORKFLOW.md) and [member status](https://github.com/Adapton/adapton-consensus/blob/main/members.json).

With Swift 6, Python 3 and a sibling checkout of
[adapton-consensus](https://github.com/Adapton/adapton-consensus) at the revision in `consensus-ref`, run

```sh
swift test
swift build -c release
python3 tests/check.py .build/release/Driver ../consensus
```

The native driver runs the small type checker and both edit paths with
and without sorting. Python passes the input specification and compares
outputs and JSON histories with the upstream checker. Algorithms adapted
from [adapton-py](https://github.com/Adapton/adapton-py) under Apache-2.0.


## Standing Demand (v9)

Use `StandingGroup(engine)`, `observe`, `value`, `stabilize` and `release`. Read `countsV8` and call `checkpoint(root)` after demand. Observe forces a root before registering it. Stabilization forces live registrations in order, including duplicates. Release affects just one registration. Discard a failed session. Keep published values immutable for settled comparisons.

Run `python3 tests/standing.py ../consensus` after the normal build with the consensus checkout at v9. The driver checks the six v8 count windows and both v9 observer scripts against ordinary demands.

For timing without counters, use `counting: false` with history disabled. Run `python3 tests/v8.py ../consensus` for the settled fixtures and `python3 tests/mixed.py ../consensus` for ordered failures and the shared Problems panel. The mixed checker uses a flat context with one input cell per definition. It checks both programs against fresh answers, and compares histories and counts with ordinary demand on the same graph.
