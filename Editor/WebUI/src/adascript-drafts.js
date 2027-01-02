import { decode, encode } from "./platform.js";
import { metadata, file } from "./documents.js";
import { LocalizedError } from "./localization.js";
import { scriptBuild, scriptTarget } from "./project-schemas.js";

const sessions = new WeakMap();
const size = (text) => new TextEncoder().encode(text).length;

export function contractPolicy(snapshot) {
  return policy(scriptTarget(metadata(snapshot)).build);
}

function policy(build) {
  const mode = Object.hasOwn(build, "adaScriptContracts")
    ? build.adaScriptContracts
    : "auto";
  if (!["auto", "project", "off"].includes(mode))
    throw new LocalizedError("Invalid AdaScript contracts setting");
  return mode;
}

export function verifyContractPolicy(snapshot, content) {
  const current = metadata(snapshot);
  const proposed = JSON.parse(content);
  if (
    policy(proposed.build ?? {}) !== policy(current.build) ||
    policy(scriptTarget(proposed).build) !== policy(scriptTarget(current).build)
  )
    throw new LocalizedError("Change AdaScript contracts in project settings.");
}

export function changeContractPolicy(studio, mode) {
  const doc = studio.document;
  if (!doc || doc.readOnly || studio.running)
    throw new LocalizedError("Project changed");
  doc.edit((snapshot) => {
    const meta = metadata(snapshot);
    if (!["auto", "project", "off"].includes(mode))
      throw new LocalizedError("Invalid AdaScript contracts setting");
    for (const build of new Set([meta.build, scriptTarget(meta).build])) {
      if (mode === "auto") delete build.adaScriptContracts;
      else build.adaScriptContracts = mode;
    }
    file(snapshot, ".ada/project.json").data = encode(
      JSON.stringify(meta, null, 2),
    );
  });
  sessions.delete(doc);
  studio.changed();
}

// Never initialize the viewport or start Play in response to a read.
export async function supportsDrafts(studio) {
  if (!studio.preview?.frame || !studio.preview.message) return false;
  try {
    const capabilities = await studio.preview.message("agent-tool", {
      name: "capabilities",
    });
    return capabilities?.adaScriptDrafts === true;
  } catch {
    return false;
  }
}

function inputs(snapshot) {
  return snapshot.files
    .filter(({ path }) => path.startsWith("Sources/") && path.endsWith(".ada"))
    .map(({ path, data }) => ({ path, source: decode(data) }))
    .sort((a, b) => a.path.localeCompare(b.path));
}

function staged(sources, files) {
  if (!Array.isArray(files) || !files.length || files.length > 64)
    throw new LocalizedError("Invalid project transaction");
  const names = new Map(
    sources.map(({ path }) => [path.normalize().toLowerCase(), path]),
  );
  const edits = new Map();
  let bytes = 0;
  for (const item of files) {
    const { path, content } = item ?? {};
    if (
      typeof path !== "string" ||
      typeof content !== "string" ||
      Object.keys(item).length !== 2 ||
      !path.startsWith("Sources/") ||
      !path.endsWith(".ada") ||
      path.startsWith("Sources/Libraries/") ||
      path.split("/").some((part) => !part || part.startsWith(".")) ||
      /[\\:\u0000-\u001f]/.test(path) ||
      size(path) > 512 ||
      (bytes += size(content)) > 512000
    )
      throw new LocalizedError("Invalid project transaction");
    const id = path.normalize().toLowerCase();
    if (edits.has(id) || (names.has(id) && names.get(id) !== path))
      throw new LocalizedError("Invalid project transaction");
    edits.set(id, { path, source: content });
  }
  return [...edits.values()];
}

export function verifyDraftWrite(studio, revision) {
  const doc = studio.document;
  const prior = sessions.get(doc);
  if (
    !prior?.ready ||
    prior.revision !== revision ||
    doc.contentGeneration !== prior.generation ||
    JSON.stringify([metadata(doc.snapshot), inputs(doc.snapshot)]) !==
      prior.fingerprint
  )
    throw new LocalizedError(
      "Refresh AdaScript context and check the draft again.",
    );
}

export async function scriptDraft(studio, action, args, signal) {
  const doc = studio.document;
  if (!doc || !studio.preview?.message)
    throw new LocalizedError("Project changed");
  const generation = doc.contentGeneration;
  const snapshot = doc.snapshot;
  const meta = metadata(snapshot);
  const target = scriptTarget(meta);
  const build = scriptBuild(target);
  if (
    build.includedFiles?.length ||
    build.excludedFiles?.length ||
    (meta.paths?.sources ?? "Sources") !== "Sources"
  )
    throw new LocalizedError("Unsupported AdaScript source selection");
  const sources = inputs(snapshot);
  if (sources.length > 512)
    throw new LocalizedError(
      "Project sources exceed the schema inspection limit.",
    );
  const fingerprint = JSON.stringify([meta, sources]);
  const prior = sessions.get(doc);
  const checking = action === "check";
  const current =
    prior?.ready &&
    prior.generation === generation &&
    prior.fingerprint === fingerprint;
  if (checking && (!current || args.revision !== prior.revision))
    throw new LocalizedError(
      "Refresh AdaScript context and check the draft again.",
    );
  const allowed = checking
    ? ["files", "revision"]
    : ["symbol", "conditions", "examples"];
  if (Object.keys(args).some((key) => !allowed.includes(key)))
    throw new LocalizedError("Invalid tool arguments");
  const revision = current ? prior.revision : crypto.randomUUID();
  const request = {
    name: "adascript-" + action,
    revision,
    sources,
    scriptBuild: build,
    contracts: policy(target.build),
    typeMode: target.build.adaScriptTypeChecking ?? "dynamic",
    entry: target.runtime.entry,
    plugins: target.runtime.plugins,
    ...(checking ? { edits: staged(sources, args.files) } : args),
  };
  if (size(JSON.stringify(request)) > 1048576)
    throw new LocalizedError(
      "Project sources exceed the schema inspection limit.",
    );
  signal?.throwIfAborted();
  const ticket = { generation, revision, fingerprint, ready: false };
  sessions.set(doc, ticket);
  try {
    const result = await studio.preview.message("agent-tool", request);
    signal?.throwIfAborted();
    if (
      studio.document !== doc ||
      doc.contentGeneration !== generation ||
      sessions.get(doc) !== ticket ||
      result?.revision !== revision ||
      JSON.stringify([metadata(doc.snapshot), inputs(doc.snapshot)]) !==
        fingerprint
    )
      throw new LocalizedError("Project changed");
    ticket.ready = true;
    return result;
  } catch (error) {
    if (sessions.get(doc) === ticket) sessions.delete(doc);
    throw error;
  }
}
