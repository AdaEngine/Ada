import { LocalizedError } from "./localization.js";
import { encoder } from "./platform.js";

// Cloud re-encodes the request with JSONEncoder (including escaped slashes)
// and adds system instructions and provider options before its 190 KB check.
const cloudLimit = 190_000;
const providerOverhead = 8_000;
const textLimit = 145_000;
const imageLimit = 750_000;
const earlierHistoryLimit = 48_000;
const instructionReserve = 8_000;

function size(value) {
  return encoder.encode(JSON.stringify(value).replaceAll("/", "\\/")).length;
}

// Other transports count the image data separately. Don't stringify the
// entire base64 stream twice just to subtract it from their text budget.
function messageSize(messages, hosted) {
  if (hosted) return size(messages);
  return size(messages.map((m) => (m.images ? { ...m, images: [] } : m)));
}

function tooLarge() {
  throw new LocalizedError("The provider response is too large");
}

// Send only provider fields. In particular, never replay a saved card,
// editor metadata, stale validation or a prior turn's images as current input.
function historyGroups(history, version, current) {
  const groups = [];
  for (let i = 0; i < history.length; i++) {
    const { role, content, toolCalls, toolContract, kind } = history[i];
    if (
      role === "tool" ||
      kind === "runtime-feedback" ||
      kind === "tool-images"
    )
      continue;
    if (!toolCalls?.length) {
      if (content)
        groups.push([
          {
            role,
            content:
              role === "user" && history[i] !== current
                ? priorInstruction(history[i])
                : content,
          },
        ]);
      continue;
    }
    const results = new Map();
    while (history[i + 1]?.role === "tool") {
      const result = history[++i];
      results.set(result.toolCallID, result.content);
    }
    if (toolContract !== version) {
      const names = toolCalls.map((call) => call.function.name).join(", ");
      groups.push([
        {
          role,
          content: content + "\n[Previous tool activity: " + names + "]",
        },
      ]);
      continue;
    }
    groups.push([
      { role, content, toolCalls },
      ...toolCalls.map(({ id }) => ({
        role: "tool",
        toolCallID: id,
        content:
          results.get(id) ??
          "Interrupted previous tool. Inspect current state before continuing.",
      })),
    ]);
  }
  return collapseRejections(groups);
}

// Selections are appended to the submitted text. Never substitute a display
// label (e.g. a form summary) for the actual request, or cut text the creator
// typed. Older conversations may have no separate composer text.
function priorInstruction({ content, displayContent }) {
  if (!displayContent || !content.startsWith(displayContent)) return content;
  const marker = content.indexOf("\n[Selected ", displayContent.length);
  return marker > 0 && size(content) > instructionReserve
    ? content.slice(0, marker)
    : content;
}

// Replaying a malformed call over and over teaches the provider to copy it.
// Keep the newest pair. Never merge successful actions, mixed batches, text,
// changed arguments, or retries separated by any other action.
function collapseRejections(groups) {
  function rejection([assistant, tool, extra]) {
    if (assistant.content || extra || !tool?.content.includes('"repairHint"'))
      return;
    try {
      const result = JSON.parse(tool.content);
      if (result.error && result.repairHint) return result;
    } catch {
      // A file read can also contain these words.
    }
  }

  return groups.filter(([assistant, tool], index) => {
    const failure = rejection(groups[index]);
    if (!failure) return true;
    const call = assistant.toolCalls[0].function;
    const same = (group) => {
      if (
        group?.length !== 2 ||
        group[0].content ||
        group[1].content !== tool.content
      )
        return false;
      const previous = group[0].toolCalls[0].function;
      return (
        previous.name === call.name && previous.arguments === call.arguments
      );
    };
    if (same(groups[index + 1])) return false;
    let attempts = 1;
    while (same(groups[index - attempts])) attempts++;
    if (attempts > 1)
      tool.content = JSON.stringify({
        ...failure,
        attempts,
        repairHint: "Do not repeat the same failed call. " + failure.repairHint,
      });
    return true;
  });
}

