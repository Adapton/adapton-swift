import Foundation

@main
struct Settled {
  static func main() throws {
    let g = Engine(history: true)
    var tasks = [String: Thunk<[Int]>]()
    func read(_ name: String) -> [Int] { g.get(g.cellAt(name)) }
    func task(_ op: String, _ args: [String]) -> [Int] {
      func force(_ i: Int) -> [Int] { g.force(tasks[args[i]]!) }
      switch op {
      case "leaf": return read(args[0])
      case "end": return [Int(args[0])!]
      case "first": return [read("published")[0]]
      case "wrap": return force(0)
      case "publish":
        let xs = force(0)
        _ = g.cell("published", xs)
        return xs
      case "observe":
        let xs = force(0)
        _ = force(1)
        return xs
      case "range": return force(0).filter { Int(args[1])! <= $0 && $0 < Int(args[2])! }
      case "gate": return read("present")[0] == 1 ? force(1) + force(2) : [Int(args[0])!]
      case "join": return force(0) + force(1)
      case "merge": return (force(0) + force(1)).sorted()
      default: fatalError(op)
      }
    }
    let lines = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
    for line in lines.split(separator: "\n") {
      let a = line.split(separator: " ").map(String.init)
      let name = a[1]
      switch a[0] {
      case "cell": _ = g.cell(name, a.dropFirst(2).map { Int($0)! })
      case "task":
        let t = g.thunk(name, a) { _ in task(a[2], Array(a.dropFirst(3))) }
        tasks[name] = t
      case "demand":
        let root = tasks[name]!
        print("OUT", g.force(root))
        if CommandLine.arguments[3] == "on" { _ = g.checkpoint(root) }
        print("COUNTS", g.countsV8)
      default: fatalError(String(line))
      }
    }
    try g.history().write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
  }
}
