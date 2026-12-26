import { identity } from "./chat.js";
import { file, scene, validPath } from "./documents.js";
import { contentKey } from "./project-files.js";
import { LocalizedError } from "./localization.js";

const isText = (value, limit) =>
  typeof value === "string" && value.trim().length > 0 && value.length <= limit;

// JSON object keys may arrive in different orders on a retry. Preserve
// array order because game inputs and scene operations are sequences.
export function planCallKey(name, args) {
  const json = JSON.stringify([name, args], (_, value) => {
    if (!value || typeof value !== "object" || Array.isArray(value))
      return value;
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((key) => [key, value[key]]),
    );
  });
  return contentKey(json);
}

const stamps = new WeakMap();
export function projectStamp(document) {
  const cached = stamps.get(document);
  if (cached?.generation === document.contentGeneration) return cached.value;
  const value = contentKey(
    JSON.stringify(
      document.snapshot.files.map(({ path, data }) => [path, contentKey(data)]),
    ),
  );
  stamps.set(document, { generation: document.contentGeneration, value });
  return value;
}

export const workScope = (studio) =>
  JSON.stringify([
    studio.account?.id,
    studio.workspace?.id,
    studio.session?.id,
    identity(studio),
  ]);

export function proposalCurrent(studio, proposal) {
  return (
    !!proposal &&
    proposal.scope === workScope(studio) &&
    (proposal.checkpoint ?? proposal.revision) === projectStamp(studio.document)
  );
}

export function planProposal(studio, args) {
  const { goal, steps, assumptions = [], later = [], team = [] } = args;
  const entities = new Set(
    scene(studio.snapshot).entities.map((entity) => entity.id),
  );
  if (
    !isText(goal, 200) ||
    !steps.length ||
    ![assumptions, later].every(
      (values) =>
        Array.isArray(values) &&
        values.length <= 8 &&
        values.every((value) => isText(value, 260)),
    ) ||
    !Array.isArray(team) ||
    (team.length !== 0 && team.length !== 2)
  )
    throw new LocalizedError("Invalid progress plan");
  const scopes = new Set();
  for (const worker of team) {
    if (
      !worker ||
      !["code", "scene"].includes(worker.role) ||
      !isText(worker.task, 240) ||
      !Array.isArray(worker.targets) ||
      !worker.targets.length ||
      worker.targets.length > 6 ||
      (worker.focus !== undefined && !entities.has(worker.focus))
    )
      throw new LocalizedError("Invalid progress plan");
    const key = "role:" + worker.role;
    if (scopes.has(key)) throw new LocalizedError("Invalid progress plan");
    scopes.add(key);
    for (const target of worker.targets) {
      if (
        !isText(target, 240) ||
        scopes.has(target.toLowerCase()) ||
        (worker.role === "code"
          ? !validPath(target) || !/^(Sources|Tests)\/.+\.ada$/.test(target)
          : !entities.has(target))
      )
        throw new LocalizedError("Invalid progress plan");
      scopes.add(target.toLowerCase());
    }
  }
  return {
    id: crypto.randomUUID(),
    scope: workScope(studio),
    revision: projectStamp(studio.document),
    runID: studio.runProgress?.id,
    status: "ready",
    goal,
    assumptions,
    later,
    steps: steps.map(({ title }) => ({ title, status: "pending" })),
    team: team.map(({ role, task, targets, focus }) => ({
      role,
      task,
      targets,
      focus,
    })),
  };
}

export function updateProposal(
  studio,
  id,
  update,
  sessionID = studio.session.id,
) {
  studio.updateChat((chat) => {
    const proposal = chat.sessions.find(
      (session) => session.id === sessionID,
    )?.planProposal;
    if (proposal?.id === id) update(proposal);
  });
}

export async function runProposal(studio, id, edit = "") {
  const proposal = studio.session.planProposal;
  if (
    studio.running ||
    studio.admitting ||
    proposal?.id !== id ||
    !["ready", "blocked", "stopped"].includes(proposal?.status) ||
    !proposalCurrent(studio, proposal)
  )
    throw new LocalizedError("Project changed");
  const { mode: previous, id: sessionID } = studio.session;
  studio.updateChat((chat) => {
    const session = chat.sessions.find(
      (session) => session.id === chat.activeSessionID,
    );
    session.mode = edit ? "plan" : "build";
    session.plan = structuredClone(proposal.progress ?? proposal.steps);
    session.planProposal.status = edit ? "superseded" : "running";
  });
  try {
    return await studio.send(edit || proposal.goal, {
      preserveDraft: true,
      choiceSummary: edit || proposal.goal,
      ...(!edit && { approvedPlan: proposal }),
    });
  } finally {
    updateProposal(
      studio,
      id,
      (current) => {
        if (current.status === "running") current.status = "blocked";
      },
      sessionID,
    );
    if (edit && studio.session.planProposal?.id === id)
      studio.updateChat((chat) => {
        chat.sessions.find(
          (session) => session.id === chat.activeSessionID,
        ).mode = previous;
      });
  }
}

