import Adapton

final class Trees {
  typealias Item = Pair<String, Int>
  typealias Cursor = Cell<Link?>
  struct Link: Equatable {
    let s: String
    let xs: [Item]
    let next: Cursor
  }
  struct Chunk: Equatable {
    let s: String
    let xs: [Item]
    let next: Thunk<Chunk?>
  }
  typealias T = Cell<Tree>
  enum Tree: Equatable {
    case leaf(String, [Item])
    case fork(String, T, T)
  }
  unowned let g: Engine
  let ex: Experiment
  let sort: Bool
  let head: Cursor
  let end: Thunk<Chunk?>
  var counters = [String: Int]()
  init(_ g: Engine, _ ex: Experiment) {
    self.g = g
    self.ex = ex
    sort = ex.mode!.hasPrefix("sort-")
    head = g.within("inputList") {
      var seed = ex.seed!
      let data = (1...ex.n).map { i in
        seed = ((seed * 48271) & 0xffff_ffff) % 0x7fff_ffff
        return Item(String(i), seed % (ex.n * 137))
      }
      var tail: Link?
      for e in data.reversed() {
        tail = Link(s: e.a, xs: [e], next: g.cell(e.a, tail))
      }
      return g.cell("inputHead", tail)
    }
    end = g.thunk("(nilChunks)", 0) { _ in nil }
  }
  func boundary(_ s: String) -> Bool { level(s) >= 262144 * ex.k }
  func bump(_ name: String, _ amount: Int) {
    counters[name, default: 0] += amount
    g.poke(g.cellAt(name), counters[name]!)
  }
  func chunk(_ x: Link) -> Pair<T, Cursor> {
    var xs = x.xs
    var c = x.next
    while let y = g.get(c), !boundary(y.s) {
      xs += y.xs
      c = y.next
    }
    return Pair(g.cell(x.s + "-leaf", .leaf(x.s, xs)), c)
  }
  func build(_ c: Cursor, _ l: T, _ parent: Int, _ stop: Cursor) -> Pair<T, Cursor> {
    guard let x = g.get(c) else { return Pair(l, stop) }
    let h = level(x.s)
    if h > parent { return Pair(l, c) }
    let leaf = chunk(x)
    let right = g.memo(x.s + "-rec1", Pair(leaf, Pair(h, stop))) { [self] _ in
      build(leaf.b, leaf.a, h, stop)
    }
    let f: T = g.cell(x.s + "-binary", .fork(x.s, l, right.a))
    return g.memo(x.s + "-rec2", Pair(Pair(right.b, f), Pair(parent, stop))) { [self] _ in
      build(right.b, f, parent, stop)
    }
  }
  func input() -> T? {
    g.within("inputTree") {
      guard let x = g.get(head) else { return nil }
      let stop: Cursor = g.cell("(nilList)", nil)
      let l = chunk(x)
      return build(l.b, l.a, Int.max, stop).a
    }
  }

