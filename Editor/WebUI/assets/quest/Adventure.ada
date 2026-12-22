import { QuestDisplay, QuestEffect, QuestCue } from "./Feedback.ada";

@component(id: "playground.player")
struct PlaygroundPlayer {
    @export var speed = 3.65;
    @export var runSpeed = 5.7;
}

@component(id: "playground.camera")
struct PlaygroundCamera {
    @export var distance = 4.8;
}

@component(id: "playground.avatar")
struct PlaygroundAvatar {
    @export var useController = true;
}

@component(id: "quest.item")
struct QuestItem {
    @export var order = 0.0;
    @export var initialized = false;
    @export var initialY = 0.0;
    @export var taken = false;
}

@component(id: "quest.surface")
struct QuestSurface {
    @export var order = 0.0;
}

@component(id: "quest.enemy")
struct QuestEnemy {
    @export var active = true;
}

@component(id: "quest.gate")
struct QuestGate {
    @export var active = true;
}

@component(id: "quest.exit")
struct QuestExit {
    @export var active = true;
}

@system(id: "quest.adventure")
class Adventure {
    @res var input: Input;
    @query(PlaygroundPlayer, Transform) var players;
    @query(PlaygroundCamera, Transform) var cameras;
    @query(PlaygroundAvatar, ModelAnimationPlayback3DComponent, Transform) var models;
    @query(QuestItem, Transform) var items;
    @query(QuestSurface, Transform) var platforms;
    @query(QuestEnemy, Transform) var enemies;
    @query(QuestGate, ModelAnimationPlayback3DComponent) var gates;
    @query(QuestExit, Transform) var exits;
    @query(QuestEffect, Transform) var effects;
    @query(QuestCue, AudioSource, Transform) var sounds;
    @query(QuestDisplay) var displays;

    var start = null;
    var respawn = null;
    var grounded = true;
    var velocity = 0.0;
    var stride = 0.0;
    var contact = 1.0;
    var yaw = 0.0;
    var pitch = 0.29;
    var facing = 0.0;
    var activeClip = "";
    var elapsed = 0.0;
    var score = 0;
    var phase = 0;
    var phaseTime = 0.0;
    var eventAge = 1.0;
    var origin = [0.0, 0.0, 0.0];
    var destination = null;
    var enemyStart = null;
    var cue = 0;
    var saved = false;
    var moved = false;
    var cameraY = 0.0;
    var pulsing = false;

    func burst(point, sound) {
        cue = sound;
        pulsing = sound == 3;
        eventAge = 0.0;
        origin = [point[0], point[1], point[2]];
    }

