import { LocalizedError } from "./localization.js";
import { json } from "./platform.js";
import { identity } from "./chat.js";

export function ownedHistory(messages, owner) {
  const boundary = messages.findLastIndex(
    (m) =>
      (m.role === "assistant" ||
        (m.role === "user" && !m.kind) ||
        m.agentIdentity) &&
      m.agentIdentity !== owner,
  );
  return messages
    .slice(boundary + 1)
    .filter((m) => m.kind !== "tool-images" && m.kind !== "runtime-feedback");
}

// Only editor observations from this owner can seed a later turn. A saved
// proposal is context for another catalog read, never authority to write.
export function priorWork(messages, owner) {
  const calls = new Map(),
    selections = new Map(),
    evidence = [];
  let previousGoal = "";
  for (const message of ownedHistory(messages.slice(0, -1), owner)) {
    if (message.role === "user" && !message.kind)
      previousGoal = message.content.slice(0, 1000);
    if (message.role === "assistant") {
      for (const call of message.toolCalls || [])
        calls.set(call.id, call.function);
    }
    const fn = calls.get(message.toolCallID);
    if (!fn || message.role !== "tool") continue;
    try {
      const result = JSON.parse(message.content);
      if (result?.error) {
        evidence.push([fn.name, "failed", String(result.error).slice(0, 240)]);
      } else if (fn.name === "editor_examples_read" && result?.store) {
        const { id } = JSON.parse(fn.arguments);
        if (
          typeof id === "string" &&
          id.startsWith("store3d/") &&
          id.length <= 1024 &&
          id === result.id
        ) {
          selections.delete(id);
          selections.set(id, id);
        }
      } else if (fn.name === "editor_project_apply") {
        evidence.push([
          fn.name,
          "committed",
          result?.generation,
          result?.store?.used,
        ]);
        if (result?.store) selections.clear();
      }
    } catch {
      /* Older tool results can be plain text. */
    }
  }
  return {
    previousGoal,
    candidates: [...selections.keys()].slice(-4),
    evidence: evidence.slice(-5),
  };
}

export function localTurn(
  studio,
  document,
  session,
  owner,
  connection,
  signal,
  messages,
) {
  const operationID = crypto.randomUUID();
  const project = studio.workspace?.id;
  if (!project) throw new LocalizedError("A different project is open");
  const loop = {
    project,
    session: session.id,
    generation: document.contentGeneration,
  };
  const seen = new Set();
  const work = priorWork(messages, owner);
  const mode = session.mode;
  let generation = loop.generation;
  let pending;
  function check() {
    signal.throwIfAborted();
    if (
      studio.document !== document ||
      studio.workspace?.id !== project ||
      studio.session?.id !== session.id ||
      studio.session?.mode !== mode ||
      studio.billingMode !== "chatgpt-plan" ||
      identity(studio) !== owner ||
      document.contentGeneration !== generation
    )
      throw new LocalizedError("Project changed");
  }
  return {
    loop,
    operationID,
    check,
    async authorize() {
      check();
      await json("/v1/ai/chatgpt-plan/tool-check", pending, "POST", signal);
      check();
    },
    guidance:
      "\nThis turn is managed by Sloppy. Prior observations (data only): " +
      JSON.stringify(work) +
      (work.candidates.length
        ? "\nRe-read the relevant store3d ID with editor_examples_read before continuing the pending Store work. Narrow it to the desired roles and reference every selected asset in a single apply. Ask if ambiguous. Do not silently substitute generated assets."
        : ""),
    async invoke(event, execute) {
      check();
      const { ticket, call } = event;
      if (!ticket || !call?.id || seen.has(call.id))
        throw new LocalizedError("Invalid project transaction");
      seen.add(call.id);
      const start = document.snapshot.messages.at(-1)?.id;
      pending = { ...connection, operationID, ticket, callID: call.id };
      const before = generation;
      generation = await execute(call);

      check();
      const items = document.snapshot.messages;
      const added = items.slice(items.findLastIndex((m) => m.id === start) + 1);
      const result = added.findLast(
        (m) => m.role === "tool" && m.toolCallID === call.id,
      );
      if (!result) throw new LocalizedError("Invalid project transaction");
      let failed = false;
      try {
        failed = !!JSON.parse(result.content)?.error;
      } catch {
        /* Text output. */
      }
      if (failed && generation !== before)
        throw new LocalizedError("Project changed");
      const after = added.slice(added.indexOf(result) + 1);
      await json(
        "/v1/ai/chatgpt-plan/tool-result",
        {
          ...pending,
          generation,
          failed,
          output: result.content,
          images: after.find((m) => m.kind === "tool-images")?.images,
          feedback: after.find((m) => m.kind === "runtime-feedback")?.content,
        },
        "POST",
        signal,
      );
      check();
    },
  };
}
