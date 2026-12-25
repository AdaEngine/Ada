// A deliberately small grammar. No generated markup is ever parsed by a browser.
export function destination(value) {
  if (
    typeof value !== "string" ||
    value.length > 2048 ||
    !/^https:\/\//i.test(value) ||
    /[\s\\\u0000-\u001f\u007f]/.test(value)
  )
    return;
  try {
    const url = new URL(value);
    if (!url.username && !url.password && url.hostname) return url.href;
  } catch {
    /* Leave an invalid link as text. */
  }
}

const tags = new Set(
  "article section div span h1 h2 h3 h4 h5 h6 p figure figcaption img a kbd ul ol li strong b i em code br small".split(
    " ",
  ),
);
const entities = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: "\u00a0",
};
const unescapeText = (text) =>
  text.replace(/&(amp|lt|gt|quot|apos|nbsp);/g, (_, key) => entities[key]);

// Accept quoted href/src/alt only. A malformed subtree invalidates the whole
// preview so an unsupported example can always be read and copied literally.
export function previewTree(source) {
  if (!source || source.length > 16384) return;
  const stack = [{ children: [] }];
  const parts = /[^<]+|<[^<>]{1,2304}>/y;
  let offset = 0,
    count = 0;
  while (offset < source.length) {
    const raw = parts.exec(source)?.[0];
    if (!raw || ++count > 300 || stack.length > 13) return;
    offset += raw.length;
    const parent = stack.at(-1);
    if (!raw.startsWith("<")) {
      if (raw.trim() || stack.length > 1)
        parent.children.push(unescapeText(raw));
      continue;
    }
    const match = raw.match(/^<(\/?)([a-z][a-z0-9]*)([\s\S]*?)>$/i);
    if (!match) return;
    const tag = match[2].toLowerCase();
    if (!tags.has(tag)) return;
    if (match[1]) {
      if (parent.tag !== tag || match[3].trim()) return;
      stack.pop();
      continue;
    }
    const leaf = tag === "img" || tag === "br";
    const attrs = leaf ? match[3].replace(/\/\s*$/, "") : match[3];
    const node = { tag, children: [] };
    const attribute = /\s+(src|alt|href)\s*=\s*(?:"([^"]*)"|'([^']*)')/iy;
    let used = 0;
    while (used < attrs.trimEnd().length) {
      const pair = attribute.exec(attrs);
      if (!pair) return;
      used = attribute.lastIndex;
      const key = pair[1].toLowerCase();
      if (
        Object.hasOwn(node, key) ||
        !(
          (tag === "a" && key === "href") ||
          (tag === "img" && (key === "src" || key === "alt"))
        )
      )
        return;
      node[key] = unescapeText(pair[2] ?? pair[3]);
    }
    if (
      tag === "a" &&
      (!destination(node.href) || stack.some((p) => p.tag === "a"))
    )
      return;
    if (tag === "img" && (!node.src || !node.alt?.trim())) return;
    if (
      stack.some((p) =>
        [
          "p",
          "span",
          "em",
          "strong",
          "kbd",
          "code",
          "a",
          "small",
          "b",
          "i",
        ].includes(p.tag),
      ) &&
      /^(article|section|div|p|h[1-6]|figure|figcaption|ol|ul|li)$/.test(tag)
    )
      return;
    parent.children.push(node);
    if (!leaf) stack.push(node);
  }
  if (stack.length === 1 && stack[0].children.length) return stack[0].children;
}

function cells(line) {
  if (!line?.includes("|") || line.length > 8192) return;
  const result = [];
  let current = "",
    code = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === "\\" && line[i + 1] === "|") {
      current += "|";
      i++;
      continue;
    }
    if (ch === "`") code = !code;
    if (ch === "|" && !code) {
      result.push(current.trim());
      current = "";
    } else current += ch;
  }
  result.push(current.trim());
  if (!result[0]) result.shift();
  if (!result.at(-1)) result.pop();
  if (result.length && result.length <= 32) return result;
}
const list = /^ {0,3}([-+*]|\d{1,6}\.)\s+(.+)$/;
const opening = /^ {0,3}(`{3,}|~{3,})([^`]*)$/;
export function blocks(text) {
  const lines = text.replace(/\r\n?/g, "\n").split("\n"),
    result = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i++];
    if (!line.trim()) continue;
    const fence = line.match(opening);
    if (fence) {
      const start = i;
      const end = new RegExp(
        "^ {0,3}" + fence[1][0] + "{" + fence[1].length + ",}\\s*$",
      );
      while (i < lines.length && !end.test(lines[i])) i++;
      result.push({
        type:
          i < lines.length && fence[2].trim() === "ada-preview"
            ? "preview"
            : "code",
        text: lines.slice(start, i).join("\n"),
      });
      i++;
      continue;
    }
    const heading = line.match(/^ {0,3}(#{1,6})\s+(.+)$/);
    if (heading) {
      result.push({ type: "h" + heading[1].length, text: heading[2] });
      continue;
    }
    const item = line.match(list);
    if (item) {
      const ordered = item[1].endsWith("."),
        items = [item[2]];
      while (i < lines.length) {
        const next = lines[i].match(list);
        if (!next || next[1].endsWith(".") !== ordered) break;
        items.push(next[2]);
        i++;
      }
      result.push({
        type: ordered ? "ol" : "ul",
        start: ordered ? parseInt(item[1], 10) : 1,
        items,
      });
      continue;
    }
    const headers = cells(line),
      rules = headers && cells(lines[i]);
    if (
      rules &&
      rules.length === headers.length &&
      rules.every((r) => /^:?-+:?$/.test(r))
    ) {
      i++;
      const rows = [];
      while (i < lines.length) {
        const row = cells(lines[i]);
        if (!row || row.length !== headers.length || opening.test(lines[i]))
          break;
        rows.push(row);
        i++;
      }
      result.push({
        type: "table",
        headers,
        rows,
        align: rules.map((r) =>
          r.endsWith(":") ? (r.startsWith(":") ? "center" : "right") : "left",
        ),
      });
      continue;
    }
    const last = result.at(-1);
    if (last?.type === "p" && lines[i - 2]?.trim()) last.text += "\n" + line;
    else result.push({ type: "p", text: line });
  }
  return result;
}
