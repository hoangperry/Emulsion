import Foundation

/// ISO 1007 edge code. A tick is one half of a numbered pitch, so 0A is 1 and 1A is 3.
struct EdgeCode: Equatable, Sendable {
  let dxCode: String
  let tick: Int?

  init?(bits: [Bool]) {
    guard bits.count == 23 || bits.count == 31,
      bits.prefix(6).elementsEqual([true, false, true, false, true, false]),
      bits.suffix(4).elementsEqual([false, true, false, true]),
      !bits[13], bits.count == 23 || !bits[25],
      bits[6..<(bits.count - 4)].filter({ $0 }).count.isMultiple(of: 2)
    else { return nil }
    func number(_ range: Range<Int>) -> Int {
      bits[range].reduce(0) { $0 * 2 + ($1 ? 1 : 0) }
    }
    let product = number(6..<13)
    guard product > 0 else { return nil }
    dxCode = "\(product)-\(number(14..<18))"
    tick = bits.count == 31 ? number(18..<25) : nil
  }
}

struct EdgeMark: Sendable {
  let code: EdgeCode
  let position: Int
  let reversed: Bool
}

extension EdgeBand {
  // The clock is nearer the perforations. Use the five- and three-module
  // guards to discover direction and pitch, then sample the other track.
  func barcodes() -> [EdgeMark] {
    var marks = [EdgeMark]()
    for percent in [74, 65, 82, 56] {
      let row = height * percent / 100
      let dark = darkRuns(row: row)
      for i in dark.indices where dark[i].count > height / 3 {
        for count in [31, 23] {
          let end = i + (count - 7) / 2
          guard end < dark.count else { continue }
          let range = dark[i].lowerBound..<dark[end].upperBound
          let reversed = dark[i].count < dark[end].count
          let position = reversed ? range.upperBound : range.lowerBound
          guard !marks.contains(where: { abs($0.position - position) < height }),
            matchesClock(range, row: row, count: count, reversed: reversed)
          else { continue }
          for depth in [24, 16, 32, 40] {
            let bits = sample(range, row: height * depth / 100, count: count, reversed: reversed)
            if let code = EdgeCode(bits: bits) {
              marks.append(EdgeMark(code: code, position: position, reversed: reversed))
              break
            }
          }
        }
      }
    }
    return marks.sorted { $0.position < $1.position }
  }

  private func darkRuns(row: Int) -> [Range<Int>] {
    var ranges = [Range<Int>]()
    var x = 0
    while x < width {
      if pixels[row * width + x] >= 128 {
        x += 1
        continue
      }
      let start = x
      while x < width && pixels[row * width + x] < 128 { x += 1 }
      if x - start >= max(1, height / 18) { ranges.append(start..<x) }
    }
    return ranges
  }

  private func matchesClock(_ range: Range<Int>, row: Int, count: Int, reversed: Bool) -> Bool {
    guard (height / 12...height / 3).contains(range.count / count) else { return false }
    let bits = sample(range, row: row, count: count, reversed: reversed)
    return bits.indices.allSatisfy {
      bits[$0] == ($0 < 5 || $0 >= count - 3 || $0.isMultiple(of: 2))
    }
  }

  private func sample(_ range: Range<Int>, row: Int, count: Int, reversed: Bool) -> [Bool] {
    (0..<count).map { index in
      let offset = (index * 2 + 1) * range.count / (2 * count)
      let x = reversed ? range.upperBound - 1 - offset : range.lowerBound + offset
      let mid = row * width + x
      let average = Int(pixels[mid - width]) + Int(pixels[mid]) + Int(pixels[mid + width])
      return average < 128 * 3
    }
  }
}