export function adjacentActivity(items) {
  const groups = [];
  for (const item of items) {
    const last = groups.at(-1);
    if (
      last?.name === item.name &&
      last.status === item.status &&
      last.step === item.step &&
      last.worker === item.worker
    )
      last.count++;
    else groups.push({ ...item, count: 1 });
  }
  return groups;
}

// A completed RPC can carry a failed check. Keep observation-only scenarios
// distinct from scenarios that actually assert an outcome.
export function failedCheck(name, result) {
  switch (name) {
    case "editor_script_tests":
      return result.status !== "passed";
    case "editor_play_run_scenario":
      return (
        result.status !== "completed" ||
        (result.verdict != null && result.verdict !== "passed") ||
        result.assertions?.some((item) => item.status !== "passed") === true
      );
    case "editor_build":
    case "editor_play_start":
    case "editor_play_input":
    case "editor_play_logs":
      return (
        result.ok === false ||
        result.valid === false ||
        (name === "editor_build" && result.valid !== true) ||
        (name === "editor_play_start" && result.running !== true) ||
        !result.currentFrame ||
        !!result.diagnostics?.length
      );
    default:
      return false;
  }
}

export function conversationRows(
  messages,
  events,
  surfaceMessageIDs = new Set(),
) {
  const runs = new Map(
    events
      .filter((event) => event.type === "run")
      .map((event) => [event.id, event]),
  );
  const tools = events.filter(
    (event) => event.type === "tool" || event.type === "worker",
  );
  const rows = [];
  let active;
  for (const item of messages) {
    if (
      item.kind === "tool-images" ||
      item.kind === "runtime-feedback" ||
      item.role === "tool"
    )
      continue;
    if (item.role === "user" && !item.kind) {
      active = runs.get(item.runID);
      rows.push(item);
      const entries = active
        ? tools.filter((event) => event.runID === active.id)
        : [];
      if (active && entries.length)
        rows.push({ id: active.id, run: active, entries });
    } else if (
      item.content?.trim() ||
      item.storeReply ||
      surfaceMessageIDs.has(item.id)
    ) {
      rows.push(item);
    } else if (!active && item.toolCalls?.length) {
      const entries = tools.filter((event) => event.messageID === item.id);
      if (!entries.length) continue;
      const last = rows.at(-1);
      if (last?.run?.legacy) last.entries.push(...entries);
      else
        rows.push({
          id: item.id,
          run: { legacy: true, status: "done" },
          entries,
        });
    }
  }
  return rows;
}

export function writeRun(studio, run, end) {
  studio.updateChat?.((chat) => {
    const index = chat.events.findIndex((event) => event.id === run.id);
    const record = {
      ...run,
      type: "run",
      ...(end && {
        endedAt: end,
        elapsed: Math.max(0, end - run.startedAt - run.waitMs),
      }),
    };
    if (index >= 0) chat.events[index] = record;
    else {
      const previous = chat.events.findLast(
        (event) =>
          event.type === "run" &&
          event.sessionID === run.sessionID &&
          event.waitingFor &&
          event.endedAt,
      );
      if (previous && previous.resumedAt === undefined) {
        previous.resumedAt = run.startedAt;
        previous.replyWaitMs = Math.max(0, run.startedAt - previous.endedAt);
      }
      chat.events.push(record);
    }
    chat.events = chat.events.slice(-100);
  });
}

export function playtestCurrent(studio, test) {
  return test && test.revision === projectStamp(studio.document);
}

export function offerPlaytest(studio, steps, sessionID) {
  const test = {
    id: crypto.randomUUID(),
    revision: projectStamp(studio.document),
    runID: studio.runProgress?.id,
    steps: steps.filter((step) => isText(step, 180)).slice(0, 5),
    status: "ready",
  };
  if (!test.steps.length) return;
  studio.updateChat?.((chat) => {
    const session = chat.sessions.find((entry) => entry.id === sessionID);
    if (session) session.playtest = test;
  });
}

export function updatePlaytest(studio, id, update) {
  const sessionID = studio.session.id;
  studio.updateChat((chat) => {
    const test = chat.sessions.find(
      (session) => session.id === sessionID,
    )?.playtest;
    if (test?.id === id) update(test);
  });
}
