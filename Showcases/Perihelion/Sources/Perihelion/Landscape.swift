import AdaEngine
import AdaRender
import Foundation
import Math

private struct Summit {
    let x: Float
    let z: Float
    let height: Float
    let width: Float
    let length: Float
}

private let westFace: [Summit] = [
    .init(x: -980, z: 900, height: 1530, width: 880, length: 720),
    .init(x: -1430, z: 1610, height: 2240, width: 1300, length: 1210),
    .init(x: -1850, z: 3000, height: 2170, width: 1900, length: 1770),
    .init(x: -2580, z: 4680, height: 2020, width: 2250, length: 1680),
    .init(x: -2810, z: 5980, height: 1470, width: 2490, length: 1650),
    .init(x: -3570, z: 7540, height: 1740, width: 2640, length: 2310),
]

private let easternRange: [Summit] = [
    .init(x: 4230, z: 5540, height: 3140, width: 2600, length: 1500),
    .init(x: 5360, z: 6830, height: 3580, width: 2500, length: 1770),
    .init(x: 4525, z: 8300, height: 3500, width: 2040, length: 2780),
    .init(x: 6110, z: 9200, height: 4630, width: 3210, length: 2330),
    .init(x: 7200, z: 10510, height: 4820, width: 3020, length: 2540),
    .init(x: 6320, z: 11820, height: 3520, width: 3700, length: 2440),
    .init(x: 8200, z: 14300, height: 5270, width: 5100, length: 3480),
]

private let horizonRange: [Summit] = (0..<23).map { index in
    let x = -23000 + Float(index) * 2030
    return Summit(
        x: x,
        z: 22000 + cell(index, 43) * 4000,
        height: 890 + cell(index, 40) * 650,
        width: 2400 + cell(index, 33) * 800,
        length: 2300 + cell(index, 88) * 1300
    )
}

private func cliffBrow(_ x: Float) -> Float {
    1.75 + 0.30 * Math.sin(x * 0.65) + noise(x * 0.7, 73) * 0.31
}

func cliffHeight(_ x: Float, _ z: Float) -> Float {
    let drop = max(0, z - cliffBrow(x))
    let terrace = strata(x * 0.29, z * 0.46) * 0.72 + strata(x * 3.8, z * 2.4) * 0.14
    let brokenEdge = min(8.4, drop * 3.5) + max(0, drop - 2) * 0.72
    let fissures = strata(x * 13 + z * 3, z * 7) * 0.07 + noise(x * 2.0 + z * 0.5, z * 0.8) * 0.13
    let dx = x - 1.47, dz = z - 0.1
    let clearance = smooth(((dx * dx + dz * dz).squareRoot() - 0.33) * 1.25)
    return 3_300 + terrace + fissures * clearance - abs(x - 2.0) * 0.12 - brokenEdge - max(0, -x - 3) * 0.48
}

func overlook() -> Geometry {
    var mesh = topography(
        x: -18...23,
        z: -16...27,
        nx: 255,
        nz: 240,
        snowLine: 3_300.32,
        detailSize: 0.34,
        height: cliffHeight
    )
    // The central difference crosses the drop at the brow. Split only the bad corners there
    // so the lit terrace keeps an outward normal instead of inheriting the face below it.
    mesh.constrainNormalsNearCrease { point in abs(point.z - cliffBrow(point.x)) < 0.55 }
    return mesh
}

func mountainRanges() -> [(String, Geometry)] {
    [
        ("Shadowed western wall", massif(westFace, x: -6700 ... -355, z: 280...11100, nx: 238, nz: 225, base: 2010, snow: 2980)),
        ("Sunlit eastern summits", massif(easternRange, x: 2080...16200, z: 3500...20100, nx: 236, nz: 245, base: 1450, snow: 2720)),
        ("Horizon ridges", massif(horizonRange, x: -26700...25900, z: 16000...29200, nx: 221, nz: 81, base: 2550, snow: 3110)),
    ]
}

private func massif(
    _ summits: [Summit],
    x: ClosedRange<Float>,
    z: ClosedRange<Float>,
    nx: Int,
    nz: Int,
    base: Float,
    snow: Float
) -> Geometry {
    topography(x: x, z: z, nx: nx, nz: nz, snowLine: snow, detailSize: 81) { x, z in
        let offsetX = strata(x / 1130, z / 870) * 520
        let offsetZ = strata(z / 1290, x / 1020) * 470
        var envelope: Float = 0
        for peak in summits {
            let u = (x - peak.x + offsetX) / peak.width
            let v = (z - peak.z + offsetZ) / peak.length
            let distance = (u * u + v * v).squareRoot()
            let cone = max(0, 1 - distance)
            envelope = max(envelope, cone * (0.65 + 0.35 * cone) * peak.height)
        }
        let amplitude = min(1, envelope / 800)
        let flutes = abs(strata(x / 219 + z / 640, z / 479)) * 440
        let ridges = strata(x / 340, z / 510) * 540 + strata(x / 91, z / 143) * 160
        let gullies = -abs(strata(x / 113 + z / 290, z / 220)) * 118
        let fracture = strata(x / 57 + z / 163, z / 83) * 85
        return base + envelope + (ridges - flutes + gullies + fracture) * amplitude
    }
}

