func twice(read/*callback*/) -> Int {
    return read() + read();
}

func skip(read/*callback*/) -> Int {
    return 0;
}

func captured() -> Int {
    var i = 0;
    var sum = 0;
    var calls = 0;
    while (i < 10000) {
        sum = sum + twice(func() { calls = calls + 1; return i + 1; });
        i = i + 1;
    }
    if (calls != 20000) { return -1; }
    return sum;
}

func skipped() -> Int {
    var i = 0;
    var calls = 0;
    while (i < 10000) {
        skip(func() { calls = calls + 1; return i + 1; });
        i = i + 1;
    }
    if (calls != 0) { return -1; }
    return i;
}
