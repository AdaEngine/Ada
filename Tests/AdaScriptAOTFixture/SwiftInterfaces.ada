@implements("fixture.score", id: "fixture.native-score")
class NativeScore {
    func points(combo: Int) -> Int {
        return combo * 100;
    }
}

@implements("math.noise-2d", id: "fixture.native-ramp")
class NativeRamp {
    func sample(point: Vector2, frequency: Float) -> Float {
        return point[0] * frequency;
    }
}

@implements("math.noise-2d", id: "fixture.native-failure")
class NativeFailure {
    func sample(point: Vector2, frequency: Float) -> Float {
        if (frequency >= 0.2) {
            return point.missing;
        }
        return point[0] * frequency;
    }
}

@scriptable(id: "fixture.native-actions")
class NativeActions {
    @export var activations = 0;
    @export var value = "started";

    @uiAction
    func activate() {
        activations += 1;
    }

    @uiAction
    func edit(payload) {
        value = payload.inserted;
    }
}
