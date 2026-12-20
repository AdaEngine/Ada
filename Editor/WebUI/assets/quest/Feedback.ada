@component(id: "quest.display")
struct QuestDisplay {
    @export var goal = "";
    @export var progress = "";
    @export var fill = 0.0;
    @export var finished = false;
    @export var pulse = false;
    @export var unlocked = false;
    @export var won = false;
}

@scriptable(id: "quest.hud")
class QuestHud {
    @component(required: true) var state: QuestDisplay;
    @export var goal = "";
    @export var progress = "";
    @export var fill = 0.0;
    @export var finished = false;
    @export var pulse = false;
    @export var unlocked = false;
    @export var won = false;

    func update(context) {
        goal = state.goal;
        progress = state.progress;
        fill = state.fill;
        finished = state.finished;
        pulse = state.pulse;
        unlocked = state.unlocked;
        won = state.won;
    }
}

@component(id: "quest.effect")
struct QuestEffect {
    @export var index = 0.0;
}

@component(id: "quest.cue")
struct QuestCue {
    @export var index = 0.0;
}
