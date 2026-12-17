import AdaEngine
import Math

func orbitalRing() -> (structure: Geometry, lights: Geometry) {
    var structure = Geometry()
    var lights = Geometry()
    let center = Vector3(1660, 3220, 11750)
    let across = Vector3(0.40, 0, -0.916).normalized
    let planeNormal = across.cross(.up).normalized
    let vertical = (Vector3.up + planeNormal * 0.16).normalized
    let normal = across.cross(vertical).normalized
    let radius: Float = 4010
    let bays = 172
    let angleStep = 2 * Float.pi / Float(bays)
    let steel = Vector3(0.23, 0.28, 0.33)
    let armor = Vector3(0.41, 0.43, 0.45)

    func point(_ angle: Float, _ offset: Float, _ depth: Float) -> Vector3 {
        let radial = across * Math.cos(angle) + vertical * Math.sin(angle)
        return center + radial * (radius + offset * 1.22) + normal * depth
    }

    for bay in 0..<bays {
        let a = Float(bay) * angleStep
        let b = a + angleStep
        let prismColor = steel * (1 + cell(bay, 11) * 0.17)
        for rail: Float in [-160, 155] {
            for face: Float in [-112, 112] {
                structure.beam(from: point(a, rail, face), to: point(b, rail, face), width: 43, depth: 38, color: prismColor)
            }
        }
        for face: Float in [-112, 112] {
            structure.beam(from: point(a, -168, face), to: point(a, 164, face), width: 33, depth: 37, color: steel)
            let direction: Float = bay.isMultiple(of: 2) ? 1 : -1
            structure.beam(from: point(a, 145 * direction, face), to: point(b, -145 * direction, face), width: 21, depth: 22, color: prismColor)
        }
        for rail: Float in [-161, 154] {
            structure.beam(from: point(a, rail, -138), to: point(a, rail, 138), width: 34, depth: 38, color: steel)
        }
        if bay % 9 < 7 && bay % 37 != 12 {
            let aPanel = a + angleStep * 0.08
            let bPanel = b - angleStep * 0.10
            let panelColor = armor * (0.8 + (cell(bay, 15) + 1) * 0.14)
            for face: Float in [-132, 132] {
                structure.quad(
                    point(aPanel, -124, face),
                    point(bPanel, -124, face),
                    point(bPanel, 103, face),
                    point(aPanel, 103, face),
                    color: panelColor
                )
                structure.beam(from: point(aPanel, 77, face), to: point(bPanel, 77, face), width: 13, depth: 13, color: steel * 0.51)
            }
        }
        if bay.isMultiple(of: 4) {
            for face: Float in [-143, 143] {
                let aLamp = a + angleStep * 0.12
                let bLamp = a + angleStep * 0.48
                lights.beam(from: point(aLamp, -150, face), to: point(bLamp, -150, face), width: 11, depth: 11, color: [1, 0.31, 0.06])
            }
        }
        if bay.isMultiple(of: 13) {
            structure.beam(from: point(a, -180, 103), to: point(a, -265, 108), width: 24, depth: 20, color: steel)
        }
    }
    return (structure, lights)
}

