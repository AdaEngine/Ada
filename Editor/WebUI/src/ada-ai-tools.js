import extension from "../../Sources/AdaEditor/Assets/AdaAIDraftContract.json" with { type: "json" };
import contract from "../../Sources/AdaEditor/Assets/AdaAIToolContract.json" with { type: "json" };
import playgroundTests from "../../Sources/AdaEditor/Assets/AdaAIPlaygroundTestContract.json" with { type: "json" };
import { LocalizedError } from "./localization.js";

export const adaAIToolContract = contract.version;

export const draftVersion = extension.version;
export const draftActions = extension.families[0].actions;
export const playgroundTestVersion = playgroundTests.version;

export function groupedTools({
  planning,
  vision,
  drafts = false,
  testing = false,
}) {
  const families = new Map();
  for (const family of contract.families) {
    let candidates =
      (drafts || testing) && family.name === "editor_adascript"
        ? [...family.actions, ...draftActions]
        : family.actions;
    if (testing) {
      const actions =
        playgroundTests.families.find((item) => item.name === family.name)
          ?.actions ?? [];
      candidates = candidates.map(
        (action) => actions.find((item) => item.name === action.name) ?? action,
      );
    }
    const actions = candidates.filter(
      (action) =>
        action.bindings.web &&
        (!planning || action.plan) &&
        (!action.vision || vision),
    );
    if (actions.length) families.set(family.name, { ...family, actions });
  }
  const definitions = [...families.values()].map((family) => ({
    type: "function",
    function: {
      name: family.name,
      description: family.description,
      parameters: {
        type: "object",
        properties: {
          action: { type: "string", enum: family.actions.map((a) => a.name) },
          arguments: { type: "object" },
        },
        required: ["action", "arguments"],
        additionalProperties: false,
        oneOf: family.actions.map((action) => ({
          description: action.description,
          properties: {
            action: { enum: [action.name] },
            arguments: action.schemas?.web ?? action.schema,
          },
        })),
      },
    },
  }));
  return { families, definitions };
}

// A rejected test can still block a plan. Identify it across catalog
// versions for reporting only. Dispatch always uses the negotiated family.
export function requestedCheck(family, input) {
  if (family !== "editor_task" && family !== "editor_play") return;
  for (const catalog of [playgroundTests, contract]) {
    const group = catalog.families.find((item) => item.name === family);
    const action = group?.actions.find((item) => item.name === input?.action);
    if (action?.bindings.web) return action.bindings.web;
  }
}

export function resolveGroupedCall(families, name, input) {
  const family = families.get(name);
  const action = family?.actions.find((a) => a.name === input?.action);
  if (!action) {
    const error = new LocalizedError("Unavailable tool: {0}", name);
    error.repairHint = family
      ? "Use an advertised action for " +
        name +
        ". Available actions are " +
        family.actions.map((a) => a.name).join(", ") +
        "."
      : "Use an advertised tool family. Available families are " +
        [...families.keys()].join(", ") +
        ".";
    throw error;
  }
  const schema = action.schemas?.web ?? action.schema;
  const envelope =
    isObject(input) &&
    Object.keys(input).length === 2 &&
    Object.hasOwn(input, "arguments");
  if (!envelope || !valid(input.arguments, schema)) {
    const error = new LocalizedError("Invalid tool arguments");
    const required = schema.required ?? [];
    const field = (key) => {
      const property = schema.properties?.[key];
      return property?.enum
        ? key + " (" + property.enum.join(", ") + ")"
        : key + " (" + (property?.type ?? "value") + ")";
    };
    const optional = Object.keys(schema.properties ?? {}).filter(
      (field) => !required.includes(field),
    );
    const misplaced = required.filter(
      (field) =>
        Object.hasOwn(input, field) &&
        !Object.hasOwn(input.arguments ?? {}, field),
    );
    const problem = misplaced.length
      ? "Move " + misplaced.join(", ") + " inside arguments. "
      : envelope
        ? argumentIssue(input.arguments, schema, "arguments") + ". "
        : "";
    error.repairHint =
      problem +
      "Call " +
      name +
      " with exactly action and arguments. Envelope " +
      repairExample(action, input.arguments?.expectedGeneration) +
      (required.length
        ? ". Supply these required fields inside arguments – " +
          required.map(field).join(", ")
        : "") +
      (optional.length
        ? ". Optional fields in arguments – " + optional.map(field).join(", ")
        : "") +
      (action.bindings.web === "editor_project_configure"
        ? '. Use editor_project/describe_input for names. Each binding uses kind and name like {"kind":"key","name":"space"}. Preserve existing actions when replacing the inputActions array.'
        : ". Correct the call before retrying.");
    throw error;
  }
  return {
    name: action.bindings.web,
    args: input.arguments,
    action: action.name,
    key: name + "/" + action.name,
    approval: action.approvals?.web ?? action.approval,
  };
}

