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

func stepValue(value: Int, boosted: Bool) -> Int {
    if (boosted) { return value + 2; }
    else { return value + 1; }
}

func advanceTicks(start: Int, ticks: Int) -> Int {
    var value = start;
    var i = 0;
    while (i < ticks) {
        value = stepValue(value, i == 0);
        i = i + 1;
    }
    return value;
}

func sumUntil(start: Int, endValue: Int, stop: Int) -> Int {
    var total = 0;
    for (var i in start...endValue) {
        if (i == stop) { break; }
        if (i == 0) { continue; }
        total = total + i;
    }
    return total;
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
            value = advanceTicks(value, ticks);
            if (ticks > 0) { value = value - 1; }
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