// Preserve the revision and the outcome even if a large read, scene or log
// has to be abbreviated. An excerpt is never a replacement file.
function abbreviate(content, limit) {
  let summary = {};
  const note =
    "Abbreviated result. Search or read the specific item again for exact data.";
  if (content.startsWith("{")) {
    try {
      const result = JSON.parse(content);
      for (const key of [
        "generation",
        "revision",
        "sceneRevision",
        "scenePath",
        "path",
        "id",
        "name",
        "saved",
        "valid",
        "currentFrame",
        "status",
        "verdict",
        "error",
        "diagnostics",
        "playCheck",
        "repairAvailable",
      ]) {
        if (result[key] !== undefined && size(result[key]) <= 1000)
          summary[key] = result[key];
      }
      if (result.id && result.files && !Array.isArray(result.files)) {
        // A prefix of a bundled example usually contains only project JSON.
        // Prefer a complete short script to an unusable fragment of the scene.
        const scripts = Object.entries(result.files).filter(
          ([name, text]) => name.endsWith(".ada") && typeof text === "string",
        );
        if (scripts.length) {
          const sample = JSON.stringify({
            ...summary,
            note,
            files: Object.fromEntries(scripts),
          });
          if (size(sample) <= limit) return sample;
        }
      }
      if (result.revision && Array.isArray(result.entities) && limit >= 4096) {
        // A raw prefix hides objectives near the end of large scenes. Prefer
        // the complete ID/name index, then the two ends when space is tight.
        const entities = result.entities.map(({ id, name }) => [id, name]);
        const half = Math.ceil(entities.length / 2);
        for (let count = half; count > 0; count = Math.floor(count / 2)) {
          const index =
            count === half
              ? entities
              : [...entities.slice(0, count), ...entities.slice(-count)];
          const output = JSON.stringify({
            ...summary,
            note,
            entityCount: entities.length,
            entityIndex: index,
          });
          if (size(output) <= limit) return output;
        }
      }
    } catch {
      // A file read may contain arbitrary text.
    }
  }
  if (size(summary) + size(note) + 60 > limit) summary = {};
  let end = Math.min(content.length, limit);
  while (end > 0) {
    const output = JSON.stringify({
      ...summary,
      note,
      excerpt: content.slice(0, end),
    });
    const length = size(output);
    if (length <= limit) return output;
    end = Math.floor(((end * limit) / length) * 0.9);
  }
  return note;
}

// Keep ordinary saved tool receipts intact. A single oversized inspection
// must not invalidate an otherwise valid project conversation.
export function boundedResult(content, limit = 512 * 1024) {
  if (content.length * 6 + 2 <= limit || size(content) <= limit) return content;
  return abbreviate(content, Math.min(96000, limit));
}

// Discovery can return the entire native catalog. Send a searchable index
// for broad requests only. A query still returns the exact documented data.
const discovery = new Map([
  ["editor_api_describe", "describe_api"],
  ["editor_components_describe", "describe_components"],
  ["editor_skills_list", "list_skills"],
]);

function signature({ name, parameters, returnType, type }) {
  if (!parameters) return name + ": " + type;
  return `${name}(${parameters.join(", ")}) -> ${returnType ?? type}`;
}

function catalogIndex(fn, content) {
  const grouped = fn.name === "editor_catalog";
  if (!grouped && !discovery.has(fn.name)) return content;
  try {
    const args = JSON.parse(fn.arguments || "{}");
    const action = grouped ? args.action : discovery.get(fn.name);
    if ((grouped ? args.arguments : args)?.query?.trim()) return content;
    const result = JSON.parse(content);
    if (result.error || result.excerpt) return content;
    const hint =
      "Index only. Repeat this action with a specific query for exact details.";
    switch (action) {
      case "describe_api":
        return JSON.stringify({
          ...result,
          hint,
          types: result.types.map(({ name, members }) => ({
            name,
            members: members.map(signature),
          })),
        });
      case "describe_components":
        return JSON.stringify({
          ...result,
          hint,
          components: result.components.map(
            ({ typeName, fields, requiredComponents }) => ({
              typeName,
              requiredComponents,
              fields: fields.map((f) => f.name),
            }),
          ),
        });
      case "list_skills":
        return JSON.stringify({
          hint,
          skills: result.skills.map(({ id, project }) => ({ id, project })),
        });
    }
  } catch {
    // Imported or interrupted calls may have incomplete arguments or results.
  }
  return content;
}