function repairExample(action, generation) {
  const shape = (args) =>
    JSON.stringify({ action: action.name, arguments: args });
  switch (action.bindings.web) {
    case "editor_project_apply":
      return (
        shape({
          expectedGeneration: Number.isSafeInteger(generation) ? generation : 0,
          files: [],
          operations: [],
        }) +
        ". Use the current generation. Each file has only path and content. Put operations beside files, outside each file"
      );
    case "editor_file_patch":
      return (
        shape({
          path: "file path",
          oldText: "exact source",
          newText: "replacement",
        }) +
        ". Remove all extra fields. For a full rewrite of an existing file use replace with path and content"
      );
    default:
      return shape({});
  }
}

export function groupedToolGuidance(families) {
  const aliases = new Map();
  for (const family of families.values())
    for (const action of family.actions) {
      const name = action.bindings.web;
      if (!aliases.has(name)) aliases.set(name, []);
      aliases.get(name).push(family.name + "/" + action.name);
    }
  return (
    'Use a tool family with exactly two fields, for example editor_project {"action":"context","arguments":{}}. Always supply arguments, even when empty. ' +
    "In skills, files.read and files.list mean editor_files/read and editor_files/list. " +
    (aliases.has("editor_file_write")
      ? "Use editor_files/create for new files and patch or replace for existing files. "
      : "") +
    "These aliases translate older names in workflow instructions. Dot and underscore spellings of the legacy names are equivalent. " +
    [...aliases]
      .map(([name, actions]) => name + "=" + actions.join("|"))
      .join(", ")
  );
}

const isObject = (value) =>
  value !== null && typeof value === "object" && !Array.isArray(value);

// Explain only a rejected call. Report trusted schema fields, never project
// text or a model-supplied key that could contain instructions or source.
function argumentIssue(value, schema, path) {
  if (Array.isArray(value) && schema.items) {
    const index = value.findIndex((item) => !valid(item, schema.items));
    if (index >= 0)
      return argumentIssue(
        value[index],
        schema.items,
        path + "[" + index + "]",
      );
  }
  if (isObject(value) && schema.properties) {
    for (const key of schema.required ?? []) {
      if (!Object.hasOwn(value, key)) return path + " requires " + key;
    }
    for (const [key, rule] of Object.entries(schema.properties)) {
      if (Object.hasOwn(value, key) && !valid(value[key], rule))
        return argumentIssue(value[key], rule, path + "." + key);
    }
    if (schema.additionalProperties === false)
      return (
        path + " accepts only " + Object.keys(schema.properties).join(", ")
      );
  }
  if (schema.enum) return path + " must be one of " + schema.enum.join(", ");
  return (
    path + (schema.type ? " expects " + schema.type : " has an invalid shape")
  );
}

// The shared catalog uses this JSON Schema subset. Domain services also
// validate operation-specific data, revisions and limits at dispatch.
function valid(value, schema) {
  if (
    schema.oneOf &&
    schema.oneOf.filter((rule) => valid(value, rule)).length !== 1
  )
    return false;
  if (schema.enum && !schema.enum.includes(value)) return false;
  if (schema.const !== undefined && schema.const !== value) return false;
  const type =
    value === null ? "null" : Array.isArray(value) ? "array" : typeof value;
  const types = [].concat(schema.type ?? []);
  if (
    types.length &&
    !types.includes(type) &&
    !(types.includes("integer") && Number.isSafeInteger(value))
  )
    return false;
  if (isObject(value)) {
    const properties = schema.properties ?? {};
    return (
      (schema.required ?? []).every((key) => Object.hasOwn(value, key)) &&
      Object.entries(value).every(([key, child]) => {
        if (Object.hasOwn(properties, key))
          return valid(child, properties[key]);
        if (isObject(schema.additionalProperties))
          return valid(child, schema.additionalProperties);
        return schema.additionalProperties !== false;
      })
    );
  }
  if (Array.isArray(value))
    return (
      value.length >= (schema.minItems ?? 0) &&
      value.length <= (schema.maxItems ?? Infinity) &&
      (!schema.uniqueItems ||
        new Set(value.map((item) => JSON.stringify(item))).size ===
          value.length) &&
      (!schema.items || value.every((item) => valid(item, schema.items)))
    );
  if (typeof value === "string")
    return (
      value.length >= (schema.minLength ?? 0) &&
      value.length <= (schema.maxLength ?? Infinity) &&
      (!schema.pattern || new RegExp(schema.pattern).test(value))
    );
  return (
    typeof value !== "number" ||
    (Number.isFinite(value) &&
      value >= (schema.minimum ?? -Infinity) &&
      value <= (schema.maximum ?? Infinity) &&
      value > (schema.exclusiveMinimum ?? -Infinity) &&
      value < (schema.exclusiveMaximum ?? Infinity))
  );
}
