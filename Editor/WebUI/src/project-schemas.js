import { metadata } from "./documents.js";
import { decode } from "./platform.js";
import { LocalizedError } from "./localization.js";

const reservedFlags = new Set(["DEBUG", "RELEASE", "os", "available"]);

function validateBuild(build) {
  const flags = build?.adaScriptDefines ?? [];
  if (
    !build ||
    typeof build !== "object" ||
    Array.isArray(build) ||
    !Array.isArray(flags) ||
    flags.some(
      (flag) =>
        typeof flag !== "string" ||
        !/^[A-Za-z_][A-Za-z_0-9]*$/.test(flag) ||
        reservedFlags.has(flag),
    )
  )
    throw new LocalizedError("Invalid project");
}

// Match AdaScriptProjectSettings.selectedTarget, including inactive configurations.
export function scriptTarget(meta) {
  const targets = meta.buildTargets ?? [];
  if (!Array.isArray(targets)) throw new LocalizedError("Invalid project");
  validateBuild(meta.build);
  if (!targets.length && meta.activeBuildTargetID == null) return meta;
  const ids = new Set();
  for (const target of targets) {
    if (typeof target?.id !== "string" || !target.id || ids.has(target.id))
      throw new LocalizedError("Invalid project");
    ids.add(target.id);
    validateBuild(target.build);
  }
  const active = targets.find((item) => item.id === meta.activeBuildTargetID);
  if (!active) throw new LocalizedError("Invalid project");
  return { build: active.build, runtime: active.runtime ?? meta.runtime };
}

// The player only needs compiler inputs. A target's run environment stays in Studio.
export function scriptBuild({ build }) {
  return Object.fromEntries(
    ["configuration", "adaScriptDefines", "includedFiles", "excludedFiles"]
      .filter((name) => Object.hasOwn(build, name))
      .map((name) => [name, build[name]]),
  );
}

const cached = new WeakMap();
const sourceFiles = (snapshot) =>
  snapshot.files
    .filter(
      (file) => file.path.startsWith("Sources/") && file.path.endsWith(".ada"),
    )
    .sort((a, b) => a.path.localeCompare(b.path))
    .map((file) => ({ path: file.path, source: decode(file.data) }));

const schemaRequest = (snapshot) => ({
  name: "inspect-sources",
  sources: sourceFiles(snapshot),
  scriptBuild: scriptBuild(scriptTarget(metadata(snapshot))),
});

/** This uses the native parser, never scene-instance values or a JS imitation. */
export async function projectSchemas(
  studio,
  snapshot = studio.document?.snapshot,
) {
  const document = studio.document;
  if (!document || !studio.preview?.message)
    return { available: false, schemas: [] };
  const request = schemaRequest(snapshot);
  const key = JSON.stringify(request);
  const currentKey =
    snapshot === document.snapshot
      ? key
      : JSON.stringify(schemaRequest(document.snapshot));
  if (cached.get(document)?.key === key) return cached.get(document).value;
  if (new TextEncoder().encode(key).length > 1_048_576)
    throw new LocalizedError(
      "Project sources exceed the schema inspection limit.",
    );
  if (!studio.preview.frame && studio.syncViewport) {
    // An invalid current scene can still initialize the fixed parser bridge.
    try {
      await studio.syncViewport(true);
    } catch {
      /* Scene diagnostics remain in the viewport. */
    }
  }
  const result = await studio.preview.message("agent-tool", request);
  if (
    studio.document !== document ||
    JSON.stringify(schemaRequest(document.snapshot)) !== currentKey
  )
    throw new LocalizedError("Project changed");
  if (!Array.isArray(result.schemas))
    throw new LocalizedError("Invalid project schema response.");
  const value = {
    available: true,
    schemas: result.schemas.map((schema) => ({
      ...schema,
      defaultPayload: Object.fromEntries(
        Object.entries(schema.defaultPayload || {}).filter(
          ([name]) =>
            !schema.fields.some(
              (field) =>
                field.name === name && field.kind === "entityReference",
            ),
        ),
      ),
      fields: schema.fields.map((field) =>
        field.kind === "int"
          ? {
              ...field,
              minimum: -2147483648,
              maximum: 2147483647,
              integerEncoding: "signed 32-bit integer in this wasm32 Player",
            }
          : field.kind === "entityReference"
            ? {
                ...field,
                editable: false,
                limitation:
                  "Runtime default only; stable scene entity references are not decoded by this Player. Omit this field.",
              }
            : field,
      ),
    })),
    validation: result.validation,
  };
  cached.set(document, { key, value });
  return value;
}
