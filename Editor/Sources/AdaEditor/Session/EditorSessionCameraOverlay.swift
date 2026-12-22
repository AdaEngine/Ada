//
//  EditorSessionCameraOverlay.swift
//  AdaEditor
//
//  Other participants' cameras in the Studio viewport: a small shaded camera
//  and a view cone of triangles that fades out, as in the Web editor.
//

@_spi(AdaEngine) import AdaEngine
#if os(Android)
import Android
#endif
import Foundation
import Math

/// Conversion between the viewport's editor camera and a session camera.
@MainActor
enum EditorSessionViewportCamera {
    static func current(_ model: EditorSceneViewportModel) -> EditorSessionCamera {
        if model.displayMode == .twoD {
            return EditorSessionCamera(
                position: [model.twoDCenter.x, model.twoDCenter.y, EditorSceneViewportModel.twoDCameraDepth],
                rotation: [0, 0, 0, 1],
                zoom: model.twoDZoom
            )
        }
        let transform = Transform(matrix: Transform3D(columns: [
            Vector4(model.right3D, 0),
            Vector4(model.up3D, 0),
            Vector4(model.front3D, 0),
            Vector4(model.threeDPosition, 1)
        ]))
        let rotation = transform.rotation
        let position = model.threeDPosition
        return EditorSessionCamera(
            position: [position.x, position.y, position.z],
            rotation: [rotation.x, rotation.y, rotation.z, rotation.w]
        )
    }

    /// Moves the viewport camera the given fraction of the way to `target`.
    static func approach(_ target: EditorSessionCamera, amount: Float, in model: EditorSceneViewportModel) {
        let position = Vector3(target.position[0], target.position[1], target.position[2])
        if let zoom = target.zoom {
            guard model.displayMode == .twoD else {
                return
            }
            model.twoDCenter += (Vector2(position.x, position.y) - model.twoDCenter) * amount
            model.twoDZoom += (zoom - model.twoDZoom) * amount
        } else {
            guard model.displayMode == .threeD else {
                return
            }
            let aim = rotate(Vector3(0, 0, 1), by: target.rotation)
            let blend = model.front3D + (aim - model.front3D) * amount
            let forward = blend.length > 0.0001 ? blend.normalized : aim
            model.threeDPosition += (position - model.threeDPosition) * amount
            model.threeDYaw = Math.atan2(forward.x, forward.z)
            let pitchInput = max(-1, min(1, forward.y))
            #if os(Android)
            model.threeDPitch = Android.asinf(pitchInput)
            #else
            model.threeDPitch = asin(pitchInput)
            #endif
        }
        model.applyCamera()
    }

    static func rotate(_ vector: Vector3, by rotation: [Float]) -> Vector3 {
        guard let unit = unitRotation(rotation) else {
            return vector
        }
        let axis = Vector3(unit[0], unit[1], unit[2])
        let twice = axis.cross(vector) * 2
        return vector + twice * unit[3] + axis.cross(twice)
    }

    static func smooth(from current: EditorSessionCamera, to target: EditorSessionCamera, deltaTime: Float) -> EditorSessionCamera {
        guard current != target, (current.zoom == nil) == (target.zoom == nil),
              let start = unitRotation(current.rotation), let end = unitRotation(target.rotation) else { return target }
        let exponent: Float = -18 * max(0, deltaTime)
        #if os(Android)
        let amount: Float = 1 - Android.expf(exponent)
        #else
        let amount: Float = 1 - exp(exponent)
        #endif
        let direction: Float = zip(start, end).reduce(0) { $0 + $1.0 * $1.1 } < 0 ? -1 : 1
        let position = zip(current.position, target.position).map { interpolate($0.0, $0.1, amount) }
        let rotation = zip(start, end).map { interpolate($0.0, direction * $0.1, amount) }
        let zoom = target.zoom.map { interpolate(current.zoom ?? $0, $0, amount) }
        let stopped = position == target.position && rotation == end.map { direction * $0 } && zoom == target.zoom
        return stopped ? target : EditorSessionCamera(position: position, rotation: rotation, zoom: zoom)
    }

    private static func interpolate(_ start: Float, _ end: Float, _ amount: Float) -> Float {
        let next = start + (end - start) * amount
        return abs(next - end) < 0.0001 || next == start && amount > 0 ? end : next
    }

    private static func unitRotation(_ rotation: [Float]) -> [Float]? {
        guard rotation.count == 4, let largest = rotation.map({ abs($0) }).max(), largest > 0 else {
            return nil
        }
        let scaled = rotation.map { $0 / largest }
        let length = scaled.reduce(Float.zero) { $0 + $1 * $1 }.squareRoot()
        return scaled.map { $0 / length }
    }
}

@MainActor
enum EditorSessionCameraOverlay {
    private static let depth: Float = 2.4
    private static let halfWidth: Float = 1.5
    private static let halfHeight: Float = 0.9
    private static let bands = 8