function toolGroup(group, seen, limit, older) {
  const [call, ...results] = group;
  const copies = new Map();
  const items = results.map((message, index) => {
    if (message.content.length < 1024) return message;
    const { toolCallID } = message;
    const content =
      message.content.length > 8000 && !older
        ? catalogIndex(call.toolCalls[index].function, message.content)
        : message.content;
    const copy = seen.get(content) ?? copies.get(content);
    if (copy)
      return { ...message, content: "Same result as tool call " + copy + "." };
    copies.set(content, toolCallID);
    return { ...message, content: older ? abbreviate(content, 1200) : content };
  });
  const result = [call, ...items];
  if (size(result) <= limit) return result;
  // Split remaining space between large results. Small receipts and errors
  // keep their space even when a sibling read would fill the entire request.
  const empty = items.map((item) => ({ ...item, content: "" }));
  let remaining = limit - size([call, ...empty]);
  const order = items
    .map((item, index) => ({ index, bytes: size(item.content) }))
    .sort((a, b) => a.bytes - b.bytes);
  for (const [i, { index, bytes }] of order.entries()) {
    const share = Math.floor(remaining / (items.length - i));
    if (share <= 0) return null;
    const item = items[index];
    if (bytes > share) {
      const content = abbreviate(item.content, share);
      result[index + 1] = { ...item, content };
      remaining -= size(content);
    } else remaining -= bytes;
  }
  return result;
}

export function agentMessages(
  history,
  { header, version, tools, model, hosted, vision },
) {
  const current = history.findLast(
    (m) =>
      m.role === "user" &&
      m.kind !== "tool-images" &&
      m.kind !== "runtime-feedback",
  );
  const groups = historyGroups(history, version, current);
  const goal = groups.findLastIndex(([m]) => m.role === "user");
  if (goal < 0) tooLarge();
  const context = { role: "user", content: header };
  const last = groups.length - 1;
  const latest = history.at(-1);
  const frames = vision && latest?.kind === "tool-images" ? latest : null;
  const references = vision && current?.images;
  const imageBytes = (images) =>
    images?.length ? images.reduce((sum, image) => sum + image.length, 0) : 0;
  const captureBytes = imageBytes(frames?.images);
  const referenceBytes = imageBytes(references);
  if (captureBytes > imageLimit || referenceBytes > imageLimit) tooLarge();
  const tail = [];
  if (captureBytes)
    tail.push({ role: "user", content: frames.content, images: frames.images });
  // Stateless providers need the creator's reference on each tool round.
  // Keep each numbered set intact and prefer the newest captured evidence
  // when the combined sets would exceed the image budget.
  if (referenceBytes && referenceBytes + captureBytes <= imageLimit)
    groups[goal][0].images = references;
  const maximum = hosted
    ? Math.min(
        textLimit,
        cloudLimit - providerOverhead - size({ tools, model }),
      )
    : textLimit;
  let remaining =
    maximum -
    size(context) -
    messageSize(groups[goal], hosted) -
    messageSize(tail, hosted) -
    8;
  if (remaining < 0) tooLarge();

  const seen = new Map();
  const selected = new Array(groups.length);
  selected[goal] = groups[goal];
  let slots = 1000 - 2 - tail.length;
  // Reserve room for recent creator decisions before filling the history
  // with activity. A short "continue" can depend on a much earlier request.
  const requiredBytes =
    last === goal
      ? 0
      : size(
          groups[last].map((m) =>
            m.role === "tool" ? { ...m, content: "" } : m,
          ),
        ) +
        groups[last].length * 256;
  let decisions = Math.min(instructionReserve, remaining - requiredBytes);
  for (
    let i = goal - 1;
    i >= 0 && decisions > 0 && slots > groups[last].length;
    i--
  ) {
    if (groups[i][0].role !== "user") continue;
    const bytes = size(groups[i]);
    // Keep one longer prior brief, including legacy messages without a
    // display label, when it fits alongside the latest call and its results.
    if (
      bytes > decisions &&
      (decisions < instructionReserve ||
        bytes > Math.min(earlierHistoryLimit, remaining - requiredBytes))
    )
      continue;
    selected[i] = groups[i];
    decisions -= bytes;
    remaining -= bytes;
    slots--;
  }
  for (let i = last; i >= 0; i--) {
    if (selected[i]) continue;
    const required = i === last;
    if (!required) remaining = Math.min(remaining, earlierHistoryLimit);
    if (!required && (remaining < 32 || !slots)) break;
    const group = groups[i];
    const messages = group[0].toolCalls
      ? toolGroup(group, seen, remaining, i < last - 2 || i < goal)
      : group;
    if (!messages || messages.length > slots) {
      if (required) tooLarge();
      continue;
    }
    const bytes = size(messages);
    if (bytes > remaining) {
      if (required) tooLarge();
      continue;
    }
    for (const message of messages)
      if (message.role === "tool" && message.content.length >= 1024)
        seen.set(message.content, message.toolCallID);
    remaining -= bytes;
    slots -= messages.length;
    selected[i] = messages;
  }
  return [context, ...selected.flat(), ...tail];
}
