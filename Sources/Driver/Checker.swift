import Adapton

final class Checker {
  typealias C = Cell<Context>
  enum Context: Equatable {
    case branch(C, C)
    case bucket([String: Int])
  }
  struct Step: Equatable {
    let i: Int
    var expr = "orig"
    var x: String { (i % 2 == 0 ? "a" : "b") + String(i / 2) }
    var symbol: String { "def-" + x }
  }
  unowned let g: Engine
  let ex: Experiment
  let depth: Int
  var steps: [Step]
  let starts: [Int]
  var initial: Cell<C>!
  init(_ g: Engine, _ ex: Experiment) {
    precondition(ex.shape == "small")
    self.g = g
    self.ex = ex
    depth = Int.bitWidth - (ex.n - 1).leadingZeroBitCount
    let all = (0..<(2 * ex.n)).map { Step(i: $0) }
    steps = all
    starts = all.indices.filter { $0 == 0 || level(all[$0].symbol) >= ex.k * 262144 }
  }
  func empty(_ path: String) -> C {
    let value: Context
    if path.count > depth {
      value = .bucket([:])
    } else {
      let r = empty(path + "1")
      value = .branch(empty(path + "0"), r)
    }
    return g.cell("ctx(\(path))", value)
  }
  func insert(_ c: C, _ x: String, _ ty: Int, _ path: String = "/") -> C {
    let value: Context
    switch g.get(c) {
    case .bucket(var m):
      m[x] = ty
      value = .bucket(m)
    case .branch(let l, let r):
      if (hashName(x) >> (path.count - 1)) & 1 == 1 {
        value = .branch(l, insert(r, x, ty, path + "1"))
      } else {
        value = .branch(insert(l, x, ty, path + "0"), r)
      }
    }
    return g.cell("ctx-\(x)(\(path))", value)
  }
  func find(_ root: C, _ x: String) -> Int {
    var c = root
    for i in 0..<depth {
      let right = (hashName(x) >> i) & 1 == 1
      c = g.getAt(c, right ? "right" : "left") { ctx in
        guard case .branch(let l, let r) = ctx else { fatalError("expected branch") }
        return right ? r : l
      }
    }
    return g.getAt(c, "key " + x) { ctx in
      guard case .bucket(let m) = ctx else { fatalError("expected bucket") }
      return m[x] ?? 3
    }
  }
  func dest(_ x: String) -> Cell<C> { g.cellAt("defs(def-\(x)-value)") }
  func errors(_ x: String) -> Cell<Int> { g.cellAt("errors(\(x))") }
  func make(_ a: Int) -> (String, Thunk<Bool>) {
    let chunk = Array(steps[a..<(starts.first { $0 > a } ?? steps.count)])
    let s = chunk[0].symbol
    let t = g.thunk("defs(\(s)-step)", chunk) { [self] g in
      for step in chunk {
        let i = step.i
        let prev = g.get(i == 0 ? initial! : dest(steps[i - 1].x))
        let result = g.memo("check-" + step.x, Pair(prev, step)) { [self] _ in
          if i % 2 == 0 { return Pair(step.expr == "new" ? 1 : 0, 0) }
          let operands = ["a" + String(i / 2)] + (i > 1 ? ["b" + String(i / 2 - 1)] : [])
          return Pair(0, operands.filter { find(prev, $0) != 0 }.count)
        }
        g.put(errors(step.x), result.b)
        g.put(dest(step.x), insert(prev, step.x, result.a))
      }
      return true
    }
    return (s, t)
  }
  func tree(_ items: ArraySlice<(String, Thunk<Bool>)>) -> Thunk<Bool>? {
    guard let i = items.indices.max(by: { level(items[$0].0) < level(items[$1].0) }) else {
      return nil
    }
    let (s, t) = items[i]
    let l = tree(items[..<i])
    let r = tree(items[(i + 1)...])
    return g.thunk("defs(\(s)-node)", Pair(t, Pair(l, r))) { g in
      if let l { _ = g.force(l) }
      _ = g.force(t)
      if let r { _ = g.force(r) }
      return true
    }
  }
  func run() {
    initial = g.cell("defs(init)", empty("/"))
    let root = tree(starts.map(make)[...])!
    func observe() {
      _ = g.force(root)
      let last = dest(steps.last!.x)
      _ = g.get(last)
      let ctx = g.get(last)
      emit(steps.map { 100 * find(ctx, $0.x) + g.get(errors($0.x)) })
    }
    observe()
    for edit in ex.edits {
      let i = 2 * edit.position
      steps[i].expr = edit.operation!
      _ = make(starts.last { $0 <= i }!)
      observe()
    }
  }
}
