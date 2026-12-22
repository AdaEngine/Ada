import AdaScriptCompilerCore
import Testing

@Suite("Web Player 3D physics body scene component")
struct AdaWebPlayerPhysicsBody3DTests {
    private func make(
        mode: String? = "dynamic",
        gravityScale: Double? = 1,
        linearVelocity: [Double]? = [0, 0, 0],
        angularVelocity: [Double]? = [0, 0, 0],
        friction: Double? = 0.6,
        restitution: Double? = 0,
        density: Double? = 1,
        mass: Double? = 1,
        shapeCount: Int = 1
    ) throws -> AdaWebPlayerPhysicsBody3D {
        try AdaWebPlayerPhysicsBody3D(
            mode: mode,
            gravityScale: gravityScale,
            linearVelocity: linearVelocity,
            angularVelocity: angularVelocity,
            friction: friction,
            restitution: restitution,
            density: density,
            mass: mass,
            shapeCount: shapeCount
        )
    }

    @Test("Studio's default payload is accepted unchanged")
    func studioDefaults() throws {
        let body = try make()
        #expect(body.mode == .dynamic)
    }

    @Test("Missing fields use Studio's defaults")
    func defaults() throws {
        let body = try AdaWebPlayerPhysicsBody3D(
            mode: nil,
            gravityScale: nil,
            linearVelocity: nil,
            angularVelocity: nil,
            friction: nil,
            restitution: nil,
            density: nil,
            mass: nil,
            shapeCount: 1
        )
        #expect(body.mode == .dynamic)
    }

    @Test("All three modes are accepted", arguments: ["static", "dynamic", "kinematic"])
    func modes(name: String) throws {
        #expect(try make(mode: name).mode.rawValue == name)
    }

    @Test("An unknown mode is rejected", arguments: ["", "Dynamic", "rigid"])
    func unknownMode(name: String) {
        #expect(throws: AdaWebPlayerProjectError.self) { try make(mode: name) }
    }

    @Test("A body needs at least one shape")
    func shapes() {
        #expect(throws: AdaWebPlayerProjectError.self) { try make(shapeCount: 0) }
    }

    @Test("Non-finite or negative material and mass values are rejected")
    func invalidScalars() {
        for value in [-1.0, .infinity, .nan] {
            #expect(throws: AdaWebPlayerProjectError.self) { try make(friction: value) }
            #expect(throws: AdaWebPlayerProjectError.self) { try make(restitution: value) }
            #expect(throws: AdaWebPlayerProjectError.self) { try make(density: value) }
            #expect(throws: AdaWebPlayerProjectError.self) { try make(mass: value) }
        }
    }

    @Test("Gravity scale may be negative but must be finite")
    func gravityScale() throws {
        _ = try make(gravityScale: -1)
        #expect(throws: AdaWebPlayerProjectError.self) { try make(gravityScale: .nan) }
        #expect(throws: AdaWebPlayerProjectError.self) { try make(gravityScale: .infinity) }
    }

    @Test("Velocities need three finite components")
    func velocities() {
        #expect(throws: AdaWebPlayerProjectError.self) { try make(linearVelocity: [0, 0]) }
        #expect(throws: AdaWebPlayerProjectError.self) { try make(linearVelocity: [0, .nan, 0]) }
        #expect(throws: AdaWebPlayerProjectError.self) { try make(angularVelocity: [0, 0, .infinity]) }
    }

    private func make(shapes: [AdaWebPlayerPhysicsBody3D.Shape]) throws -> AdaWebPlayerPhysicsBody3D {
        try AdaWebPlayerPhysicsBody3D(
            mode: "dynamic",
            gravityScale: 1,
            linearVelocity: [0, 0, 0],
            angularVelocity: [0, 0, 0],
            friction: 0.6,
            restitution: 0,
            density: 1,
            mass: 1,
            shapes: shapes
        )
    }

    @Test("Studio's default box and a sphere are accepted")
    func validShapes() throws {
        _ = try make(shapes: [.box(halfExtents: [0.5, 0.5, 0.5]), .sphere(radius: 1), .other])
    }

    @Test("A body without shapes is rejected")
    func noShapes() {
        #expect(throws: AdaWebPlayerProjectError.self) { try make(shapes: []) }
    }

    @Test("Zero, negative or non-finite box extents are rejected", arguments: [
        [0.0, 0.5, 0.5], [0.5, -1.0, 0.5], [0.5, 0.5, .nan], [.infinity, 0.5, 0.5], [0.5, 0.5], [0.5, 0.5, 0.5, 0.5]
    ])
    func invalidBox(extents: [Double]) {
        #expect(throws: AdaWebPlayerProjectError.self) { try make(shapes: [.box(halfExtents: extents)]) }
    }

    @Test("Zero, negative or non-finite sphere radii are rejected", arguments: [0.0, -0.5, .nan, .infinity])
    func invalidSphere(radius: Double) {
        #expect(throws: AdaWebPlayerProjectError.self) { try make(shapes: [.sphere(radius: radius)]) }
    }

    @Test("One bad shape among valid ones is rejected")
    func oneBadShape() {
        #expect(throws: AdaWebPlayerProjectError.self) {
            try make(shapes: [.box(halfExtents: [1, 1, 1]), .sphere(radius: 0)])
        }
    }
}