  // A stream tail is forced only when a cursor exhausts its current chunk.
  func append(_ a: Chunk?, _ b: Chunk?) -> Chunk? {
    guard let x = a else { return b }
    let next = g.thunk(x.s, Pair(x, b)) { [self] g in append(g.force(x.next), b) }
    return Chunk(s: x.s, xs: x.xs, next: next)
  }
  typealias Position = Pair<Chunk?, Int>
  func advance(_ x: Chunk, _ i: Int) -> Position {
    i + 1 < x.xs.count ? Position(x, i + 1) : Position(g.force(x.next), 0)
  }
  func merge(_ left: Position, _ right: Position) -> Chunk? {
    var a = left
    var b = right
    var acc = [Item]()
    while a.a != nil || b.a != nil {
      let take = b.a == nil || (a.a != nil && a.a!.xs[a.b].b <= b.a!.xs[b.b].b)
      let e = take ? a.a!.xs[a.b] : b.a!.xs[b.b]
      if !acc.isEmpty && boundary(e.a) {
        bump("chunkMerged", acc.count)
        let next = g.thunk(e.a, Pair(a, b)) { [self, a, b] _ in merge(a, b) }
        return Chunk(s: acc[0].a, xs: acc, next: next)
      }
      acc.append(e)
      if take { a = advance(a.a!, a.b) } else { b = advance(b.a!, b.b) }
    }
    guard !acc.isEmpty else { return nil }
    bump("chunkMerged", acc.count)
    return Chunk(s: acc[0].a, xs: acc, next: end)
  }
  func reduce(_ t: T) -> Chunk? {
    let node = g.get(t)
    switch node {
    case .leaf(let s, let xs):
      if !sort { return Chunk(s: s, xs: xs, next: end) }
      return g.memo("chunkSort(\(s))", xs) { [self] _ in
        bump("chunkElements", xs.count)
        bump("chunks", 1)
        return Chunk(s: s, xs: xs.sorted { $0.b < $1.b }, next: end)
      }
    case .fork(let s, let l, let r):
      return g.memo(s, node) { [self] g in
        let a = reduce(l)
        let b = reduce(r)
        if sort { return g.within("cmerge(\(s))") { merge(Position(a, 0), Position(b, 0)) } }
        return g.within("append(\(s))") { append(a, b) }
      }
    }
  }
  func leaf(_ x: Chunk) -> T { g.cell(x.s + "-oelement", .leaf(x.s, x.xs)) }
  func grow(_ c: Chunk?, _ l: T, _ parent: Int) -> Pair<T, Chunk?> {
    guard let x = c, level(x.s) <= parent else { return Pair(l, c) }
    let a = leaf(x)
    let h = level(x.s)
    let right = g.memo(x.s + "-orec1", Pair(x, Pair(a, h))) { [self] g in
      grow(g.force(x.next), a, h)
    }
    let f: T = g.cell(x.s + "-obinary", .fork(x.s, l, right.a))
    return g.memo(x.s + "-orec2", Pair(right.b, Pair(f, parent))) { [self] _ in
      grow(right.b, f, parent)
    }
  }
  func values(_ t: T) -> [Int] {
    switch g.peek(t) {
    case .leaf(_, let xs): return xs.map { $0.b }
    case .fork(_, let l, let r): return values(l) + values(r)
    }
  }
  func first(_ t: T) -> [Item] {
    switch g.get(t) {
    case .leaf(_, let xs): return xs
    case .fork(_, let l, _): return first(l)
    }
  }
  func join(_ l: T, _ r: T, _ tail: [Item]) -> T {
    let a = g.get(l)
    let b = g.get(r)
    switch (a, b) {
    case (.leaf(let s, let xs), .leaf):
      g.put(l, .leaf(s, xs + tail))
      return l
    case (.fork(let s, let x, let y), .leaf):
      g.put(l, .fork(s, x, join(y, r, tail)))
      return l
    case (.fork(let s, let x, let y), .fork(let h, _, _)) where level(s) >= level(h):
      g.put(l, .fork(s, x, join(y, r, tail)))
      return l
    case (_, .fork(let s, let x, let y)):
      g.put(r, .fork(s, join(l, x, tail), y))
      return r
    }
  }
  func editTree(_ root: Cell<T?>, _ p: Int, _ v: Int?) {
    let target = String(p + 1)
    var path = [(T, String, T, T, Bool)]()
    func replace(_ sub: T?) {
      if let (c, s, l, r, left) = path.last {
        g.put(c, left ? .fork(s, sub!, r) : .fork(s, l, sub!))
      } else {
        g.put(root, sub)
      }
    }
    var t = g.get(root)!
    while true {
      switch g.get(t) {
      case .leaf(let s, let xs):
        if let v {
          g.put(t, .leaf(s, xs.map { $0.a == target ? Item(target, v) : $0 }))
        } else if s != target {
          g.put(t, .leaf(s, xs.filter { $0.a != target }))
        } else if xs.count > 1 {
          let name = xs[1].a
          let leaf: T = g.within("inputTree") {
            g.cell(name + "-leaf", .leaf(name, Array(xs.dropFirst())))
          }
          replace(leaf)
        } else {
          let next = path.popLast()?.3
          replace(next)
        }
        return
      case .fork(let s, let l, let r):
        if v == nil && s == target {
          replace(join(l, r, Array(first(r).dropFirst())))
          return
        }
        let left = p + 1 < Int(s)!
        path.append((t, s, l, r, left))
        t = left ? l : r
      }
    }
  }
  func run() {
    let tree = g.thunk("InTree", head) { [self] _ in input() }
    let root: Cell<T?>? = g.timed("inputTree") {
      let t = g.force(tree)
      return ex.mode!.hasSuffix("tree") ? g.cell("treeRoot", t) : nil
    }
    let out: Thunk<T?> = g.thunk("OutTree", Pair(tree, root)) { [self] g in
      g.within("outputTree") {
        let t: T?
        if let root { t = g.get(root) } else { t = g.force(tree) }
        guard let t, let x = reduce(t) else { return nil }
        return grow(g.force(x.next), leaf(x), Int.max).a
      }
    }
    func observe(_ span: String) {
      let t = g.timed(span) { g.force(out) }
      emit(t.map(values) ?? [])
    }
    observe("outputTree")
    var prev = Array(-1..<(ex.n - 1))
    var next = Array(1...ex.n)
    func cursor(_ i: Int) -> Cursor { i < 0 ? head : g.cellAt("inputList(\(i+1))") }
    for edit in ex.edits {
      let p = edit.position
      g.timed("edit") {
        if let root {
          editTree(root, p, edit.number)
        } else if let v = edit.number {
          let s = String(p + 1)
          g.put(cursor(prev[p]), Link(s: s, xs: [Item(s, v)], next: cursor(p)))
        } else {
          g.put(cursor(prev[p]), g.get(cursor(p)))
        }
      }
      observe("repair")
      if edit.number == nil {
        if prev[p] >= 0 { next[prev[p]] = next[p] }
        if next[p] < ex.n { prev[next[p]] = prev[p] }
      }
    }
  }
}
