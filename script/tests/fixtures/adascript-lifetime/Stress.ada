@contracts
@frame class Hit {
    var values = [2, 3];
    var next = null;
}
@scene var score = [0];
@frame var current = Hit();

func sum(hit: @borrow Hit) -> Int {
    return hit.values[0] + hit.values[1];
}

func repeatRead(read: @noescape () -> Int) -> Int {
    return read() + read();
}

func main() -> Int {
    var first = current;
    var second = Hit();
    first.next = second;
    second.next = first;
    var values = first.values;
    values.push(6);
    var amount = values.pop();
    var points = repeatRead(func() { return sum(first); });
    score[0] = score[0] + points + amount;
    return score[0];
}

func partial() -> Int {
    return current.values[0];
}

func failed() -> Int {
    @frame var empty = [];
    empty.pop();
    return 0;
}