    func update(context) {
        var dt = Math.clamp(context.deltaTime, 0.0, 0.05);
        var retry = input.isActionJustPressed("Restart");
        var sprint = input.isActionPressed("Sprint");
        var park = QuestSettings.mode == "parkour";
        var chase = QuestSettings.mode == "escape";
        var danger = false;
        cue = 0;
        elapsed += dt;
        eventAge += dt;
        if (phase != 0) phaseTime += dt;
        if (retry) {
            score = 0;
            phase = 0;
            saved = false;
            moved = false;
            elapsed = 0.0;
            phaseTime = 0.0;
            yaw = 0.0;
            pitch = 0.29;
            facing = 0.0;
            eventAge = 1.0;
            respawn = start;
            print("quest:restart");
        }
        if (input.isActionPressed("Orbit") && !input.isActionJustPressed("Orbit")) {
            yaw += input.mouseDeltaX * 0.006;
            pitch = Math.clamp(pitch - input.mouseDeltaY * 0.006, 0.10, 0.95);
        }
        var pace = 0.0;
        var blocked = false;
        contact += dt;
        var target = null;
        for (var player in players) {
            var p = player.transform.position;
            if (start == null) {
                start = [p[0], p[1], p[2]];
                respawn = start;
                cameraY = p[1];
            }
            if (retry) {
                p = [start[0], start[1], start[2]];
                contact = 1.0;
                stride = 0.0;
                velocity = 0.0;
                grounded = true;
                cameraY = p[1];
            }
            var side = input.getActionStrength("Move Right") - input.getActionStrength("Move Left");
            var forward = input.getActionStrength("Move Forward") - input.getActionStrength("Move Back");
            var length = Math.sqrt(side * side + forward * forward);
            var oldX = p[0];
            var oldZ = p[2];
            if (phase == 0 && length > 0.0 && !retry) {
                var speed = player.playgroundPlayer.speed;
                if (sprint) speed = player.playgroundPlayer.runSpeed;
                stride = Math.min(speed, stride + dt * 30.0);
                var step = stride * dt / Math.max(1.0, length);
                var dx = side * Math.cos(yaw) + forward * Math.sin(yaw);
                var dz = forward * Math.cos(yaw) - side * Math.sin(yaw);
                p[0] += dx * step;
                p[2] += dz * step;
                var delta = Math.atan2(dx, dz) - facing;
                facing += Math.clamp(Math.atan2(Math.sin(delta), Math.cos(delta)), -11.0 * dt, 11.0 * dt);
            } else stride = 0.0;
            player.transform.rotation = [0.0, Math.sin(facing * 0.5), 0.0, Math.cos(facing * 0.5)];
            if (!park) {
                p[0] = Math.clamp(p[0], -5.3, 5.3);
                p[2] = Math.clamp(p[2], -3.0, QuestSettings.limit);
                if (chase && QuestSettings.needsKey && score == 0 && destination != null) {
                    if (p[2] >= destination[2] - 1.25) {
                        p[2] = destination[2] - 1.25;
                        blocked = true;
                    }
                }
            }
            var ax = p[0] - oldX;
            var az = p[2] - oldZ;
            pace = Math.sqrt(ax * ax + az * az) / Math.max(0.0001, dt);
            if (!moved && pace > 0.0) {
                moved = true;
                print("quest:move " + p[2]);
            }
            if (grounded && phase == 0 && input.isActionJustPressed("Jump")) {
                grounded = false;
                velocity = 5.7;
                burst(p, 1);
            }
            var floorY = 0.0;
            var surface = 0;
            var center = null;
            if (park) {
                floorY = -20.0;
                for (var tile in platforms) {
                    var q = tile.transform.position;
                    var size = tile.transform.scale;
                    var top = q[1] + size[1] * 0.5;
                    if (Math.abs(p[0] - q[0]) <= size[0] * 0.5 && Math.abs(p[2] - q[2]) <= size[2] * 0.5
                        && top <= p[1] + 0.03 && top > floorY) {
                        floorY = top;
                        surface = tile.questSurface.order;
                        center = [q[0], top, q[2]];
                    }
                }
            }
            velocity -= 15.0 * dt;
            p[1] += velocity * dt;
            if (p[1] <= floorY && velocity <= 0.0) {
                p[1] = floorY;
                velocity = 0.0;
                if (!grounded) {
                    contact = 0.0;
                    burst(p, 2);
                }
                grounded = true;
                if (park && surface > score) {
                    score = surface;
                    print("quest:land " + score);
                    if (surface == QuestSettings.midpoint) {
                        saved = true;
                        respawn = center;
                        burst(p, 3);
                    }
                }
            } else grounded = false;
            if (p[1] < -2.6) {
                burst(p, 5);
                p = [respawn[0], respawn[1], respawn[2]];
                velocity = 0.0;
                grounded = true;
                cameraY = p[1];
                score = 0;
                if (saved) score = QuestSettings.midpoint;
                print("quest:fall " + score);
            }
            player.transform.position = p;
            target = p;
            break;
        }
        if (target == null) return;

        for (var item in items) {
            var a = item.transform.position;
            if (!item.questItem.initialized) {
                item.questItem.initialY = a[1];
                item.questItem.initialized = true;
            }
            if (retry) item.questItem.taken = false;
            if (!item.questItem.taken) {
                var orbit = elapsed * 1.8 + item.questItem.order;
                a[1] = item.questItem.initialY + 0.18 * Math.sin(orbit);
                item.transform.rotation = [0.0, Math.sin(orbit), 0.0, Math.cos(orbit)];
                var u = a[0] - target[0];
                var v = a[2] - target[2];
                if (phase == 0 && !retry && u * u + v * v < 1.0 && Math.abs(target[1] + 0.9 - a[1]) < 1.45) {
                    score += 1;
                    burst(a, 3);
                    a[1] = -20.0;
                    item.questItem.taken = true;
                    print("quest:collect " + score);
                }
                item.transform.position = a;
            }
        }

        for (var enemy in enemies) {
            var e = enemy.transform.position;
            if (enemyStart == null) enemyStart = [e[0], e[1], e[2]];
            if (retry) {
                e = [enemyStart[0], enemyStart[1], enemyStart[2]];
                enemy.transform.rotation = [0.0, 0.0, 0.0, 1.0];
            }
            var ex = target[0] - e[0];
            var ez = target[2] - e[2];
            var distance = Math.sqrt(ex * ex + ez * ez);
            danger = distance < 3.0;
            if (phase == 0 && elapsed > 0.9) {
                if (distance < 1.05) {
                    phase = 2;
                    burst(target, 5);
                    print("quest:loss");
                } else {
                    var chaseStep = dt * 2.85 / distance;
                    e[0] += ex * chaseStep;
                    e[2] += ez * chaseStep;
                    e[1] = 0.16 * Math.abs(Math.sin(elapsed * 6.0));
                    var turn = Math.atan2(ex, ez) * 0.5;
                    enemy.transform.rotation = [0.0, Math.sin(turn), 0.0, Math.cos(turn)];
                }
            }
            enemy.transform.position = e;
        }

        for (var goal in exits) {
            var g = goal.transform.position;
            if (destination == null) destination = [g[0], g[1], g[2]];
            if (retry) g = [destination[0], destination[1], destination[2]];
            var gx = g[0] - target[0];
            var gz = g[2] - target[2];
            var reached = gx * gx + gz * gz <= 1.56;
            var win = score >= QuestSettings.count;
            if (park) win = win && reached && grounded;
            if (chase) win = reached && (!QuestSettings.needsKey || score > 0);
            if (phase == 0 && win) {
                phase = 1;
                burst(target, 4);
                print("quest:win");
            }
            if (phase == 1 && QuestSettings.world == "ice" && !park && !chase) {
                g[1] = destination[1] + Math.min(20.0, 1.8 * phaseTime * phaseTime);
            } else if (phase == 1 && chase && !QuestSettings.openingGate) {
                g[1] = destination[1] + Math.min(5.5, 3.5 * phaseTime);
            }
            goal.transform.position = g;
        }
        for (var gate in gates) {
            if (retry) {
                gate.modelAnimationPlayback3DComponent.clip = "close";
                gate.modelAnimationPlayback3DComponent.isPlaying = true;
            } else if (phase == 1) {
                gate.modelAnimationPlayback3DComponent.clip = "open";
                gate.modelAnimationPlayback3DComponent.isPlaying = true;
            }
        }
        for (var display in displays) {
            display.questDisplay.fill = 200.0 * score / QuestSettings.count;
            display.questDisplay.finished = phase != 0;
            display.questDisplay.won = phase == 1;
            display.questDisplay.pulse = eventAge < 0.35;
            display.questDisplay.unlocked = score > 0;
            display.questDisplay.goal = QuestSettings.objective;
            display.questDisplay.progress = "" + score + " / " + QuestSettings.count;
            if (saved) display.questDisplay.goal = QuestSettings.safe;
            if (chase) {
                display.questDisplay.fill = 200.0 * Math.clamp(target[2] / QuestSettings.limit, 0.0, 1.0);
                display.questDisplay.progress = QuestSettings.open;
                if (QuestSettings.needsKey && score == 0) {
                    display.questDisplay.goal = QuestSettings.key;
                    display.questDisplay.progress = QuestSettings.locked;
                }
                if (danger) display.questDisplay.progress = QuestSettings.danger;
                if (blocked) display.questDisplay.progress = QuestSettings.locked;
            }
            if (phase != 0) {
                if (phase == 1) display.questDisplay.fill = 200.0;
                display.questDisplay.goal = QuestSettings.won;
                if (phase == 2) display.questDisplay.goal = QuestSettings.lost;
                display.questDisplay.progress = QuestSettings.retry;
            }
        }
        var clip = QuestSettings.idle;
        var rate = 1.0;
        if (!grounded) {
            clip = QuestSettings.jump;
            if (velocity < 0.0) clip = QuestSettings.airborne;
        } else if (contact < 0.13 && QuestSettings.land != "") clip = QuestSettings.land;
        else if (pace > 0.02) {
            // Match foot travel in the bundled rig at its authored playback rate.
            clip = QuestSettings.walk;
            rate = pace / 0.98;
            if (pace > 1.75) {
                clip = QuestSettings.run;
                rate = pace / 5.9;
            }
        }
        for (var model in models) {
            if (!model.playgroundAvatar.useController) continue;
            var compression = 0.0;
            if (grounded && contact < 0.16) compression = Math.sin(contact * 19.635) * 0.06;
            var sizeFactor = QuestSettings.avatarScale;
            model.transform.scale = [sizeFactor, sizeFactor * (1.0 - compression), sizeFactor];
            model.modelAnimationPlayback3DComponent.speed = rate;
            if (clip != activeClip) {
                model.modelAnimationPlayback3DComponent.synchronizePhase =
                    (activeClip == QuestSettings.walk && clip == QuestSettings.run)
                    || (activeClip == QuestSettings.run && clip == QuestSettings.walk);
                model.modelAnimationPlayback3DComponent.clip = clip;
            }
        }
        activeClip = clip;
        cameraY += (target[1] - cameraY) * Math.min(1.0, 8.0 * dt);
        var pullback = 0.0;
        if (phase == 1) pullback = Math.min(1.0, phaseTime * 1.2);
        var viewYaw = yaw + pullback * 0.62;
        var viewPitch = pitch - pullback * 0.13;
        var sy = Math.sin(viewYaw * 0.5);
        var cy = Math.cos(viewYaw * 0.5);
        var sp = Math.sin(viewPitch * 0.5);
        var cp = Math.cos(viewPitch * 0.5);
        var listener = target;
        for (var camera in cameras) {
            var arm = camera.playgroundCamera.distance + pullback * 2.5;
            listener = [target[0] - Math.sin(viewYaw) * Math.cos(viewPitch) * arm,
                cameraY + 1.15 + pullback * 1.1 + Math.sin(viewPitch) * arm,
                target[2] - Math.cos(viewYaw) * Math.cos(viewPitch) * arm];
            camera.transform.position = listener;
            camera.transform.rotation = [cy * sp, sy * cp, -sy * sp, cy * cp];
        }
        for (var sound in sounds) {
            sound.transform.position = listener;
            if (cue > 0 && cue == sound.questCue.index) sound.audioSource.play = true;
            if (cue == 4 && sound.questCue.index == 6) sound.audioSource.play = true;
        }
        for (var spark in effects) {
            var index = spark.questEffect.index;
            var pos = [0.0, -15.0, 0.0];
            if (index == 12) {
                if (phase == 1 && !chase && !park && QuestSettings.world != "ice") pos = [destination[0], destination[1] + 8.6, destination[2]];
            } else if (phase == 1 && phaseTime < 2.4) {
                var arc = index * 0.5236 + phaseTime * 1.65;
                pos = [target[0] + 1.45 * Math.cos(arc), 1.25 + 0.75 * Math.sin(arc * 3.0), target[2] + 1.45 * Math.sin(arc)];
                var sparkle = 0.13 * (1.0 - phaseTime / 2.4);
                if (QuestSettings.world == "ice" && !park && !chase) {
                    var jet = phaseTime * phaseTime * 1.8;
                    pos = [destination[0] + 0.55 * Math.cos(arc), jet - 0.12 * index, destination[2] + 0.55 * Math.sin(arc)];
                    sparkle *= 2.8;
                }
                spark.transform.scale = [sparkle, sparkle, sparkle];
            } else if (eventAge < 0.65) {
                var angle = index * 0.5236 + eventAge * 3.0;
                var r = 0.22 + eventAge * 1.45;
                var y = eventAge * (4.6 - 7.0 * eventAge);
                pos = [origin[0] + r * Math.cos(angle), origin[1] + y, origin[2] + r * Math.sin(angle)];
                if (pulsing) {
                    var t = eventAge / 0.65;
                    pos[0] += (target[0] - pos[0]) * t;
                    pos[1] += (target[1] + 1.25 - pos[1]) * t;
                    pos[2] += (target[2] - pos[2]) * t;
                }
                var dim = 0.17 * (1.0 - eventAge / 0.65);
                spark.transform.scale = [dim, dim, dim];
            }
            spark.transform.position = pos;
        }
    }
}
