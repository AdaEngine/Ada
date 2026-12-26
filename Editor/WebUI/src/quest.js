import { LocalizedError } from "./localization.js";
import { usesCyrillic } from "./creation.js";
import { resources } from "./knowledge.js";
import { authoringEdit } from "./authoring.js";
import {
  inspectRoles,
  loadPack,
  selectPack,
  storeGuide,
} from "./quest-store.js";

const adventureControls =
  "WASD/arrows move, Shift sprints, Space jumps, pointer orbits, R restarts.";

export function adventureGuide(grouped, brief = "") {
  const language = usesCyrillic(brief) ? "ru" : "en";
  const example = "quest3d/parkour/ice/6/curve/" + language + "+checkpoint";
  const groupedCall = (action, args) =>
    JSON.stringify({ action, arguments: args });
  const read = grouped
    ? "editor_catalog " + groupedCall("read_example", { id: example })
    : "editor_examples_read with id " + example;
  const apply = grouped
    ? "editor_project " +
      groupedCall("apply_example", { id: example, expectedGeneration: 0 })
    : "editor_examples_apply with the same id and expectedGeneration";
  return `Fresh single-player 3D starter. This is the ada-game-builder workflow for third-person collection, parkour and escape games. For a matching build request, the first tool call is read_example. It checks the Ada Asset Store and prepares the complete editable scene, controls, animation, HUD, effects, goal and restart. Skip unrelated searches, planning documents and interviews. Answer questions directly.
1. Call read_example with a quest3d/ ID tailored to the brief. Pick the five slash-separated parts in order.
- collect (gather items and activate the goal), parkour (jump gaps) or escape (pursuer and exit).
- forest (fireflies and beacon), ice (batteries and rocket), lava (stones and flag), roofs (rooftops and helipad), ruins (guardian and gate) or station (drone and pod).
- Count 2–10. Then line, curve or zigzag. Then ru or en in the creator's language. Append +silent for no audio, +key for a locked escape or +checkpoint for a parkour save.
2. If the read fits, call apply_example with the identical ID and expectedGeneration from its generation. Read alone creates nothing.
Example for six icy jumps with checkpoints, adapt every part to the actual request.
${read}
${apply}
3. Check playCheck. Build and Play run automatically. moved means only W movement was observed. Only if repairAvailable is true, make one targeted repair. Otherwise stop editing. Give a brief answer in the creator's language with the goal, controls, verified result and unchecked parts. ${adventureControls} Never claim unseen visuals or unheard audio.
For a different game such as racing or first person, preserve the idea. Use ordinary authoring and relevant workflows. For individual assets only use read_example with an ID like store3d/station/player,key. Replace station with the chosen world and pick relevant roles. Use @res:// without Assets/. Stage gaps only at Assets/ROLE.ext. Reference all chosen and staged files in one ${grouped ? "editor_project/apply" : "editor_project_apply"}. Ordinary imports still need control checks.
${storeGuide()}
Use Russian (ru) for Russian requests and English (en) for English requests, including the game HUD and your reply. Explicit language choices take precedence.`;
}

export function inspectAdventure(turn, id) {
  if (id.startsWith("store3d/")) {
    if (turn.document.contentGeneration !== turn.generation)
      throw new LocalizedError("Project changed");
    const recipe = inspectRoles(id);
    turn.example = { id, recipe };
    return { id, generation: turn.generation, store: selectPack(recipe) };
  }
  const [base, ...flags] = id.split("+");
  const parts = base.split("/");
  const [, mode, world, amount, route, language] = parts;
  if (
    parts.length !== 6 ||
    parts[0] !== "quest3d" ||
    !["collect", "parkour", "escape"].includes(mode) ||
    !["forest", "ice", "lava", "roofs", "ruins", "station"].includes(world) ||
    !/^(?:[2-9]|10)$/.test(amount) ||
    !["line", "curve", "zigzag"].includes(route) ||
    !["en", "ru"].includes(language) ||
    flags.length > 3 ||
    new Set(flags).size !== flags.length ||
    !flags.every(
      (f) =>
        f === "silent" ||
        f === "store" ||
        (f === "key" && mode === "escape") ||
        (f === "checkpoint" && mode === "parkour"),
    )
  )
    throw new LocalizedError("Unknown example ID");
  if (turn.document.contentGeneration !== turn.generation)
    throw new LocalizedError("Project changed");
  const recipe = {
    mode,
    world,
    count: Number(amount),
    route,
    language,
    key: flags.includes("key"),
    checkpoint: flags.includes("checkpoint"),
    silent: flags.includes("silent"),
    storeOnly: flags.includes("store"),
  };
  turn.example = { id, recipe };
  return {
    id,
    recipe,
    store: selectPack(recipe),
    generation: turn.generation,
    controls: adventureControls,
    note: "Apply this ID to the fresh starter once. Verify the resulting game in Play.",
  };
}