private func topography(
    x: ClosedRange<Float>,
    z: ClosedRange<Float>,
    nx: Int,
    nz: Int,
    snowLine: Float,
    detailSize: Float,
    height: (Float, Float) -> Float
) -> Geometry {
    var result = Geometry()
    let dx = (x.upperBound - x.lowerBound) / Float(nx)
    let dz = (z.upperBound - z.lowerBound) / Float(nz)
    for row in 0...nz {
        for column in 0...nx {
            let a = x.lowerBound + (Float(column) + cell(column, row) * 0.21) * dx
            let b = z.lowerBound + (Float(row) + cell(row, column + 992) * 0.21) * dz
            let y = height(a, b)
            let slopeX = (height(a + dx, b) - height(a - dx, b)) / (2 * dx)
            let slopeZ = (height(a, b + dz) - height(a, b - dz)) / (2 * dz)
            let normal = Vector3(-slopeX, 1, -slopeZ).normalized
            let grain = strata(a / detailSize, b / detailSize)
            let grainBand = noise(a / (detailSize * 2.6) + y / (detailSize * 0.8), b / (detailSize * 6.2))
            let nearby = detailSize < 1
            let snowHeight = (y - snowLine) * (nearby ? 0.18 : 0.00029)
            let gullies = abs(strata(a / (nearby ? 0.66 : 180) + b / (nearby ? 1.5 : 310), b / (nearby ? 1.5 : 310)))
            let snowDrift = grainBand * 0.31 + grain * 0.75 - gullies * 0.28
            let snow = smooth((normal.y - 0.65 + snowHeight + snowDrift) * 5.2)
            let strataLine = noise(a / (detailSize * 2.8) + y / detailSize + b / (detailSize * 3.1), b / (detailSize * 4.1))
            let grit = 1 + grain * 0.70 + grainBand * 0.21 + strataLine * 0.38
            let stone = Vector3(0.094, 0.108, 0.127) * grit
            let ice = Vector3(0.65, 0.72, 0.77) * (0.90 + grain * 0.24)
            result.vertex([a, y, b], normal, stone * (1 - snow) + ice * snow)
        }
    }
    let stride = UInt32(nx + 1)
    for row in 0..<nz {
        for column in 0..<nx {
            let i = UInt32(row) * stride + UInt32(column)
            if (row + column).isMultiple(of: 2) {
                result.indices += [i, i + stride, i + 1, i + 1, i + stride, i + stride + 1]
            } else {
                result.indices += [i, i + stride, i + stride + 1, i, i + stride + 1, i + 1]
            }
        }
    }
    return result
}

/// Thin, broken cirrus high above the raymarched valley layer.
func cirrus(center: Vector3, width: Float, height: Float, seed: Float) -> Geometry {
    var result = Geometry()
    let rows = 34
    let columns = 100
    for row in 0...rows {
        let v = Float(row) / Float(rows) * 2 - 1
        for column in 0...columns {
            let u = Float(column) / Float(columns) * 2 - 1
            let bend = strata(u * 3.8 + seed, v * 3) * 0.39
            let taper = 1 - u * u - (v + bend) * (v + bend) * 0.72
            let billow = strata(u * 8 + seed, v * 4 - u * 2)
            let fibers = strata(u * 6 + seed, v * 13 + u * 2)
            let boundary = smooth((1 - abs(u)) * 6) * smooth((1 - abs(v)) * 5)
            let opacity = smooth(taper * 1.55 - 0.56 + billow * 1.5 + fibers * 1.22) * 0.53 * boundary
            let edge = smooth((0.26 - abs(opacity - 0.19)) * 3) * (1 - smooth(v + 0.34))
            let shade = Vector3(0.24, 0.27, 0.34) * (0.86 + billow * 0.53)
            let gold = Vector3(0.65, 0.32, 0.134) * edge
            let position = center + Vector3(u * width, v * height, u * 640)
            result.vertex(position, [0, 0, -1], shade + gold, alpha: opacity)
        }
    }
    let stride = UInt32(columns + 1)
    for row in 0..<rows {
        for column in 0..<columns {
            let i = UInt32(row) * stride + UInt32(column)
            result.indices += [i, i + stride, i + 1, i + 1, i + stride, i + stride + 1]
        }
    }
    return result
}

// Repeating linear albedo modulation. The macro-scale snow bands are still authored by slope and height.
func rockDetailTexture() -> Texture2D {
    let size = 256
    func tile(_ x: Float, _ z: Float, cells: Int, seed: Int) -> Float {
        let i = Int(x.rounded(.down)), j = Int(z.rounded(.down))
        let u = smooth(x - Float(i)), v = smooth(z - Float(j))
        func sample(_ a: Int, _ b: Int) -> Float {
            cell(a & (cells - 1), (b & (cells - 1)) + seed)
        }
        let a = Math.lerpf(sample(i, j), sample(i + 1, j), u)
        let b = Math.lerpf(sample(i, j + 1), sample(i + 1, j + 1), u)
        return Math.lerpf(a, b, v)
    }
    var pixels = Data(capacity: size * size * 4)
    for row in 0..<size {
        for column in 0..<size {
            let u = (Float(column) + 0.5) / Float(size)
            let v = (Float(row) + 0.5) / Float(size)
            let grain = tile(u * 64, v * 64, cells: 64, seed: 39)
            let pattern = tile(u * 8, v * 8, cells: 8, seed: 81)
            let layers = tile(u * 32 + v * 32, v * 32, cells: 32, seed: 22)
            let vein = 1 - smooth(abs(layers + pattern * 0.24) * 7.0)
            let value = limit(0.90 + grain * 0.09 + pattern * 0.13 - vein * 0.24)
            let shade = UInt8(value * 255)
            pixels.append(contentsOf: [shade, shade, shade, 255])
        }
    }
    return Texture2D(
        image: Image(width: size, height: size, data: pixels, format: .rgba8),
        samplerDescription: .init(
            minFilter: .linear,
            magFilter: .linear,
            mipFilter: .notMipmapped,
            addressModeU: .repeat,
            addressModeV: .repeat
        )
    )
}
