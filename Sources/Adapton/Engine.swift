import Foundation

public struct Cell<A: Equatable>: Equatable {
  public let name: String
  fileprivate let owner: UUID
}
public struct Thunk<A: Equatable>: Equatable {
  public let name: String
  fileprivate let owner: UUID
}

// Erase values only at the heterogeneous graph boundary.
private struct Box: Equatable {
  let value: Any
  let type: ObjectIdentifier
  let matches: (Any) -> Bool
  init<T: Equatable>(_ x: T) {
    value = x as Any
    type = ObjectIdentifier(T.self)
    matches = { ($0 as! T) == x }
  }
  static func == (a: Box, b: Box) -> Bool { a.type == b.type && a.matches(b.value) }
  var text: String { String(describing: value) }
}
private struct ID: Equatable {
  let name: String
  let time: Int
  init(_ name: String, _ time: Int) {
    self.name = name
    self.time = time
  }
  var json: [Any] { [name, "Now", time] }
}
private final class Node {
  var id: ID
  let key: Box
  let space: String
  let type: ObjectIdentifier
  let body: ((Engine) -> Box)?
  var trace = [Edge]()
  var result: (Int, Box)?
  var dirty: Bool { trace.contains { $0.dirty } }
  init(_ id: ID, _ key: Box, _ space: String, _ type: ObjectIdentifier, _ body: ((Engine) -> Box)?)
  {
    self.id = id
    self.key = key
    self.space = space
    self.type = type
    self.body = body
  }
}
private final class Edge {
  let id: Int
  let src: ID
  let dst: ID
  var kind: String
  var seen: Box?
  let project: ((Box) -> Box)?
  let label: String
  var start: Int
  var end: Int
  var dirty = false
  init(
    _ id: Int, _ src: ID, _ dst: ID, _ kind: String, _ seen: Box?, _ time: Int,
    _ project: ((Box) -> Box)?, _ label: String
  ) {
    self.id = id
    self.src = src
    self.dst = dst
    self.kind = kind
    self.seen = seen
    self.project = project
    self.label = label
    start = time
    end = time
  }
  func holds(_ n: Node) -> Bool {
    switch kind {
    case "put": return seen == n.key
    case "get": return seen == project!(n.key)
    default: return false
    }
  }
}

