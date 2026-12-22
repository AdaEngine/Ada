import AdaEngine

@main
struct CanvasDemo: App {
    var body: some AppScene {
        DefaultAppWindow(assetBundle: .module)
            .addPlugins(OutlineScene())
            .windowTitle("Canvas shaders")
    }
}

private struct OutlineScene: Plugin {
    @MainActor
    func setup(in app: borrowing AppWorlds) {
        var camera = Camera()
        camera.backgroundColor = Color(0.06, 0.09, 0.16, 1)
        do {
            if CommandLine.arguments.contains("--grayscale") || CommandLine.arguments.contains("--pixelate") {
                let native = CommandLine.arguments.contains("--grayscale")
                let name = native ? "grayscale" : "pixelate"
                let effect = try CameraPostEffect(data: read(name, extension: "cameraeffect"))
                try camera.setPostEffect(effect)
                app.main.spawn(bundle: Camera2D(camera: camera))
                drawChart(in: app.main, effect: effect, native: native)
                return
            }
            app.main.spawn(bundle: Camera2D(camera: camera))
            try draw(in: app.main)
        } catch {
            print("Cannot load canvas example: \(error)")
        }
    }

    @MainActor
    private func draw(in world: World) throws {
        let outline = try load("outline")
        let inside = try ImportedCanvasMaterial(artifact: outline.artifact)
        let tint = try load("tint")
        try outline.setValue([2], for: "width")
        try outline.setValue([1, 0.38, 0.15, 1], for: "color")
        try inside.setValue([1], for: "inside")
        try inside.setValue([0.1, 0.65, 1, 1], for: "color")
        try inside.setValue([2], for: "pattern")

        var pixels = Image(width: 24, height: 24, color: .clear)
        pixels.samplerDescription.magFilter = .nearest
        pixels.samplerDescription.minFilter = .nearest
        for y in 4..<20 {
            for x in 4..<20 where abs(x - 12) + abs(y - 12) <= 10 {
                let eye = (x == 9 || x == 15) && (9...11).contains(y)
                pixels.setPixel(in: [Float(x), Float(y)], color: eye ? .black : .white)
            }
        }
        let texture = Texture2D(image: pixels)
        for (index, material) in [outline, inside, tint].enumerated() {
            var sprite = Sprite(texture: texture, size: Size(width: 144, height: 144))
            try sprite.setCanvasMaterial(material)
            world.spawn {
                sprite
                Transform(position: [Float(index - 1) * 160, 0, 0])
            }
        }
    }

    @MainActor
    private func drawChart(in world: World, effect: CameraPostEffect, native: Bool) {
        var image = Image(width: 256, height: 128, color: .white)
        for y in 0..<128 {
            for x in 0..<256 {
                let blue: Float = (x + y) % 32 < 16 ? 0.9 : 0.25
                image.setPixel(in: [Float(x), Float(y)], color: Color(Float(x) / 255, Float(y) / 127, blue, 1))
            }
        }
        let texture = Texture2D(image: image)
        world.spawn {
            Sprite(texture: texture, size: Size(width: 512, height: 256))
            Transform()
        }
        let key = native ? "amount" : "pixel_size"
        let button = Button(action: {
            let enabled = effect.value(for: key)?.first == (native ? 1 : 4)
            do {
                try effect.setValue([native ? (enabled ? 0 : 1) : (enabled ? 16 : 4)], for: key)
            } catch {
                print("Camera parameter failed: \(error)")
            }
        }, label: {
            Text(native ? "Toggle grayscale" : "Change pixel size")
                .padding(12)
                .background(Color(0.1, 0.5, 0.88, 1))
        })
        world.spawn {
            Transform()
            UIComponent(view: button.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading), behaviour: .overlay)
        }
    }

    private func load(_ name: String) throws -> ImportedCanvasMaterial {
        try ImportedCanvasMaterial(data: read(name, extension: "canvasmaterial"))
    }

    private func read(_ name: String, extension suffix: String) throws -> Data {
        // Use the mounted path directly. Corelibs Bundle resource lookup can truncate names on WASI.
        let root = Bundle.module.resourceURL ?? Bundle.module.bundleURL
        let url = root.appendingPathComponent("GameAssets/\(name).\(suffix)")
        guard let data = FileSystem.current.readFile(at: url) else {
            print("Canvas demo missing material \(name)")
            throw CanvasError.invalidArtifact
        }
        return data
    }
}
