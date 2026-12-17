import Adapton
import Foundation

private indirect enum Value: Equatable {
  case number(Int), pair(Value,Value), ref(Cell<Value>)

  var number: Int {
    guard case .number(let x) = self else { fatalError("expected integer") }
    return x
  }
  var fields: (Value,Value) {
    guard case .pair(let x,let y) = self else { fatalError("expected pair") }
    return (x,y)
  }
}

// Own each trial independently. Thunks use the engine passed by force.
final class Portable {
  private var bodies: [String:[String]] = [:]
  private var chunks: [String:Thunk<Value>] = [:]

  private func execute(_ id: String, _ g: Engine) -> Value {
    let words = bodies[id]!
    var i = 1
    var regs: [Value] = []
    func word() -> String { defer { i += 1 }; return words[i] }
    func read() -> Value { regs[Int(word())!] }
    while i < words.count {
      let v: Value
      switch word() {
      case "N": v = .number(Int(word())!)
      case "P": v = .pair(read(),read())
      case "F": v = read().fields.0
      case "S": v = read().fields.1
      case "A": v = .number(read().number + read().number)
      case "C":
        let same = read() == read()
        let yes = read(), no = read()
        v = same ? yes : no
      case "G":
        guard case .ref(let cell) = read() else { fatalError("expected cell") }
        v = g.get(cell)
      case "R": v = .ref(g.cellAt(word()))
      case "W": v = .ref(g.cell(word(),read()))
      case "Q": v = g.force(chunks[word()]!)
      case "M":
        let name = word(), key = word()
        v = g.memo(name,key) { self.execute(key,$0) }
      default: fatalError("unknown instruction")
      }
      regs.append(v)
    }
    return regs[Int(words[0])!]
  }

  func run(_ path: String) throws {
    let g = Engine(history:true)
    let dir = URL(fileURLWithPath:path)
    let source = try String(contentsOf:dir.appendingPathComponent("program"),encoding:.utf8)
    var output = ""
    for line in source.split(separator:"\n") {
      let w = line.split(separator:" ").map(String.init)
      switch w[0] {
      case "B": bodies[w[1]] = Array(w.dropFirst(2))
      case "I": _ = execute(w[1],g)
      case "T":
        let key = w[2]
        chunks[w[1]] = g.thunk(w[1],key) { self.execute(key,$0) }
      case "D":
        var row: [Int] = []
        for key in w.dropFirst() {
          var xs = execute(key,g)
          while xs != .number(0) {
            let (head,tail) = xs.fields
            row.append(head.number)
            xs = tail
          }
        }
        output += "OUT \(row)\n"
      default: fatalError("unknown command")
      }
    }
    try output.write(to:dir.appendingPathComponent("swift.out"),atomically:true,encoding:.utf8)
    try g.history().write(to:dir.appendingPathComponent("swift.json"))
  }
}
