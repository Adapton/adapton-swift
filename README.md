# adapton-swift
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

## Consensus v4

With Swift 6, Python 3 and a sibling checkout of
[adapton-consensus](https://github.com/Adapton/adapton-consensus) at tag v4, run

```sh
swift test
swift build -c release
python3 tests/check.py .build/release/Driver ../consensus
```

The native driver runs the small type checker and both edit paths with
and without sorting. Python passes the input specification and compares
outputs and JSON histories with the upstream checker. Algorithms adapted
from [adapton-py](https://github.com/Adapton/adapton-py) under Apache-2.0.