    static func draw(
        _ participants: [EditorSessionParticipant],
        cameras: [UUID: EditorSessionCamera],
        scene: String,
        in context: inout UIGraphicsContext,
        model: EditorSceneViewportModel,
        size: Size
    ) {
        let state = model.cameraState(for: size)
        let viewProjection = state.projection.makeClipView() * state.transform.matrix.inverse
        let eye = model.threeDPosition
        let project = { (point: Vector3) in model.project(point, viewProjection: viewProjection, size: size) }

        let visible = participants
            .compactMap { participant -> (EditorSessionParticipant, EditorSessionCamera)? in
                guard let presence = participant.presence, presence.scene == scene else {
                    return nil
                }
                return (participant, cameras[participant.id] ?? presence.camera)
            }
            // Nearer participants are painted over farther ones.
            .sorted { distance($0.1, eye) > distance($1.1, eye) }

        for (participant, camera) in visible {
            let color = color(participant.color)
            let position = Vector3(camera.position[0], camera.position[1], camera.position[2])
            let name = participant.presence?.playing == true ? participant.name + " · " + L10n.tr("Playing") : participant.name
            if let id = participant.presence?.selected,
               let entity = model.runtimeEntity(for: id),
               let matrix = EditorPicking.worldMatrix(for: entity, requiringVisible: true) {
                drawSelection(entity.components[BoundingComponent.self], matrix: matrix, color: color, project: project, in: &context)
            }
            if model.displayMode == .twoD {
                guard let zoom = camera.zoom else {
                    let forward = EditorSessionViewportCamera.rotate(Vector3(0, 0, 1), by: camera.rotation)
                    drawDirection(from: position, forward: forward, color: color, project: project, in: &context)
                    tag(name, color: color, at: project(Vector3(position.x, position.y, 0)), in: &context)
                    continue
                }
                let width = size.width / zoom / 2
                let height = size.height / zoom / 2
                let corner = { (x: Float, y: Float) in project(Vector3(position.x + x * width, position.y + y * height, 0)) }
                fill([corner(-1, 1), corner(1, 1), corner(1, -1), corner(-1, -1)], color.opacity(0.1), in: &context)
                tag(name, color: color, at: corner(0, 1), in: &context)
                continue
            }
            // Following someone puts our camera inside theirs.
            guard distance(camera, eye) >= 0.25 else {
                continue
            }
            if camera.zoom != nil {
                if let start = project(position), let end = project(position + Vector3(0, 0, 2)) {
                    context.drawLine(start: start, end: end, lineWidth: 2, color: color)
                }
                tag(name, color: color, at: project(position), in: &context)
                continue
            }
            let local = { (x: Float, y: Float, z: Float) in
                position + EditorSessionViewportCamera.rotate(Vector3(x, y, z), by: camera.rotation)
            }
            drawCone(
                tip: position,
                corners: [
                    local(-halfWidth, halfHeight, depth), local(halfWidth, halfHeight, depth),
                    local(halfWidth, -halfHeight, depth), local(-halfWidth, -halfHeight, depth)
                ],
                color: color,
                project: project,
                in: &context
            )
            drawBody(local: local, eye: eye, color: color, project: project, in: &context)
            tag(name, color: color, at: project(local(0, 0, -0.33) + Vector3(0, 0.38, 0)), in: &context)
        }
    }

    private static func drawSelection(
        _ component: BoundingComponent?,
        matrix: Transform3D,
        color: Color,
        project: (Vector3) -> Vector2?,
        in context: inout UIGraphicsContext
    ) {
        let bounds: AABB
        if case let .aabb(value)? = component?.bounds {
            bounds = value
        } else {
            bounds = AABB(center: .zero, halfExtents: Vector3(0.35))
        }
        let points = (0..<8).compactMap { corner in
            let point = Vector3(
                corner & 1 == 0 ? bounds.min.x : bounds.max.x,
                corner & 2 == 0 ? bounds.min.y : bounds.max.y,
                corner & 4 == 0 ? bounds.min.z : bounds.max.z
            )
            return project((matrix * Vector4(point, 1)).xyz)
        }
        guard let left = points.map(\.x).min(), let right = points.map(\.x).max(),
              let bottom = points.map(\.y).min(), let top = points.map(\.y).max() else {
            return
        }
        let corners = [
            Vector2(left - 3, bottom - 3), Vector2(right + 3, bottom - 3),
            Vector2(right + 3, top + 3), Vector2(left - 3, top + 3)
        ]
        for index in corners.indices {
            let start = corners[index]
            let delta = corners[(index + 1) % corners.count] - start
            let distance = sqrt(delta.squaredLength)
            guard distance.isFinite, distance > 0 else { continue }
            let segments = max(1, Int(min(distance / 9, 96)))
            for segment in 0..<segments {
                let a = Float(segment) / Float(segments)
                let b = (Float(segment) + 0.6) / Float(segments)
                context.drawLine(start: start + delta * a, end: start + delta * b, lineWidth: 1.5, color: color)
            }
        }
    }

