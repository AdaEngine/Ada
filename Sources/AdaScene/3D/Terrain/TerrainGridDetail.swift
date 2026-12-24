/// Index-only levels for a continuous row-major height field. Every coarse
/// patch retains all boundary vertices, including beside full-detail neighbors.
public struct TerrainGridDetail: Hashable, Sendable {
    public let columns: Range<Int>
    public let rows: Range<Int>
    public let stride: Int

    public init?(columns: Range<Int>, rows: Range<Int>, stride: Int) {
        guard !columns.isEmpty, !rows.isEmpty, columns.lowerBound >= 0, rows.lowerBound >= 0,
              columns.upperBound < stride, stride <= Int(UInt32.max),
              rows.upperBound < Int(UInt32.max) / stride else { return nil }
        self.columns = columns
        self.rows = rows
        self.stride = stride
    }

    /// A patch covers cells, so the last vertex is at the inclusive upper bound.
    public func indices(coarse: Bool) -> [UInt32] {
        var result: [UInt32] = []
        let step = coarse ? 4 : 1
        func index(_ x: Int, _ y: Int) -> UInt32 { UInt32(y * stride + x) }
        for y in Swift.stride(from: rows.lowerBound, to: rows.upperBound, by: step) {
            let bottom = min(y + step, rows.upperBound)
            for x in Swift.stride(from: columns.lowerBound, to: columns.upperBound, by: step) {
                let right = min(x + step, columns.upperBound)
                if right - x < 3 || bottom - y < 3 {
                    for row in y..<bottom {
                        for col in x..<right {
                            let a = index(col, row)
                            let b = index(col, row + 1)
                            result.append(contentsOf: [a, b, a + 1, a + 1, b, b + 1])
                        }
                    }
                } else {
                    let center = index((x + right) / 2, (y + bottom) / 2)
                    for row in y..<bottom {
                        result.append(contentsOf: [center, index(x, row), index(x, row + 1)])
                        result.append(contentsOf: [center, index(right, row + 1), index(right, row)])
                    }
                    for col in x..<right {
                        result.append(contentsOf: [center, index(col, bottom), index(col + 1, bottom)])
                        result.append(contentsOf: [center, index(col + 1, y), index(col, y)])
                    }
                }
            }
        }
        return result
    }
}
