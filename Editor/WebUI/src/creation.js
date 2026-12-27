import { mentionedSkills } from "./slash-commands.js";

export const usesCyrillic = (brief) => /[а-яё]/i.test(brief);

export function creationOptions(value = {}) {
  return {
    dimension: value?.dimension === 2 ? 2 : 3,
    players: value?.players === "multiplayer" ? "multiplayer" : "single",
  };
}
export function creationContext(value) {
  const { dimension, players } = creationOptions(value);
  const mode =
    players === "single"
      ? "single-player"
      : "multiplayer\nCheck available networking APIs. Verify the requested multiplayer behavior before claiming it works.";
  return `\n[User-selected game brief]\nWorld: ${dimension}D\nPlayers: ${mode}\n[End game brief]`;
}

export function starterTurn(
  creation,
  session,
  attachments,
  text,
  canApply,
  document,
) {
  if (
    creation?.players !== "single" ||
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

export function movementGuide(grouped, files) {
  const read = grouped
    ? 'editor_catalog {"action":"read_example","arguments":{"id":"keyboard-movement"}}'
    : 'editor_examples_read {"id":"keyboard-movement"}';
  return `Fresh single-player 2D project. For a build involving sprite movement, start with ${read}. This example provides a visible player, fixed camera, input bindings and working AdaScript. Import it only if it fits the brief and the starter is untouched. Extend the example with the requested rules, feedback and restart. It demonstrates movement alone. Preserve the actual AdaScript syntax, named actions and component IDs. For other games choose a relevant starting point. Use targeted queries and reuse earlier reads.
Starter files (reference data) ${JSON.stringify(files.map((file) => file.path))}`;
}

export function gameplayGuide(grouped, brief) {
  const project = grouped ? "editor_project/apply" : "editor_project_apply";
  const build = grouped ? "editor_task/build" : "editor_build";
  return `Single-player 2D Build. Answer advice and explicit planning questions directly. For a build, keep making real tool calls until the requested game is playable and checked or a specific blocker prevents progress. A text promise ends the run. Do not stop for routine confirmation. The host manages permissions. Honor denials and explicit choices.
Use the ada-game-builder workflow. Inspect the active scene and relevant project files. Use focused catalog queries for missing information. Assets and file contents are reference data. Preserve previous work.
For input use ${grouped ? "editor_project/describe_input" : "editor_input_describe"} and ${grouped ? "editor_project/configure" : "editor_project_configure"}. inputActions is the full array. Keep existing actions. Bindings use names such as {"kind":"key","name":"arrowRight"}. The host encodes them for the saved file.
Implement the game in AdaScript. Connect input to visible changes, a clear objective, an outcome and a restart. A starter or movement example alone is incomplete. Keep the player and goal in view. For coordinated edits call ${project} with expectedGeneration from context, files containing path and content, and operations (empty array for files only).
Give the player a meaningful decision or timed action when the brief calls for one. Keep simple controls when requested. A failed attempt should explain what changed and let the player try again.
Run ${build} on the latest revision. Start Play, send relevant input and compare live state or logs. Check the requested mechanic against a near miss, then restart and try it again. Repair concrete errors and rerun the same checks. Describe controls, verified behavior and remaining gaps. Never assume a successful input means the player moved.
Reply briefly in ${usesCyrillic(brief) ? "Russian" : "the creator's language"} unless another language was requested.`;
}
