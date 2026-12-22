import { StringStream } from "@codemirror/language";
import { t } from "./localization.js";

const annotations = [
  "@component",
  "@export",
  "@query",
  "@res",
  "@scriptable",
  "@system",
];

// Follow the highlighting lexer even while the draft is incomplete. Mask
// literals before looking for declarations, keeping offsets intact.
function sourceCode(parser, text, pos) {
  const state = parser.startState();
  const lines = [];
  let offset = 0;
  for (const line of text.split("\n")) {
    if (state.block && pos === offset) return null;
    const stream = new StringStream(line, 2);
    let code = "",
      last = 0;
    while (!stream.eol()) {
      // Only quotes and slashes can start masked tokens. Let the lexer
      // handle their contents, including escapes and continued comments.
      if (!state.block && stream.match(/^[^/"']+/)) continue;
      stream.start = stream.pos;
      const kind = parser.token(stream, state);
      if (kind !== "string" && kind !== "comment") continue;
      const cursor = pos - offset;
      if (stream.start < cursor && cursor <= stream.pos) {
        const token = stream.current();
        const closed =
          kind === "string"
            ? token.length > 1 &&
              token.endsWith(token[0]) &&
              !/(?:^|[^\\])(?:\\\\)*\\["']$/.test(token)
            : !state.block && !token.startsWith("//");
        if (cursor < stream.pos || !closed) return null;
      }
      code +=
        line.slice(last, stream.start) + " ".repeat(stream.pos - stream.start);
      last = stream.pos;
    }
    if (state.block && pos === offset + line.length) return null;
    lines.push(code + line.slice(last));
    offset += line.length + 1;
  }
  return lines.join("\n");
}

function publicType(type) {
  return type?.replace(/\$Ada(\w+)/g, "$1");
}

function apiItem(item, owner = "") {
  const call = Array.isArray(item.parameters);
  const args = call
    ? "(" + item.parameters.map(publicType).join(", ") + ")"
    : "";
  const type = publicType(item.returnType || item.type);
  const name = item.name;
  const signature = args + (type ? " → " + type : "");
  const example = (owner ? owner + "." : "") + name;
  const help = publicType(item.description) || example + signature;
  return {
    name,
    signature,
    insert: item.insertText ?? (call ? name + "()" : name),
    en: help,
    ru:
      call && item.parameters.length
        ? t("Parameters") +
          " · " +
          (publicType(item.description)?.split(" — ")[0] ?? example + args)
        : example + signature,
  };
}

function enclosingScopes(source) {
  const stack = [];
  for (const match of source.matchAll(/[{}]/g)) {
    if (match[0] === "{") stack.push(match.index);
    else stack.pop();
  }
  return stack;
}

// Only infer the engine-owned update parameter inside its enclosing class.
function updateContext(source, receiver) {
  const stack = enclosingScopes(source);
  if (stack.length < 2) return;
  const [owner, body] = stack;
  const update = source
    .slice(owner + 1, body)
    .match(/\bfunc\s+update\s*\(\s*(\w+)\s*\)\s*$/);
  if (!update || update[1] !== receiver) return;
  const kind = source
    .slice(0, owner)
    .match(/@(system|scriptable)\s*(?:\([^()]*\)\s*)?class\s+\w+\s*$/)?.[1];
  if (kind)
    return kind === "system" ? "$AdaSystemContext" : "$AdaScriptableContext";
}

function receiverType(source, locals, api) {
  const path = source.match(
    /(?:^|[^\w.$])([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)$/,
  )?.[1];
  if (!path) return;
  const [receiver, ...fields] = path.split(".");
  const name = locals.has(receiver)
    ? locals.get(receiver).type
    : (updateContext(source, receiver) ?? receiver);
  let type = api.types.find((t) => t.name === name);
  for (const field of fields) {
    const property = type?.members.find(
      (m) => m.name === field && !m.parameters,
    );
    if (!property) return;
    type = api.types.find((t) => t.name === property.type);
  }
  return type;
}

function declarations(code, pos) {
  const entries = new Map();
  // A declaration is visible at file scope or inside one of the braces
  // still open at the cursor. Functions can be declared after their use.
  const visible = new Set(enclosingScopes(code.slice(0, pos)));
  const scopes = [];
  const sourceLabel = t("Source code");
  for (const match of code.matchAll(
    /[{}]|\b(var|const|func|struct|class|enum)\s+([A-Za-z_]\w*)/g,
  )) {
    if (match[0] === "{") {
      scopes.push(match.index);
      continue;
    }
    if (match[0] === "}") {
      scopes.pop();
      continue;
    }
    if (scopes.length && !visible.has(scopes.at(-1))) continue;
    const [, kind, name] = match;
    const rest = code.slice(match.index + match[0].length);
    const signature =
      kind === "func"
        ? rest.match(/^\s*(\([^()]*\))/)?.[1]?.replace(/\s+/g, " ")
        : undefined;
    const type = rest.match(/^\s*:\s*([A-Za-z_]\w*)/)?.[1];
    if (match.index >= pos && (kind === "var" || kind === "const")) continue;
    const label =
      kind + " " + name + (signature ?? "") + (type ? " : " + type : "");
    entries.set(name, {
      name,
      type,
      signature: signature ?? type ?? kind,
      insert: name + (signature ? "()" : ""),
      en: sourceLabel + " · " + label,
      ru: sourceLabel + " · " + label,
    });
  }
  return entries;
}

export function adaSuggestions(parser, keywords, text, pos, explicit, api) {
  let from = pos;
  while (from > 0 && /\w/.test(text[from - 1])) from--;
  if (text[from - 1] === "@") from--;
  const prefix = text.slice(from, pos);
  const member = text[from - 1] === ".";
  if (
    (!member && !explicit && prefix.length < 2) ||
    /^\d/.test(prefix) ||
    text[from - 1] === "$"
  )
    return null;
  const code = sourceCode(parser, text, pos);
  if (code === null) return null;
  const locals = declarations(code, pos);
  const tail = text.slice(pos);
  const to = pos + tail.match(/^\w*/)[0].length;
  const existingCall = /^\s*\(/.test(text.slice(to));
  const types = api.types.filter((type) => !type.name.startsWith("$"));
  let options;
  if (member) {
    const type = receiverType(code.slice(0, from - 1), locals, api);
    if (!type) return null;
    options = type.members.map((m) => apiItem(m, publicType(type.name)));
  } else {
    options = [
      ...locals.values(),
      ...types.map(({ name }) => ({
        name,
        signature: "AdaScript",
        insert: name,
        en: "AdaScript · " + name,
        ru: "AdaScript · " + name,
      })),
      ...api.functions
        .filter((fn) => !fn.name.startsWith("$"))
        .map((fn) => apiItem(fn)),
      ...[...keywords, ...annotations].map((name) => ({
        name,
        signature: "",
        insert: name,
        en: "AdaScript · " + name,
        ru: "AdaScript · " + name,
      })),
    ];
  }
  const items = [],
    seen = new Set();
  for (const entry of options) {
    if (!entry.name.startsWith(prefix) || seen.has(entry.name)) continue;
    seen.add(entry.name);
    const insert =
      existingCall && entry.insert.includes("(") ? entry.name : entry.insert;
    if (!explicit && prefix === insert && pos === to) continue;
    items.push({ ...entry, insert });
  }
  return items.length ? { from, to, index: 0, items } : null;
}
