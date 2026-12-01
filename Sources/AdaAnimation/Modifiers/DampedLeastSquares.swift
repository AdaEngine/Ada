import Math

/// Work storage for a damped solve in goal space, where there are usually fewer rows than joint degrees of freedom.
struct DampedLeastSquares: Sendable {
    let columns: Int
    private let capacity: Int
    var jacobian: [Double]
    var error: [Double]
    var mobility: [Double]
    var bias: [Double]
    private var factor: [Double]
    private var rhs: [Double]
    var step: [Float]

    init(rows: Int, columns: Int) {
        self.columns = columns
        capacity = rows
        jacobian = Array(repeating: 0, count: rows * columns)
        error = Array(repeating: 0, count: rows)
        mobility = Array(repeating: 1, count: columns)
        bias = Array(repeating: 0, count: columns)
        factor = Array(repeating: 0, count: rows * rows)
        rhs = Array(repeating: 0, count: rows)
        step = Array(repeating: 0, count: columns)
    }

    mutating func setColumn(_ column: Int, row: Int, value: Vector3, weight: Float) {
        for axis in 0..<3 { jacobian[(row + axis) * columns + column] = Double(value[axis]) * Double(weight) }
    }

    mutating func solve(rows: Int, damping: Double) -> Bool {
        for row in 0..<rows {
            var residual = error[row]
            for column in 0..<columns { residual -= jacobian[row * columns + column] * bias[column] }
            rhs[row] = residual
            for other in 0...row {
                var value = row == other ? damping * damping : 0
                for column in 0..<columns { value += jacobian[row * columns + column] * mobility[column] * jacobian[other * columns + column] }
                for index in 0..<other { value -= factor[row * capacity + index] * factor[other * capacity + index] }
                if row == other {
                    guard value.isFinite, value > 0 else {
                        return false
                    }
                    factor[row * capacity + other] = value.squareRoot()
                } else {
                    factor[row * capacity + other] = value / factor[other * capacity + other]
                }
            }
        }
        for row in 0..<rows {
            for column in 0..<row { rhs[row] -= factor[row * capacity + column] * rhs[column] }
            rhs[row] /= factor[row * capacity + row]
        }
        for row in (0..<rows).reversed() {
            for column in (row + 1)..<rows { rhs[row] -= factor[column * capacity + row] * rhs[column] }
            rhs[row] /= factor[row * capacity + row]
        }
        for column in 0..<columns {
            var value = 0.0
            for row in 0..<rows { value += jacobian[row * columns + column] * rhs[row] }
            step[column] = Float(bias[column] + mobility[column] * value)
            guard step[column].isFinite else {
                return false
            }
        }
        return true
    }
}
