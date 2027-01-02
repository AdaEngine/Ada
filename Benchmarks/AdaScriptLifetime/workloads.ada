// Each entry returns the sum of its 100,000 terms.
func scalar() -> Int {
    var i = 0;
    var sum = 0;
    while (i < 100000) {
        var x = i;
        var y = 1;
        sum = sum + x + y;
        i = i + 1;
    }
    if (i != 100000) { return -1; }
    return sum;
}

func fresh() -> Int {
    var i = 0;
    var sum = 0;
    while (i < 100000) {
        /*frame*/var pair = [i, 1];
        sum = sum + pair[0] + pair[1];
        i = i + 1;
    }
    if (i != 100000) { return -1; }
    return sum;
}

func reuse() -> Int {
    var pair = [0, 1];
    var i = 0;
    var sum = 0;
    while (i < 100000) {
        pair[0] = i;
        sum = sum + pair[0] + pair[1];
        i = i + 1;
    }
    if (i != 100000) { return -1; }
    return sum;
}

class InputPair {
    var left = 0;
    var right = 1;
}

func readPair(data: /*borrow*/InputPair) -> Int {
    return data.left + data.right;
}

func helper() -> Int {
    var pair = InputPair();
    var i = 0;
    var sum = 0;
    while (i < 100000) {
        pair.left = i;
        sum = sum + readPair(pair);
        i = i + 1;
    }
    if (i != 100000) { return -1; }
    return sum;
}

/*frame*/class Hit {
    var amount = 0;
}

func objects() -> Int {
    var i = 0;
    var sum = 0;
    while (i < 100000) {
        var hit = Hit();
        hit.amount = i;
        sum = sum + hit.amount + 1;
        i = i + 1;
    }
    if (i != 100000) { return -1; }
    return sum;
}

func incremented(n: Int) -> Int {
    return n + 1;
}

func direct() -> Int {
    var i = 0;
    var sum = 0;
    while (i < 10000) {
        sum = sum + incremented(i) + incremented(i);
        i = i + 1;
    }
    if (i != 10000) { return -1; }
    return sum;
}
