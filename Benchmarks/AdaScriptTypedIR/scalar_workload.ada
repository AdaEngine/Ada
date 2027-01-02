func damage(attack: Int, armor: Int) -> Int {
    return attack - armor;
}

func adjusted(base: Int, multiplier: Int, shield: Int) -> Int {
    return (base * multiplier + 7) - (shield + base);
}

func advance(position: Float, speed: Float, ticks: Int) -> Float {
    var distance = speed * ticks;
    var next: Float = position + distance;
    return next;
}

func canHit(ready: Bool, attack: Int, armor: Int) -> Bool {
    var damage = attack - armor;
    var enough = damage > 0;
    return ready && enough;
}

@frame class FrameDamage {
    var amount = 0;
}
@system(id: "lifetime.game", scheduler: "update")
@access(write: [LifetimeActor])
class DamageSystem {
    @query(LifetimeActor) var actors;
    func update(context) {
        for (var row in actors) {
            var actor = row.lifetimeActor;
            var phase = actor.visits % 4;
            var ticks = phase;
            if (phase == 3) { ticks = 8; }
            var value = 0;
            value = actor.key;
            var tick = 0;
            while (tick < ticks) {
                value = value + 1;
                tick = tick + 1;
            }
            @frame var pair = [value, 1];
            var hit = FrameDamage();
            hit.amount = damage(pair[0], 0 - pair[1]);
            var moved = advance(0.5, 1.0, value);
            if (canHit(moved > value, hit.amount, value)) {
                value = hit.amount;
            }
            actor.score = actor.score + value;
            actor.visits = actor.visits + 1;
        }
    }
}