export async function applyAdventure(
  studio,
  turn,
  { id, expectedGeneration },
  signal,
) {
  const example = turn.example;
  if (!example || example.id !== id || example.recipe.roles)
    throw new LocalizedError("Unknown example ID");
  const [{ quest }, { composeAdventure }, pack] = await Promise.all([
    resources(),
    import("./quest-scene.js"),
    loadPack(example.recipe, signal),
  ]);
  signal.throwIfAborted();
  if (!quest) throw new LocalizedError("Agent resources unavailable");
  if (
    studio.document !== turn.document ||
    expectedGeneration !== turn.generation ||
    studio.document.contentGeneration !== turn.generation
  )
    throw new LocalizedError("Project changed");
  let store;
  const saved = await authoringEdit(
    studio,
    (snapshot) => {
      store = composeAdventure(snapshot, example.recipe, quest, pack);
    },
    signal,
  );
  turn.applied = saved.generation;
  return { ...saved, store, controls: adventureControls };
}

// The Player retains a bounded log across worlds. A new line can evict an
// identical marker, so compare the overlapping window rather than counts.
function movedSince(before, after) {
  for (let n = Math.min(before.length, after.length); n > 0; n--) {
    if (before.slice(-n).every((line, i) => line === after[i]))
      return after.slice(n).some((line) => line.startsWith("quest:move "));
  }
  // If the entire prior window disappeared, there is no reliable boundary.
  return (
    before.length === 0 && after.some((line) => line.startsWith("quest:move "))
  );
}

export async function checkAdventure(studio, turn, signal) {
  const generation = turn.document.contentGeneration;
  const current = () =>
    studio.document === turn.document &&
    turn.document.contentGeneration === generation;
  const run = async (name, args = {}) => {
    signal.throwIfAborted();
    if (!current()) throw new LocalizedError("Project changed");
    const result = await studio.runTool(name, args, { signal });
    signal.throwIfAborted();
    if (!current()) throw new LocalizedError("Project changed");
    return result;
  };
  const failed = (step, result) => ({
    generation,
    failedAt: step,
    moved: false,
    diagnostics: result.diagnostics ?? [],
  });
  const clean = (result) =>
    result.currentFrame &&
    result.ok !== false &&
    result.valid !== false &&
    !result.diagnostics?.length;
  let started = false;
  try {
    const build = await run("editor_build");
    if (!build.valid || !clean(build)) return failed("build", build);
    started = true;
    const play = await run("editor_play_start");
    if (!clean(play) || play.running === false) return failed("start", play);
    const before = await run("editor_play_logs");
    if (!clean(before)) return failed("logs", before);
    if (turn.ordinary) {
      return {
        generation,
        started: true,
        diagnostics: before.diagnostics,
        controls: "manual",
      };
    }
    const input = await run("editor_play_input", {
      key: "w",
      phase: "press",
      durationMs: 350,
    });
    if (!clean(input)) return failed("input", input);
    const after = await run("editor_play_logs");
    if (!clean(after)) return failed("logs", after);
    return {
      generation,
      started: true,
      input: "w",
      moved: movedSince(before.logs, after.logs),
      diagnostics: after.diagnostics,
      objective: "manual",
      restart: "manual",
      visuals: "manual",
      audio: "manual",
    };
  } catch (error) {
    signal.throwIfAborted();
    return {
      generation,
      moved: false,
      diagnostics: [String(error.message).slice(0, 1000)],
    };
  } finally {
    if (started && current() && studio.playing) await studio.stop();
  }
}

// The write receipt predates the automatic check. Replace its pending
// instructions so the agent can finish without rerunning the same tools.
export function adventureReceipt(result, playCheck, repairAvailable, brief) {
  const validation = playCheck.moved
    ? "Game logic saved. Build, Play and movement after W passed on this revision. The objective and restart still need a playthrough."
    : playCheck.started && playCheck.controls === "manual"
      ? "Build and Play started. Controls and gameplay require manual verification."
      : "Verification failed or incomplete. Inspect playCheck before claiming success.";
  const language = usesCyrillic(brief) ? "Russian" : "the creator's language";
  return {
    ...result,
    validation,
    runtimePending: false,
    playCheck,
    repairAvailable,
    next: repairAvailable
      ? "Make one targeted repair if authorized. The host will check it again."
      : "Finish now. Reply in " +
        language +
        " unless the creator requested another language. Briefly give the objective, controls, verified behavior and unchecked parts. Omit internal details. No further confirmation is needed.",
  };
}
