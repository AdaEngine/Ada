@contracts

@frame
class DamageBuffer {
    var values = [0, 0];
}

func total(data: @borrow DamageBuffer) -> Int {
    return data.values[0] + data.values[1];
}

func twice(read: @noescape () -> Int) -> Int {
    return read() + read();
}

func adjusted(data: @borrow DamageBuffer, scale: @noescape (Int) -> Int) -> Int {
    return scale(total(data));
}

func score() -> Int {
    var hits = DamageBuffer();
    hits.values[0] = 2;
    hits.values[1] = 3;
    return twice(func() { return total(hits); });
}

@frame var tickDamage = [0];

@scene
class LevelScore {
    var points = 0;
}

@scene var level = LevelScore();

@system(scheduler: "fixedUpdate")
class CountHits {
    func update(context) {
        @frame var pair = [2, 3];
        tickDamage[0] = tickDamage[0] + pair[0] + pair[1];
    }
}

@system(scheduler: "postUpdate")
class ApplyHits {
    func update(context) {
        level.points = level.points + tickDamage[0];
    }
}

@component(id: "lifetime.report")
struct LifetimeReport {
    @export var damage = 0;
    @export var points = 0;
    @export var calls = 0;
    @export var score = 0;
}

@system(id: "lifetime.observe", scheduler: "postUpdate")
@after(id: "ApplyHits")
@access(write: [LifetimeReport])
class RecordHits {
    @query(LifetimeReport) var reports;
    @scene var calls = [0];
    func update(context) {
        calls[0] = calls[0] + 1;
        for (var row in reports) {
            row.lifetimeReport.damage = tickDamage[0];
            row.lifetimeReport.points = level.points;
            row.lifetimeReport.calls = calls[0];
            row.lifetimeReport.score = score();
        }
    }
}

func readScore(data: @borrow LifetimeReport) -> Int {
    return data.score;
}

@system(id: "lifetime.probe", scheduler: "update")
@access(write: [LifetimeReport])
class LifetimeProbe {
    @query(LifetimeReport) var reports;
    var started = false;
    var completed = 0;

    async func finish() {
        var calls = 0;
        tickDamage[0] = 5;
        var first = twice(func() { calls = calls + 1; return tickDamage[0]; });
        await Tasks.nextFrame();
        self.completed = first + calls + twice(func() { return tickDamage[0]; });
    }

    func update(context) {
        var count = 0;
        for (var outer in reports) {
            var report = outer.lifetimeReport;
            count = count + 1;
            if (count > 5) { break; }
            report.calls = report.calls + 1;
            for (var inner in reports) {
                if (inner.lifetimeReport.score > 0) { break; }
            }
            report.points = readScore(report);
            if (report.damage == 1) {
                context.world.commands.spawn([]);
                @scene var data = [1];
                report.points = report.points + data[0];
            }
            if (report.damage == 2) {
                context.world.commands.spawn([]);
                @frame var empty = [];
                empty.pop();
            }
            if (report.damage == 3) {
                @frame var progress = [0];
                context.world.commands.spawn([]);
                while (progress[0] < 10000) {
                    progress[0] = progress[0] + 1;
                }
                report.points = progress[0];
            }
            if (report.damage == 4 && !started) {
                started = true;
                Tasks.start(self.finish());
            }
            if (report.damage == 4 || report.damage == 5) { report.points = completed; }
        }
    }
}

@scriptable(id: "lifetime.tracker", version: 1)
class LifetimeTracker {
    @export var score = 0;
    @scene var visits = [0];

    func ready(context) {
        visits[0] = visits[0] + 1;
        score = visits[0];
    }

    func update(context) {
        if (score == -1) {
            @frame var empty = [];
            empty.pop();
        }
        visits[0] = visits[0] + 1;
        score = visits[0];
    }

    func destroy(context) {
        score = 100 + visits[0];
    }
}