func explorer() -> Geometry {
    var figure = Geometry()
    let orange = Vector3(0.82, 0.157, 0.015)
    let burnt = Vector3(0.43, 0.070, 0.012)
    let seam = Vector3(0.26, 0.048, 0.015)
    let trousers = Vector3(0.037, 0.045, 0.063)
    let boots = Vector3(0.023, 0.024, 0.029)
    let frame = Vector3(0.11, 0.14, 0.15)
    let canvas = Vector3(0.18, 0.20, 0.19)
    let buckle = Vector3(0.37, 0.42, 0.42)

    for sign: Float in [-1, 1] {
        let ankle = sign * 0.19
        let hip = sign * 0.12
        figure.ellipsoid([ankle, 0.084, 0.042], [0.097, 0.084, 0.193], color: boots)
        figure.ellipsoid([ankle, 0.035, 0.035], [0.101, 0.031, 0.199], color: frame)
        figure.ellipsoid([ankle, 0.163, -0.018], [0.087, 0.131, 0.103], color: boots)
        figure.ellipsoid(
            [sign * 0.175, 0.34, -0.004],
            [0.091, 0.236, 0.092],
            color: trousers,
            axis: [-sign * 0.12, 1, 0],
            texture: 0.075,
            folds: 0.018
        )
        figure.ellipsoid(
            [hip, 0.66, 0.015],
            [0.117, 0.271, 0.121],
            color: trousers,
            axis: [-sign * 0.19, 1, 0.04],
            texture: 0.069,
            folds: 0.016
        )
        figure.ellipsoid([sign * 0.212, 0.61, 0.009], [0.054, 0.104, 0.072], color: trousers * 1.3, texture: 0.09, folds: 0.023)
        figure.ellipsoid(
            [sign * 0.235, 1.32, 0.014],
            [0.104, 0.202, 0.111],
            color: orange,
            axis: [-sign * 0.41, 1, 0],
            texture: 0.09,
            folds: 0.041
        )
        figure.ellipsoid(
            [sign * 0.310, 1.10, 0.006],
            [0.078, 0.164, 0.101],
            color: orange,
            axis: [-sign * 0.09, 1, 0.05],
            texture: 0.105,
            folds: 0.045
        )
        figure.ellipsoid([sign * 0.321, 0.977, 0.009], [0.072, 0.051, 0.080], color: seam)
        figure.ellipsoid([sign * 0.321, 0.918, 0.025], [0.057, 0.086, 0.060], color: boots, axis: [-sign * 0.21, 1, 0])
        figure.ellipsoid([sign * 0.294, 0.927, 0.064], [0.031, 0.057, 0.029], color: boots)
        for index in 0..<4 {
            let y = 1.085 + Float(index) * 0.046
            let x = sign * (0.315 - Float(index) * 0.012)
            let end = Vector3(x + sign * 0.048, y + 0.010, -0.079)
            let middle = Vector3(x, y, -0.101)
            let start = Vector3(x - sign * 0.047, y - 0.009, -0.069)
            figure.beam(from: start, to: middle, width: 0.006, depth: 0.003, color: burnt)
            figure.beam(from: middle, to: end, width: 0.006, depth: 0.003, color: burnt)
        }
        let pocketX = sign * 0.215
        figure.beam(
            from: [pocketX, 0.658, -0.062],
            to: [pocketX, 0.553, -0.054],
            width: 0.007,
            depth: 0.005,
            color: boots
        )
        figure.beam(
            from: [ankle - 0.071, 0.060, -0.098],
            to: [ankle + 0.071, 0.060, -0.098],
            width: 0.012,
            depth: 0.012,
            color: frame
        )
    }
    figure.ellipsoid([0, 0.878, 0], [0.220, 0.134, 0.139], color: trousers)
    figure.ellipsoid([0, 1.178, 0.022], [0.216, 0.357, 0.154], color: orange, texture: 0.10)
    figure.ellipsoid([0, 1.020, 0.022], [0.228, 0.152, 0.162], color: orange, texture: 0.11)
    figure.ellipsoid([0, 0.927, 0.008], [0.222, 0.040, 0.157], color: burnt, texture: 0.12)
    figure.ellipsoid([0, 1.443, 0.012], [0.178, 0.072, 0.138], color: burnt, texture: 0.09, folds: 0.041)
    figure.ellipsoid([-0.015, 1.593, 0.033], [0.138, 0.179, 0.145], color: orange, axis: [0.12, 1, 0.09], texture: 0.10)
    figure.ellipsoid([-0.017, 1.589, 0.137], [0.106, 0.115, 0.056], color: boots)
    figure.ellipsoid([0, 1.220, -0.192], [0.166, 0.227, 0.114], color: frame, texture: 0.09)
    figure.ellipsoid([0, 1.264, -0.267], [0.146, 0.171, 0.058], color: canvas, texture: 0.10)
    figure.ellipsoid([0, 1.108, -0.280], [0.127, 0.058, 0.063], color: canvas * 0.78)
    figure.ellipsoid([0.030, 1.226, -0.322], [0.067, 0.064, 0.018], color: buckle)
    figure.ellipsoid([0.030, 1.226, -0.338], [0.048, 0.046, 0.011], color: frame)
    for sign: Float in [-1, 1] {
        figure.beam(from: [sign * 0.099, 1.435, -0.272], to: [sign * 0.123, 1.029, -0.287], width: 0.023, depth: 0.013, color: boots)
        figure.beam(from: [sign * 0.156, 1.223, -0.232], to: [sign * 0.237, 1.087, -0.033], width: 0.032, depth: 0.017, color: frame)
        figure.beam(from: [sign * 0.122, 1.101, -0.285], to: [sign * 0.122, 1.140, -0.285], width: 0.040, depth: 0.027, color: buckle)
    }
    figure.ellipsoid([-0.156, 1.218, -0.189], [0.047, 0.158, 0.049], color: buckle)
    figure.ellipsoid([-0.156, 1.363, -0.189], [0.039, 0.029, 0.039], color: boots)
    figure.beam(from: [-0.066, 1.448, -0.225], to: [0.067, 1.448, -0.225], width: 0.018, depth: 0.020, color: buckle)
    figure.beam(from: [-0.061, 1.331, -0.323], to: [0.058, 1.331, -0.323], width: 0.028, depth: 0.014, color: burnt)
    let hoodSeam: [Vector3] = [
        [-0.04, 1.75, -0.032], [-0.05, 1.708, -0.078], [-0.057, 1.63, -0.109], [-0.06, 1.553, -0.101],
    ]
    for (a, b) in zip(hoodSeam, hoodSeam.dropFirst()) {
        figure.beam(from: a, to: b, width: 0.006, depth: 0.005, color: burnt)
    }
    return figure
}

func backpackDisplay() -> Geometry {
    var display = Geometry()
    for index in 0..<5 {
        let x = -0.025 + Float(index) * 0.018
        display.beam(
            from: [x, 1.319, -0.333],
            to: [x, 1.337, -0.333],
            width: 0.010,
            depth: 0.009,
            color: .one
        )
    }
    return display
}

func ribbonSegment() -> Geometry {
    var segment = Geometry()
    let orange = Vector3(0.85, 0.14, 0.013)
    segment.quad([-0.014, 0, 0], [0.014, 0, 0], [0.013, 0, 1.065], [-0.013, 0, 1.065], color: orange)
    return segment
}
