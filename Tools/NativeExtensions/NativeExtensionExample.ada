import { ScoreTools as Score } from "@example.score-tools/api.ada";
import { DialogueTools as Dialogue } from "@example.dialogue-tools/api.ada";

@system(id: "example.native-extension-demo", scheduler: "startup")
class NativeExtensionExample {
    func update(context) {
        System.print("SCORE=" + Score.value(5));
        System.print("DIALOGUE=" + Dialogue.value("Ada"));
    }
}
