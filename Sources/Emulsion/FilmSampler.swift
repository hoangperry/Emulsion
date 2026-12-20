import Foundation

private typealias RGB = SIMD3<Double>

struct FilmSampler {
  let image: Raster
  let table: [[Double]]
  let openings: FilmOpenings?
  let average: AreaSampler?

  func read(_ x: Int, _ y: Int, column: Int, row: Int) -> (rgb: SIMD3<Double>, light: Double) {
    let i = 3 * (row * image.width + column)
    let rgb = average?.read(image, table, x, y) ?? mappedRGB(image, table, at: i)
    guard let openings, openings.isRail(column, row) else { return (rgb, 0) }
    let light = average?.light(image, openings, x, y) ?? FilmOpenings.light(image, at: i)
    return (rgb, light)
  }
}

private func mappedRGB(_ image: Raster, _ table: [[Double]], at i: Int) -> RGB {
  RGB(
    table[0][Int(image.pixels[i])], table[1][Int(image.pixels[i + 1])],
    table[2][Int(image.pixels[i + 2])])
}

// Integrate the footprint of a print pixel after applying the film curves.
// Integer overlaps include fractional boundary pixels without crossing a crop.
struct AreaSampler {
  private struct Span {
    let start: Int
    let end: Int
    let step: Int
    let pixels: Range<Int>

    init(_ index: Int, start origin: Int, extent: Int, count: Int) {
      step = count
      start = origin * count + index * extent
      end = start + extent
      pixels = (start / count)..<((end - 1) / count + 1)
    }

    func weight(_ index: Int) -> Double {
      Double(min(end, (index + 1) * step) - max(start, index * step))
    }
  }

  private let columns: [Span]
  private let rows: [Span]
  private let factor: Double

  init(area: CGRect, width: Int, height: Int) {
    columns = (0..<width).map {
      Span($0, start: Int(area.minX), extent: Int(area.width), count: width)
    }
    rows = (0..<height).map {
      Span($0, start: Int(area.minY), extent: Int(area.height), count: height)
    }
    factor = 1 / (area.width * area.height)
  }

  fileprivate func read(_ image: Raster, _ table: [[Double]], _ x: Int, _ y: Int) -> RGB {
    let column = columns[x]
    let row = rows[y]
    var total = RGB.zero
    for v in row.pixels {
      var line = RGB.zero
      for u in column.pixels {
        let i = (v * image.width + u) * 3
        line += mappedRGB(image, table, at: i) * column.weight(u)
      }
      total += line * row.weight(v)
    }
    return total * factor
  }

  func light(_ image: Raster, _ openings: FilmOpenings, _ x: Int, _ y: Int) -> Double {
    let column = columns[x]
    let row = rows[y]
    var total = 0.0
    for v in row.pixels {
      for u in column.pixels where openings.isRail(u, v) {
        let i = (v * image.width + u) * 3
        total += FilmOpenings.light(image, at: i) * column.weight(u) * row.weight(v)
      }
    }
    return min(1, total * factor)
  }
}
