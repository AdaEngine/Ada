// Use the achievement API name configured for your own Steam App ID.
func awardFirstCrystals() {
    return Steamworks.unlockAchievement("FIRST_CRYSTALS");
}

func firstCrystalsStatus() {
    return Steamworks.achievementStatus("FIRST_CRYSTALS");
}

@system(id: "steamworks.crystal-example", scheduler: "update")
class SteamworksCrystalExample {
    @res var input: Input;
    var crystals = 0;
    var reportedStatus = "idle";

    func update(context) {
        if (crystals < 3) {
            if (!input.isActionJustPressed("SteamworksCollect")) { return; }
            crystals += 1;
            print("Crystals ", crystals, " / 3");
            if (crystals < 3) { return; }
            print("Crystal goal complete");
            awardFirstCrystals();
        }

        var status = firstCrystalsStatus();
        if (status != reportedStatus) {
            reportedStatus = status;
            print("Steam achievement ", status);
        }
    }
}
