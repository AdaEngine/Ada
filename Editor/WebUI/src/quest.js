import { LocalizedError } from "./localization.js";
import { mentionedSkills } from "./slash-commands.js";
import { resources } from "./knowledge.js";
import { authoringEdit } from "./authoring.js";
import {
  inspectRoles,
  loadPack,
  selectPack,
  storeGuide,
} from "./quest-store.js";

export function adventureTurn(
  creation,
  session,
  attachments,
  text,
  canApply,
  document,
) {
  if (
    creation?.dimension !== 3 ||
    creation.players !== "single" ||
    session.mode === "plan" ||
    attachments.length ||
    session.skills?.length ||
    mentionedSkills(text).length ||
    !canApply ||
    document.contentGeneration !== 0
  )
    return null;
  return { document, generation: document.contentGeneration };
}

export function adventureGuide(grouped) {
  const read = grouped ? "editor_catalog/read_example" : "editor_examples_read";
  const apply = grouped
    ? "editor_project/apply_example"
    : "editor_examples_apply";
  return `${storeGuide()}
For ordinary games call ${read} with id store3d/WORLD/role1,role2 (e.g. store3d/station/player,key). Use @res:// without Assets/ for every match. For gaps only, stage generators to Assets/ROLE.ext. Reference staged assets too. The next ${grouped ? "editor_project/apply" : "editor_project_apply"} atomically includes the referenced files. For a compatible new third-person game use this first playable workflow now. No planning documents or skill tour needed. The pristine starter has a camera, animated avatar, WASD/arrows, Shift sprint, Space jump and pointer orbit.
Choose a parameterized example by meaning. Call ${read} with id quest3d/MODE/WORLD/N/ROUTE/LANG[+flags], then ${apply} with the identical id and expectedGeneration from read. This creates editable gameplay, environment, goal, animation, HUD, effects, sound and music in one Undo. R retries.
MODE collect (gather N to activate goal), parkour (jump N gaps), escape (pursuer and exit, N route segments).
WORLD forest (fireflies/beacon), ice (batteries/rocket), lava (stones/flag), roofs (rooftops/helipad), ruins (guardian/gate), station (drone/pod). Combine freely. N integer 2–10. ROUTE line, curve or zigzag. LANG en or ru. Optional suffixes +key (escape needs key), +checkpoint (parkour saves midpoint), +silent (no audio). Example: quest3d/parkour/ice/6/curve/en+checkpoint.
Respect explicit features. For incompatible ideas including racing or first person use ordinary authoring and discover the full skills catalog on demand. Do not substitute a different game. Both imports check build and Play then stop. Only adventures test W movement. Inspect playCheck. Only if repairAvailable is true, use one targeted atomic project repair. Otherwise stop editing and report actual evidence, goal and controls in the creator's language. Never claim unseen visuals or unheard audio.`;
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
    controls: "WASD, Shift, Space, orbit, R to restart",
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
  return { ...saved, store };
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
    return studio.runTool(name, args, { signal });
  };
  let started = false;
  try {
    const build = await run("editor_build");
    if (!build.valid || !build.currentFrame)
      return { generation, moved: false, diagnostics: build.diagnostics };
    started = true;
    const play = await run("editor_play_start");
    if (!play.currentFrame)
      return { generation, moved: false, diagnostics: play.diagnostics };
    if (turn.ordinary) {
      const current = await run("editor_play_logs");
      return {
        generation,
        playable: current.currentFrame && !current.diagnostics.length,
        diagnostics: current.diagnostics,
        controls: "manual",
      };
    }
    const before = await run("editor_play_logs");
    await run("editor_play_input", {
      key: "w",
      phase: "press",
      durationMs: 350,
    });
    const after = await run("editor_play_logs");
    const moved =
      after.currentFrame &&
      !after.diagnostics.length &&
      movedSince(before.logs, after.logs);
    return {
      generation,
      moved,
      diagnostics: after.diagnostics,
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
