import Adapton
import Dispatch

typealias Block = [Int]
typealias Edits = [(Int, Block)]
func merge(_ a: Block, _ b: Block, _ cap: Int) -> Block {
  var i = 0
  var j = 0
  var out = Block()
  out.reserveCapacity(min(cap, a.count + b.count))
  while i + j < cap && (i < a.count || j < b.count) {
    if j == b.count || (i < a.count && a[i] <= b[j]) {
      out.append(a[i])
      i += 1
    } else {
      out.append(b[j])
      j += 1
    }
  }
  return out
}
func run(_ xs: [Block], _ edits: Edits, _ cap: Int) -> [Block] {
  let g = Engine()
  let cells = xs.enumerated().map { g.cell("x\($0.offset)", $0.element) }
  func build(_ i: Int, _ l: Int, _ r: Int) -> Thunk<Block> {
    if l + 1 == r {
      let x = cells[l]
      return g.thunk("t\(i)", x) { $0.get(x).sorted() }
    }
    let mid = (l + r) / 2
    let a = build(i * 2, l, mid)
    let b = build(i * 2 + 1, mid, r)
    return g.thunk("t\(i)", [a, b]) { merge($0.force(a), $0.force(b), cap) }
  }
  let root = build(1, 0, cells.count)
  var rows = [g.force(root)]
  for (p, x) in edits {
    g.put(cells[p], x)
    rows.append(g.force(root))
  }
  return rows
}
func plain(_ xs: [Block], _ edits: Edits) -> [Block] {
  var blocks = xs
  var rows = [blocks.flatMap { $0 }.sorted()]
  for (p, x) in edits {
    blocks[p] = x
    rows.append(blocks.flatMap { $0 }.sorted())
  }
  return rows
}
while let line = readLine() {
  let args = line.split(separator: " ").map { Int($0)! }
  let n = args[0]
  let m = args[2]
  let rot = args[3]
  var seed = args[1]
  let xs = (0..<(n / 256)).map { _ in
    (0..<256).map { _ in
      seed = seed * 48271 % 2_147_483_647
      return seed
    }
  }
  let edits: Edits = (0..<m).map { i in
    let p = (11 + 37 * i) % xs.count
    var x = xs[p]
    x[0] = -i - 1
    return (p, x)
  }
  let caps = [0, 256, n / 10, n]
  var rows = Array(repeating: [Block](), count: 4)
  var times = Array(repeating: UInt64(0), count: 4)
  for i in 0..<4 {
    let j = (i + rot) % 4
    let start = DispatchTime.now().uptimeNanoseconds
    rows[j] = j == 0 ? plain(xs, edits) : run(xs, edits, caps[j])
    times[j] = DispatchTime.now().uptimeNanoseconds - start
  }
  for j in 1..<4 { precondition(rows[j] == rows[0].map { Array($0.prefix(caps[j])) }) }
  print(times.map { String($0) }.joined(separator: " "))
}
