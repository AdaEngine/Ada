@testable import AdaUI
import Math
import Testing

@Suite("AdaUI path geometry bounds")
struct PathBoundsTests {
    @Test
    func resizedBackground() {
        let row = Rect(x: -20, y: 7, width: 174, height: 23)
        var path = Path()
        path.addRoundedRect(row, cornerRadius: 4)
        #expect(path.boundingRect == row)
        let copy = path
        path.addRect(Rect(x: 256, y: -4, width: 48, height: 4))
        #expect(path.boundingRect == Rect(x: -20, y: -4, width: 324, height: 34))
        #expect(copy.boundingRect == row)
    }

    @Test
    func onlyDrawableSegmentsContribute() {
        var path = Path()
        #expect(path.boundingRect == .zero)
        path.move(to: [150, -120])
        #expect(path.boundingRect == .zero)
        path.move(to: [-5, -12])
        path.addLine(to: [1, 4])
        path.closeSubpath()
        path.addQuadCurve(to: [5, -12], control: [0, -32])
        path.move(to: [110, 150])
        #expect(path.boundingRect == Rect(x: -5, y: -22, width: 10, height: 26))
    }

    @Test
    func internalExtrema() {
        var quadratic = Path()
        quadratic.move(to: [0, 0])
        quadratic.addQuadCurve(to: [3, 0], control: [6, 8])
        #expect(quadratic.boundingRect == Rect(x: 0, y: 0, width: 4, height: 4))

        var cubic = Path()
        cubic.move(to: [0, 0])
        cubic.addCurve(to: [12, 0], control1: [4, 12], control2: [8, -12])
        let bounds = cubic.boundingRect
        #expect(bounds.width == 12)
        #expect(abs(bounds.minY + 3.464102) < 0.00001)
        #expect(abs(bounds.maxY - 3.464102) < 0.00001)
    }

    @Test
    func ellipseAndDegenerateSegments() {
        let rect = Rect(x: -55, y: 35, width: 100, height: 30)
        var ellipse = Path()
        ellipse.addEllipse(in: rect)
        #expect(ellipse.boundingRect == rect)

        var path = Path()
        path.move(to: [-5, 0])
        path.addCurve(to: [-5, 0], control1: [-5, 8], control2: [-5, 8])
        #expect(path.boundingRect == Rect(x: -5, y: 0, width: 0, height: 6))
        path.addQuadCurve(to: [15, 20], control: [5, 10])
        #expect(path.boundingRect == Rect(x: -5, y: 0, width: 20, height: 20))
    }
}
