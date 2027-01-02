// The builder selects whole sections before either frontend sees this file.
//% frame chunks combined
/*frame*/class FrameDamage {
    var amount = 0;
}
//% read combined
func baseDamage(actor: /*borrow*/LifetimeActor) -> Int {
    return actor.key;
}
//% combined-callback
func applyTwice(read/*callback*/) -> Int {
    return read() + read();
}
//% all
@system(id: "lifetime.game", scheduler: "update")
@access(write: [LifetimeActor])
class DamageSystem {
    @query(LifetimeActor) var actors;
//% reuse
    var buffer = [0, 0];
//% scene combined
    /*scene*/var cache = [0, 0, 0, 0];
//% all
    func update(context) {
//% scene combined
        // Explicit retirement on the legacy module. A committed install sends a positive signal.
        /*legacy*/if (context.deltaTime > 0.5) { cache = [0, 0, 0, 0]; }
        cache[0] = cache[0] + 1;
//% all
        for (var row in actors) {
            var actor = row.lifetimeActor;
            var phase = actor.visits % 4;
            var ticks = phase;
            if (phase == 3) { ticks = 8; }
            var value = 0;
//% read combined
            value = baseDamage(actor);
//% legacy reuse frame chunks scene
            value = actor.key;
//% all
            var tick = 0;
            while (tick < ticks) {
                value = value + 1;
                tick = tick + 1;
            }
//% reuse
            buffer[0] = value;
            buffer[1] = 1;
            value = buffer[0] + buffer[1];
//% frame chunks combined
            /*frame*/var pair = [value, 1];
            var hit = FrameDamage();
            hit.amount = pair[0] + pair[1];
            value = hit.amount;
//% scene combined
            value = value + cache[0];
//% combined-callback
            var capturedValue = value;
            value = applyTwice(func() { return capturedValue; });
//% combined-direct
            value = value + value;
//% all
            actor.score = actor.score + value;
            actor.visits = actor.visits + 1;
        }
    }
}
