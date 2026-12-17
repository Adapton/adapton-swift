import Adapton
import Foundation

struct Pair<A: Equatable, B: Equatable>: Equatable {
  let a: A
  let b: B
  init(_ a: A, _ b: B) {
    self.a = a
    self.b = b
  }
}
struct Experiment: Decodable {
  let kind: String
  let shape: String?
  let n: Int
  let k: Int
  let seed: Int?
  let mode: String?
  let edits: [Edit]
}
struct Edit: Decodable {
  let position: Int
  let number: Int?
  let operation: String?
  init(from decoder: Decoder) throws {
    var data = try decoder.unkeyedContainer()
    position = try data.decode(Int.self)
    if let v = try? data.decode(Int.self) {
      number = v
      operation = nil
    } else {
      number = nil
      operation = try data.decode(String.self)
    }
  }
}

func emit(_ values: [Int]) {
  print("OUT " + String(decoding: try! JSONEncoder().encode(values), as: UTF8.self))
}

// Fixed-key SipHash-1-3 for the shared naming convention.
func hashName(_ s: String) -> UInt64 {
  var a: UInt64 = 0x736f_6d65_7073_6575
  var b: UInt64 = 0x646f_7261_6e64_6f6d
  var c: UInt64 = 0x6c79_6765_6e65_7261
  var d: UInt64 = 0x7465_6462_7974_6573
  func rotate(_ x: UInt64, _ k: Int) -> UInt64 { (x << k) | (x >> (64 - k)) }
  func mix() {
    a &+= b
    b = rotate(b, 13) ^ a
    a = rotate(a, 32)
    c &+= d
    d = rotate(d, 16) ^ c
    a &+= d
    d = rotate(d, 21) ^ a
    c &+= b
    b = rotate(b, 17) ^ c
    c = rotate(c, 32)
  }
  var bytes = Array(s.utf8)
  let length = bytes.count
  bytes += Array(repeating: 0, count: 7 - length % 8)
  bytes.append(UInt8(truncatingIfNeeded: length))
  for i in stride(from: 0, to: bytes.count, by: 8) {
    var word: UInt64 = 0
    for j in 0..<8 { word |= UInt64(bytes[i + j]) << (8 * j) }
    d ^= word
    mix()
    a ^= word
  }
  c ^= 255
  for _ in 0..<3 { mix() }
  return a ^ b ^ c ^ d
}
func level(_ s: String) -> Int {
  let h = hashName(s)
  var result = 0
  for i in 0..<4 {
    let lane = UInt16(truncatingIfNeeded: h >> (16 * i))
    result += lane.trailingZeroBitCount << (6 * i)
  }
  return result
}

let args = CommandLine.arguments
if args[1] == "--portable" {
  for path in args.dropFirst(2) { try Portable().run(path) }
  exit(0)
}
let ex = try JSONDecoder().decode(Experiment.self, from: Data(args[1].utf8))
let graph = Engine(history: true)
if ex.kind == "typecheck" { Checker(graph, ex).run() } else { Trees(graph, ex).run() }
try graph.history().write(to: URL(fileURLWithPath: args[2]))
