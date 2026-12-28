import { SteamAchievements as Steamworks } from "@adaengine.steamworks/api.ada";

@system(id: "steamworks.first-crystals", scheduler: "update")
class SteamworksFirstCrystals {
    @res var input: Input;
    var crystals = 0;
    var requested = false;
    var lastStatus = "";

    func update(context) {
        if (crystals < 3 && input.isActionJustPressed("SteamworksCollect")) {
            crystals += 1;
            print("Crystals ", crystals, " / 3");
        }
        if (crystals == 3 && !requested) {
            requested = true;
            print("Crystal goal complete");
            Steamworks.unlockAchievement("FIRST_CRYSTALS");
        }
        if (requested) {
            var status = Steamworks.achievementStatus("FIRST_CRYSTALS");
            if (status != lastStatus) {
                lastStatus = status;
                print("Steam achievement ", status);
            }
        }
    }
}
