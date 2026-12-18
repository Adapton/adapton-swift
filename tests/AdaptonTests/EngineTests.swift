@testable import Adapton
import XCTest

final class EngineTests: XCTestCase {
  func testQuietSiblingReaders() {
    let g = Engine()
    let x = g.cell("x", 0)
    let y = g.cell("y", 0)
    let sum = g.thunk("sum", [x, y]) { $0.get(x) + $0.get(y) }
    let root = g.thunk("root", sum) { $0.force(sum) }
    XCTAssertEqual(g.force(root), 0)
    for i in 1...100 {
      g.put(x, i % 2)
      XCTAssertEqual(g.force(root), i % 2)
      XCTAssertEqual(g.readerCount, 3)
    }
    g.put(y, 7)
    XCTAssertEqual(g.force(root), 7)
  }

  func testProjectionAndRepair() {
    for history in [false, true] {
      let g = Engine(history: history)
      let x = g.cell("x", [2, 0])
      var runs = 0
      let odd = g.thunk("odd", x) { $0.getAt(x, "first") { $0[0] } % 2 == 1 }
      let view = g.thunk("view", odd) { graph in
        runs += 1
        return graph.force(odd)
      }
      XCTAssertEqual(runs, 0)
      XCTAssertFalse(g.force(view))
      g.put(x, [2, 1])
      XCTAssertFalse(g.force(view))
      XCTAssertEqual(g.counts[4], 0)
      g.put(x, [4, 1])
      XCTAssertFalse(g.force(view))
      XCTAssertEqual(runs, 1)
      XCTAssertEqual(g.counts[4], 1)
      g.put(x, [5, 1])
      XCTAssertTrue(g.force(view))
      XCTAssertEqual(runs, 2)
      XCTAssertEqual(g.counts[4], 3)
    }
  }
  func testHandlesAreGraphLocal() {
    let a = Engine()
    let b = Engine()
    let x = a.cell("x", 1)
    let y = b.cell("x", 2)
    XCTAssertEqual(x, a.cellAt("x"))
    XCTAssertNotEqual(x, y)
    XCTAssertNotEqual(a.thunk("t", x) { $0.get(x) }, b.thunk("t", y) { $0.get(y) })
  }

  func testGraphRelease() {
    weak var graph: Engine?
    do {
      let g = Engine()
      graph = g
      let x = g.cell("x", 1)
      XCTAssertEqual(g.memo("read", x) { $0.get(x) }, 1)
    }
    XCTAssertNil(graph)
  }
}
