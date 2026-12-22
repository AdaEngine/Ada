// The starter floor is centered at the origin. Change its size here and in the scene together.
class ThirdPersonSettings {
    static var groundHalfSize = 26.0;
    static var jumpSpeed = 5.4;
    static var gravity = 15.0;
    static var resetHeight = -5.0;
    static var lookHeight = 1.15;
    static var orbitSensitivity = 0.006;
    static var turnRadiansPerSecond = 10.0;
}

@component(id: "playground.player")
struct PlaygroundPlayer {
    @export var speed = 2.0;
    @export var runSpeed = 4.4;
}

@component(id: "playground.camera")
struct PlaygroundCamera {
    @export var distance = 4.8;
}

@component(id: "playground.avatar")
struct PlaygroundAvatar {
    @export var useController = true;
}

@system(id: "playground.thirdPerson")
class ThirdPerson {
    @res var input: Input;
    @query(PlaygroundPlayer, Transform) var players;
    @query(PlaygroundCamera, Transform) var cameras;
    @query(PlaygroundAvatar, ModelAnimationPlayback3DComponent) var models;

    var spawn = null;
    var grounded = true;
    var verticalSpeed = 0.0;
    var yaw = 0.0;
    var pitch = 0.29;
    var facingYaw = 0.0;
    var activeClip = "";

    func update(context) {
        if (input.isActionPressed("Orbit") && !input.isActionJustPressed("Orbit")) {
            yaw += input.mouseDeltaX * ThirdPersonSettings.orbitSensitivity;
            pitch = Math.clamp(pitch - input.mouseDeltaY * ThirdPersonSettings.orbitSensitivity, 0.10, 0.95);
        }

        var target = null;
        var moving = false;
        var sprinting = input.isActionPressed("Sprint");
        var dt = Math.clamp(context.deltaTime, 0.0, 0.05);
        for (var player in players) {
            var position = player.transform.position;
            if (spawn == null) {
                spawn = [position[0], position[1], position[2]];
                grounded = position[1] <= 0.0;
                var rotation = player.transform.rotation;
                facingYaw = 2.0 * Math.atan2(rotation[1], rotation[3]);
            }

            var side = input.getActionStrength("Move Right") - input.getActionStrength("Move Left");
            var forward = input.getActionStrength("Move Forward") - input.getActionStrength("Move Back");
            var length = Math.sqrt(side * side + forward * forward);
            if (length > 0.0) {
                moving = true;
                var speed = player.playgroundPlayer.speed;
                if (sprinting) speed = player.playgroundPlayer.runSpeed;
                var scale = speed * dt / Math.max(1.0, length);
                var dx = side * Math.cos(yaw) + forward * Math.sin(yaw);
                var dz = forward * Math.cos(yaw) - side * Math.sin(yaw);
                position[0] += dx * scale;
                position[2] += dz * scale;
                var targetYaw = Math.atan2(dx, dz);
                var difference = targetYaw - facingYaw;
                var shortestTurn = Math.atan2(Math.sin(difference), Math.cos(difference));
                var turnLimit = ThirdPersonSettings.turnRadiansPerSecond * dt;
                facingYaw += Math.clamp(shortestTurn, -turnLimit, turnLimit);
                var halfYaw = facingYaw * 0.5;
                player.transform.rotation = [0.0, Math.sin(halfYaw), 0.0, Math.cos(halfYaw)];
            }

            var aboveGround = Math.abs(position[0]) <= ThirdPersonSettings.groundHalfSize
                && Math.abs(position[2]) <= ThirdPersonSettings.groundHalfSize;
            if (grounded && aboveGround && input.isActionJustPressed("Jump")) {
                verticalSpeed = ThirdPersonSettings.jumpSpeed;
                grounded = false;
            }
            if (!aboveGround) grounded = false;
            if (!grounded) {
                verticalSpeed -= ThirdPersonSettings.gravity * dt;
                var nextY = position[1] + verticalSpeed * dt;
                if (aboveGround && position[1] >= 0.0 && nextY <= 0.0 && verticalSpeed <= 0.0) {
                    nextY = 0.0;
                    verticalSpeed = 0.0;
                    grounded = true;
                }
                position[1] = nextY;
            }

            if (position[1] < ThirdPersonSettings.resetHeight) {
                position = [spawn[0], spawn[1], spawn[2]];
                verticalSpeed = 0.0;
                grounded = position[1] <= 0.0;
            }
            player.transform.position = position;
            target = position;
            break;
        }

        if (target == null) return;
        var clip = "Idle_Loop";
        if (!grounded) {
            clip = "Jump_Loop";
        } else if (moving) {
            clip = "Walk_Loop";
            if (sprinting) clip = "Jog_Fwd_Loop";
        }
        if (clip != activeClip) {
            for (var model in models) {
                if (model.playgroundAvatar.useController) {
                    model.modelAnimationPlayback3DComponent.synchronizePhase =
                        (activeClip == "Walk_Loop" && clip == "Jog_Fwd_Loop")
                        || (activeClip == "Jog_Fwd_Loop" && clip == "Walk_Loop");
                    model.modelAnimationPlayback3DComponent.clip = clip;
                    activeClip = clip;
                    break;
                }
            }
        }

        var yawHalfSin = Math.sin(yaw * 0.5);
        var yawHalfCos = Math.cos(yaw * 0.5);
        var pitchHalfSin = Math.sin(pitch * 0.5);
        var pitchHalfCos = Math.cos(pitch * 0.5);
        for (var camera in cameras) {
            var distance = camera.playgroundCamera.distance;
            var horizontal = distance * Math.cos(pitch);
            camera.transform.position = [
                target[0] - horizontal * Math.sin(yaw),
                target[1] + ThirdPersonSettings.lookHeight + distance * Math.sin(pitch),
                target[2] - horizontal * Math.cos(yaw)
            ];
            camera.transform.rotation = [
                yawHalfCos * pitchHalfSin, yawHalfSin * pitchHalfCos,
                -yawHalfSin * pitchHalfSin, yawHalfCos * pitchHalfCos
            ];
            break;
        }
    }
}