/// A synchronous graph. Pass immutable inputs and use stable, explicit keys.
public final class Engine {
  private let owner = UUID()
  private let logging: Bool
  private let top = ID("Here", 0)
  private var nodes = [String: Node]()
  private var readers = [String: [Edge]]()
  private var frames = [Node]()
  private var scope = ""
  private var clock = 0
  private var serial = 1000
  public private(set) var counts = Array(repeating: 0, count: 6)
  private var events = [[String: Any]]()
  private var versions = [[String: Any]]()
  private var edges = [[String: Any]]()
  private var repairStats = [0, 0, 0, 0]
  public var countsV8: [Int] { counts + repairStats }
  public func resetStats() {
    counts = Array(repeating: 0, count: 6)
    repairStats = [0, 0, 0, 0]
  }
  private let counting: Bool
  public init(history: Bool = false, counting: Bool = true) {
    logging = history
    self.counting = history || counting
  }
  public func history() throws -> Data {
    var doc = ["events": events, "nodes": versions, "edges": edges]
    if !captures.isEmpty { doc["checkpoints"] = captures }
    return try JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys])
  }
  private var pending: String?
  private var captures = [[String: Any]]()
  private struct Sample { let id: ID; let value: Box? }
  private var prior = [String: (Int, [String: Sample])]()
  public func checkpoint<A>(_ root: Thunk<A>) -> [String: Any]? {
    guard logging else { return nil }
    precondition(frames.isEmpty && pending == root.name && root.owner == owner)
    pending = nil
    let baseline = prior[root.name]
    var current = [String: Sample]()
    var rows = [[String: Any]]()
    for name in nodes.keys.sorted() {
      let n = nodes[name]!
      let old = baseline?.1[name]
      let data: Box? = n.body == nil ? n.key : n.result?.1
      current[name] = Sample(id: n.id, value: data)
      let relation: String
      if data == nil { relation = "unevaluated" }
      else if old == nil { relation = "new" }
      else if old?.value == nil { relation = "unknown" }
      else { relation = old?.value == data ? "same" : "changed" }
      rows.append(["before": (old?.id.json as Any?) ?? NSNull(), "after": n.id.json,
                   "kind": n.body == nil ? "cell" : "result", "relation": relation])
    }
    let cp: [String: Any] = ["eventCount": events.count, "root": nodes[root.name]!.id.json,
      "previousEventCount": (baseline?.0 as Any?) ?? NSNull(), "comparisons": rows]
    prior[root.name] = (events.count, current)
    captures.append(cp)
    return cp
  }
  private func event(_ kind: String, _ fields: [String: Any]) {
    guard logging else { return }
    var record = fields
    record["type"] = kind
    record["metaTime"] = clock
    events.append(record)
  }
  private func record(_ n: Node) {
    guard logging else { return }
    var data: [String: Any] = ["type": "nonThunk", "value": n.key.text]
    if n.body != nil {
      data = [
        "type": "thunk", "body": n.key.text, "space": n.space.isEmpty ? "Here" : n.space,
        "trace": n.trace.map { $0.id }, "result": NSNull(),
      ]
      if let (time, v) = n.result { data["result"] = [time, v.text] as [Any] }
    }
    versions.append(["metaTime": clock, "nodeId": n.id.json, "node": data])
  }
  private func record(_ e: Edge) {
    guard logging else { return }
    var action = ["type": e.kind]
    if let v = e.seen { action["value"] = v.text }
    if e.kind.hasPrefix("force") { action["thunk"] = nodes[e.dst.name]!.key.text }
    if !e.label.isEmpty { action["projection"] = e.label }
    let data: [String: Any] = [
      "source": e.src.json, "target": e.dst.json, "action": action, "metaTimes": [e.start, e.end],
      "status": e.dirty ? "signaled" : "aligned",
    ]
    edges.append(["metaTime": clock, "edgeId": e.id, "edge": data])
  }
  private func link(
    _ dst: ID, _ kind: String, _ seen: Box?, _ project: ((Box) -> Box)? = nil, _ label: String = ""
  ) -> Edge {
    serial += 1
    let e = Edge(serial, frames.last?.id ?? top, dst, kind, seen, clock, project, label)
    frames.last?.trace.append(e)
    if logging || !frames.isEmpty { readers[dst.name, default: []].append(e) }
    record(e)
    return e
  }
  private func unlink(_ n: Node) {
    for e in n.trace {
      readers[e.dst.name]?.removeAll { $0 === e }
      event("removeEdge", ["edgeId": e.id])
    }
    n.trace.removeAll()
  }
  private func mark(_ e: Edge, _ dirty: Bool) {
    if counting && e.src != top { repairStats[dirty ? 0 : 1] += 1 }
    e.dirty = dirty
    event(dirty ? "edgeSignaled" : "edgeAligned", ["edgeId": e.id])
    record(e)
  }
  // Visit readers in creation order and schedule their callers on a stack.
  private func signal(_ n: Node) {
    var pending = [(n.id.name, true)]
    var started = false
    while let (x, direct) = pending.popLast() {
      for e in readers[x] ?? [] where e.kind != "put" || e.src != top {
        if !started {
          event("signalingBegin", ["nodeId": n.id.json])
          started = true
        }
        if e.dirty || (direct ? e.holds(n) : !e.kind.hasPrefix("force")) { continue }
        mark(e, true)
        if e.src != top { pending.append((e.src.name, false)) }
      }
    }
    if started { event("signalingEnd", ["nodeId": n.id.json]) }
  }
  private func allocate(
    _ x: String, _ key: Box, _ type: ObjectIdentifier, _ body: ((Engine) -> Box)? = nil,
    poke: Bool = false
  ) {
    clock += 1
    let old = nodes[x]
    if let old {
      precondition(
        (old.body == nil) == (body == nil) && old.type == type, "Incompatible binding for \(x)")
    }
    let changed = old?.key != key
    if changed {
      if let old {
        precondition(!frames.contains { $0 === old }, "Active thunk")
        for e in readers[x] ?? [] where e.kind == "put" && e.seen != key {
          precondition(!frames.contains { $0.id == e.src }, "Conflicting writes")
        }
        if !logging { unlink(old) }
      }
      let n = Node(ID(x, clock), key, scope, type, body)
      nodes[x] = n
      record(n)
      event(poke ? "pokeNode" : "addNode", ["nodeId": n.id.json])
    }
    if !poke {
      if logging || !frames.isEmpty {
        event("addEdge", ["edgeId": link(nodes[x]!.id, "put", key).id])
      }
      if counting { counts[0] += 1 }
    }
    if changed && old != nil { signal(nodes[x]!) }
  }
  private func qualify(_ x: String) -> String { scope.isEmpty ? x : "\(scope)(\(x))" }
  public func within<A>(_ x: String, _ f: () -> A) -> A {
    let outer = scope
    scope = qualify(x)
    defer { scope = outer }
    return f()
  }
  public func timed<A>(_ span: String, _ f: () -> A) -> A {
    let before = counts
    event("timeBegin", ["span": span])
    defer { event("timeEnd", ["span": span, "counts": zip(counts, before).map(-)]) }
    return f()
  }
  /// Resolve an absolute name without allocating a node or recording a read.
  public func cellAt<A: Equatable>(_ name: String) -> Cell<A> {
    Cell(name: name, owner: owner)
  }
  public func cell<A: Equatable>(_ x: String, _ v: A) -> Cell<A> {
    let c: Cell<A> = cellAt(qualify(x))
    put(c, v)
    return c
  }
  public func put<A>(_ c: Cell<A>, _ v: A) {
    precondition(c.owner == owner, "Cell belongs to another engine")
    allocate(c.name, Box(v), ObjectIdentifier(A.self))
  }
  public func poke<A>(_ c: Cell<A>, _ v: A) {
    precondition(c.owner == owner, "Cell belongs to another engine")
    allocate(c.name, Box(v), ObjectIdentifier(A.self), poke: true)
  }
  public func peek<A>(_ c: Cell<A>) -> A {
    precondition(c.owner == owner, "Cell belongs to another engine")
    let n = nodes[c.name]!
    precondition(n.body == nil && n.type == ObjectIdentifier(A.self))
    return n.key.value as! A
  }
  public func get<A>(_ c: Cell<A>) -> A { getAt(c, "") { $0 } }
  public func getAt<A, B: Equatable>(_ c: Cell<A>, _ label: String, _ p: @escaping (A) -> B) -> B {
    clock += 1
    let v = p(peek(c))
    if logging || !frames.isEmpty {
      let e = link(ID(c.name, clock), "get", Box(v), { Box(p($0.value as! A)) }, label)
      event("addEdge", ["edgeId": e.id])
    }
    if counting { counts[1] += 1 }
    return v
  }
  public func thunk<K: Equatable, A: Equatable>(_ x: String, _ key: K, _ f: @escaping (Engine) -> A)
    -> Thunk<A>
  {
    let name = qualify(x)
    allocate(name, Box(key), ObjectIdentifier(A.self), { Box(f($0)) })
    return Thunk(name: name, owner: owner)
  }
  public func memo<K: Equatable, A: Equatable>(_ x: String, _ key: K, _ f: @escaping (Engine) -> A)
    -> A
  {
    force(thunk(x, key, f))
  }
  public func force<A>(_ t: Thunk<A>) -> A {
    precondition(t.owner == owner, "Thunk belongs to another engine")
    let n = nodes[t.name]!
    precondition(n.type == ObjectIdentifier(A.self))
    let v = demand(n, nil)
    if counting { counts[2] += 1 }
    if logging && frames.isEmpty { pending = t.name }
    return v.value as! A
  }
  private func repair(_ n: Node) -> Bool {
    while n.dirty {
      for e in n.trace where e.dirty {
        if counting { repairStats[3] += 1 }
        let child = nodes[e.dst.name]!
        if e.kind == "force" {
          let seen = e.seen
          if demand(child, e) != seen || child.dirty { return false }
        } else if !e.holds(child) {
          return false
        }
        mark(e, false)
      }
    }
    return true
  }
  private func demand(_ n: Node, _ reuse: Edge?) -> Box {
    precondition(n.body != nil && !frames.contains { $0 === n }, "Invalid demand")
    clock += 1
    let e =
      reuse ?? link(ID(n.id.name, clock), n.result == nil ? "forceBegin" : "force", n.result?.1)
    if let (time, v) = n.result {
      event("forceBegin", ["edgeId": e.id, "cacheHit": time])
      let stale = n.dirty
      if stale { event("repairBegin", ["nodeId": n.id.json]) }
      if !stale || repair(n) {
        if counting && stale { repairStats[2] += 1 }
        if stale { event("repairEnd", ["nodeId": n.id.json, "outcome": "aligned"]) }
        event("forceEnd", ["edgeId": e.id])
        if counting { counts[5] += 1 }
        return v
      }
      unlink(n)
      let old = n.id
      clock += 1
      n.id = ID(old.name, clock)
      n.result = nil
      record(n)
      event("addNode", ["nodeId": n.id.json])
      event("repairEnd", ["nodeId": old.json, "outcome": "reevaluated"])
      if counting { counts[4] += 1 }
    } else {
      if reuse == nil { event("addEdge", ["edgeId": e.id]) }
      event("forceBegin", ["edgeId": e.id, "cacheMiss": true])
      if counting { counts[3] += 1 }
    }
    let start = clock
    let outer = scope
    scope = n.space
    frames.append(n)
    let v = n.body!(self)
    frames.removeLast()
    scope = outer
    clock += 1
    n.result = (clock, v)
    record(n)
    event("forceEnd", ["edgeId": e.id])
    e.kind = "force"
    e.seen = v
    e.start = start
    e.end = clock
    e.dirty = false
    if n.dirty { mark(e, true) }
    event("updateEdge", ["edgeId": e.id])
    record(e)
    return v
  }
}

public final class StandingGroup {
  private let engine: Engine
  private var live: [(Int, () -> Void)] = []
  private var serial = 0

  public init(_ engine: Engine) { self.engine = engine }

  public final class Observer<A: Equatable> {
    fileprivate let group: StandingGroup
    fileprivate let root: Thunk<A>
    fileprivate let id: Int
    fileprivate init(_ group: StandingGroup, _ root: Thunk<A>, _ id: Int) {
      self.group = group
      self.root = root
      self.id = id
    }
    public func release() { group.live.removeAll { $0.0 == self.id } }
    public func value() -> A? {
      guard group.live.contains(where: { $0.0 == id }) else { return nil }
      return group.engine.force(root)
    }
  }

  public func observe<A>(_ root: Thunk<A>) -> Observer<A> {
    _ = engine.force(root)
    serial += 1
    live.append((serial, { [engine] in _ = engine.force(root) }))
    return Observer(self, root, serial)
  }

  public func stabilize() {
    for (_, read) in live { read() }
  }
}