    private static func drawDirection(
        from position: Vector3,
        forward: Vector3,
        color: Color,
        project: (Vector3) -> Vector2?,
        in context: inout UIGraphicsContext
    ) {
        let plane = Vector3(position.x, position.y, 0)
        let axis = Vector3(forward.x, forward.y, 0)
        let perpendicular = Vector3(-axis.y, axis.x, 0) * 0.25
        fill([project(plane - perpendicular), project(plane + perpendicular), project(plane + axis * 2)], color, in: &context)
    }

    /// The fade is built from bands: the canvas has no gradient for a triangle.
    private static func drawCone(
        tip: Vector3,
        corners: [Vector3],
        color: Color,
        project: (Vector3) -> Vector2?,
        in context: inout UIGraphicsContext
    ) {
        for face in 0..<4 {
            let first = corners[face]
            let second = corners[(face + 1) % 4]
            for band in 0..<bands {
                let start = Float(band) / Float(bands)
                let end = Float(band + 1) / Float(bands)
                let along = { (corner: Vector3, amount: Float) in tip + (corner - tip) * amount }
                fill(
                    [
                        project(along(first, start)), project(along(second, start)),
                        project(along(second, end)), project(along(first, end))
                    ],
                    color.opacity(fade((start + end) / 2)),
                    in: &context
                )
            }
        }
    }

    private static func fade(_ distance: Float) -> Float {
        distance < 0.45 ? 0.42 - distance / 0.45 * 0.24 : 0.18 * max(0, 1 - (distance - 0.45) / 0.55)
    }

    private static func drawBody(
        local: (Float, Float, Float) -> Vector3,
        eye: Vector3,
        color: Color,
        project: (Vector3) -> Vector2?,
        in context: inout UIGraphicsContext
    ) {
        func rect(_ x: Float, _ y: Float, _ z: Float) -> [Vector3] {
            [local(-x, y, z), local(x, y, z), local(x, -y, z), local(-x, -y, z)]
        }
        let light = Vector3(0.4, 0.85, -0.35).normalized
        var faces: [(points: [Vector3], distance: Float, brightness: Float)] = []
        let solids = [
            (rect(0.19, 0.13, -0.5), rect(0.19, 0.13, -0.16)),
            (rect(0.07, 0.07, -0.16), rect(0.13, 0.11, 0))
        ]
        for (back, front) in solids {
            var sides = [back, front]
            sides += (0..<4).map { [back[($0 + 1) % 4], back[$0], front[$0], front[($0 + 1) % 4]] }
            let center = average(back + front)
            for points in sides {
                let middle = average(points)
                var normal = (points[1] - points[0]).cross(points[2] - points[0]).normalized
                if normal.dot(middle - center) < 0 {
                    normal = normal * -1
                }
                let view = eye - middle
                if normal.dot(view) > 0 {
                    faces.append((points, view.length, 0.5 + 0.5 * max(0, normal.dot(light))))
                }
            }
        }
        // The marker on top tells which way is up.
        let marker = [local(-0.1, 0.17, -0.33), local(0.1, 0.17, -0.33), local(0, 0.31, -0.33)]
        faces.append((marker, (eye - average(marker)).length, 1))
        for face in faces.sorted(by: { $0.distance > $1.distance }) {
            let shaded = Color(red: color.red * face.brightness, green: color.green * face.brightness, blue: color.blue * face.brightness)
            fill(face.points.map(project), shaded, in: &context)
        }
    }

    private static func tag(_ name: String, color: Color, at point: Vector2?, in context: inout UIGraphicsContext) {
        guard let point else {
            return
        }
        let width = Float(name.count) * 7 + 20
        let frame = Rect(x: point.x - width / 2, y: point.y - 28, width: width, height: 20)
        var pill = Path()
        pill.addRoundedRect(frame, cornerRadius: 10)
        context.fill(pill, with: color)
        var attributes = TextAttributeContainer()
        attributes.font = .system(size: 12)
        attributes.foregroundColor = Color.fromHex(0x101112)
        context.drawText(
            AttributedText(name, attributes: attributes),
            in: Rect(x: frame.origin.x + 10, y: frame.origin.y + 2, width: width - 12, height: 16)
        )
    }

    private static func fill(_ points: [Vector2?], _ color: Color, in context: inout UIGraphicsContext) {
        let screen = points.compactMap { $0 }
        guard screen.count == points.count, let first = screen.first else {
            return
        }
        var path = Path()
        path.move(to: first)
        for point in screen.dropFirst() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        context.fill(path, with: color)
    }

    private static func average(_ points: [Vector3]) -> Vector3 {
        points.reduce(Vector3.zero, +) * (1 / Float(points.count))
    }

    private static func distance(_ camera: EditorSessionCamera, _ eye: Vector3) -> Float {
        (Vector3(camera.position[0], camera.position[1], camera.position[2]) - eye).length
    }

    static func color(_ hex: String) -> Color {
        Color.fromHex(Int(hex.dropFirst(), radix: 16) ?? 0x8B80F9)
    }
}
