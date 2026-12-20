func damage(health: Int, amount: Int) -> Int {
    if (health <= 0) {
        return 0;
    }
    if (amount <= 0) {
        return health;
    }
    if (amount >= health) {
        return 0;
    }
    return health - amount;
}

func main() -> Int {
    if (damage(5, 2) != 3) {
        return 1;
    }
    if (damage(5, 7) != 0) {
        return 2;
    }
    if (damage(5, -1) != 5) {
        return 3;
    }
    if (damage(0, 1) != 0) {
        return 4;
    }
    return 0;
}
