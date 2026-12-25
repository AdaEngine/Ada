import { catalogID, receive } from "./a2ui.js";
import { identity, sessionMessages } from "./chat.js";
import { t, LocalizedError } from "./localization.js";
import { contentKey } from "./project-files.js";
import { catalogIDFor, exactEntry, resource } from "./quest-store.js";
export { selectedPack } from "./quest-store.js";

function form(id, components) {
  return [
    {
      version: "v0.9.1",
      createSurface: { surfaceId: id, catalogId: catalogID },
    },
    {
      version: "v0.9.1",
      updateComponents: {
        surfaceId: id,
        components: [
          {
            id: "root",
            component: "Column",
            children: components.map((c) => c.id),
          },
          ...components,
        ],
      },
    },
  ];
}
const picker = (label, options) => ({
  id: "pick",
  component: "ChoicePicker",
  label,
  value: { path: "/preset" },
  options,
});
const button = (text, name) => ({
  id: "send",
  component: "Button",
  text,
  action: { event: { name, context: { choice: { path: "/preset" } } } },
});
const example = form("setting-1", [
  picker("Setting", [
    { label: "Forest", value: "forest" },
    { label: "Station", value: "station" },
  ]),
  {
    ...button("Continue", "choose.setting"),
    checks: [
      {
        condition: { call: "required", args: { value: { path: "/preset" } } },
        message: "Select a setting.",
      },
    ],
  },
]);
export const replyGuide = [
  "Format replies in the creator's language. Use Markdown headings, lists, GFM tables for controls, inline code for keys, and descriptive HTTPS links. For a useful visual layout include a fenced ada-preview block, not a plain HTML code sample. Only use actual local image paths from project files or attachments, or store: followed by the exact Assets/Store path from an examples read. Never invent images, authors, URLs or evidence. No CSS, scripts or external image requests.",
  "```ada-preview",
  '<figure><img src="Assets/map.png" alt="Level map"><figcaption>Route to the gate · <kbd>Space</kbd></figcaption></figure>',
  "```",
  "For meaningful decisions use a fenced A2UI v0.9.1 form like this with a fresh surfaceId. End the response after it. Use the existing chat UI skill for complex forms. Do not ask again for already authorized work. The host offers Store selection if no form is present.",
  "```a2ui",
  ...example.map((x) => JSON.stringify(x)),
  "```",
  "For Store candidates use read_example (editor_examples_read) with store3d/WORLD/role1,role2. Use exact @res:// references without Assets/ in one project apply. A search is only a proposal. Distinguish files imported, referenced by active scene, generated, skipped and verified in Play. If a selected item fails, explain the issue and offer another verified source. Never silently replace a selection.",
].join("\n");

const stamps = new WeakMap();
function revision(doc) {
  const previous = stamps.get(doc);
  if (previous && previous.generation === doc.contentGeneration)
    return previous.value;
  const value = contentKey(
    JSON.stringify(doc.snapshot.files.map((f) => [f.path, contentKey(f.data)])),
  );
  stamps.set(doc, { generation: doc.contentGeneration, value });
  return value;
}
const scope = (s) =>
  JSON.stringify([s.workspace?.id, s.account?.id, s.session.id, identity(s)]);
const rows = (reply) =>
  Array.isArray(reply?.entries) && reply.entries.length <= 20
    ? reply.entries
    : [];
export function storeTitle(entry) {
  return (
    {
      control_console: t("Control terminal"),
      animated_gate: t("Animated gate"),
      guardian_body: t("Stone golem"),
    }[entry.role] || entry.title
  );
}
export function storeCurrent(s, reply) {
  return (
    !!reply &&
    scope(s) === reply.scope &&
    revision(s.document) === reply.revision &&
    rows(reply).every((ref) => exactEntry(ref))
  );
}
function latest(s) {
  return sessionMessages(s.snapshot, s.session.id).findLast(
    (m) => m.role === "assistant" && m.storeReply,
  );
}

export function storeStale(s, surface) {
  if (!surface.storeChoice) return false;
  const message = latest(s);
  return (
    message?.id !== surface.messageID || !storeCurrent(s, message.storeReply)
  );
}

export function storeChoice(s, surface) {
  if (
    !surface.storeChoice ||
    storeStale(s, surface) ||
    surface.owner !== identity(s)
  )
    throw new LocalizedError("Review this Store selection again.");
  const reply = latest(s).storeReply;
  const preset = surface.data.preset;
  const entries = rows(reply).filter(
    (_, i) =>
      preset === "all" ||
      preset === String(i) ||
      (preset === "custom" && surface.data["item" + i] === true),
  );
  if (!entries.length) throw new LocalizedError("Select at least one asset.");
  if (
    new Set(entries.map((ref) => exactEntry(ref).role)).size !== entries.length
  )
    throw new LocalizedError("Choose one asset per role.");
  return { ...reply, entries };
}

function offer(s, id, entries) {
  const items = entries.map(exactEntry);
  const choices = items.map((entry, i) => ({
    label: storeTitle(entry),
    value: String(i),
  }));
  if (items.length > 1) {
    if (new Set(items.map((a) => a.role)).size === items.length)
      choices.unshift({
        label: t("All {0} assets", items.length),
        value: "all",
      });
    choices.unshift({ label: t("Choose individually"), value: "custom" });
  }
  const components = [
    picker(t("Store selection"), choices),
    ...items.map((entry, i) => ({
      id: "item" + i,
      component: "Toggle",
      label: storeTitle(entry),
      value: { path: "/item" + i },
    })),
    button(t("Send selection"), "store.select"),
  ];
  const owner = identity(s),
    sessionID = s.session.id;
  s.updateChat((c) => {
    if (
      c.surfaces.some(
        (r) =>
          (r.messageID === id || r.status === "receiving") &&
          r.sessionID === sessionID &&
          r.owner === owner &&
          r.components.root &&
          !r.error,
      )
    )
      return;
    const mine = c.surfaces.filter(
      (r) => r.sessionID === sessionID && r.owner === owner,
    );
    if (mine.length >= 16) {
      const expired = mine.find(
        (r) => r.storeChoice && r.status !== "submitting",
      );
      if (!expired) return;
      c.surfaces.splice(c.surfaces.indexOf(expired), 1);
    }
    for (const frame of form("store-" + crypto.randomUUID(), components))
      receive(c.surfaces, frame, { sessionID, owner, messageID: id });
    const card = c.surfaces.at(-1);
    card.storeChoice = true;
    if (items.length === 1) card.data.preset = "0";
  });
}

// Only identifiers survive a turn. Media and the editable project stay outside chat.
export class StoreTurn {
  constructor(s, selection, text = "") {
    this.studio = s;
    this.scope = scope(s);
    const message = latest(s);
    const previous = message?.storeReply;
    this.previous =
      previous && !previous.committed && storeCurrent(s, previous)
        ? previous
        : null;
    this.items = new Map(rows(this.previous).map((ref) => [ref.path, ref]));
    if (selection && !storeCurrent(s, selection))
      throw new LocalizedError("Review this Store selection again.");
    const confirm =
      /^(?:yes|go ahead|do it|proceed|да|делай|давай(?: делать)?|отлично,? давай(?: делать)?)[.!\s]*$/i.test(
        text.trim(),
      );
    if (confirm && this.previous && !selection) {
      const interrupted = s.chat.surfaces.find(
        (r) =>
          r.storeChoice &&
          r.messageID === message.id &&
          r.sessionID === s.session.id &&
          r.owner === identity(s) &&
          r.pending,
      );
      const pending = interrupted?.pending || this.previous.selected;
      if (Array.isArray(pending) && pending.length) {
        const entries = rows(this.previous).filter((a) =>
          pending.includes(a.path),
        );
        if (entries.length === pending.length)
          selection = { ...this.previous, entries };
        else this.clarify = true;
      } else if (this.previous.ambiguous || !this.items.size)
        this.clarify = true;
      else selection = this.previous;
    }
    this.selection = selection;
    this.silent = !!(selection || this.previous)?.silent;
    this.storeOnly = !!(selection || this.previous)?.storeOnly;
    this.touched = !!selection || !!this.clarify;
    this.revision = this.items.size ? revision(s.document) : null;
    this.groups = 0;
  }
  authorizeWrite(toolName) {
    if (this.clarify)
      throw new LocalizedError("Choose a Store selection before applying.");
    if (
      this.committed ||
      (this.selection && toolName !== "editor_project_apply")
    )
      throw new LocalizedError(
        "Apply the selected assets in one project edit.",
      );
  }
  get guidance() {
    const selected = this.selection;
    if (!selected && !this.previous) return "";
    const entries = rows(selected || this.previous).map((ref) => {
      const a = exactEntry(ref);
      return [a.role, resource(a)];
    });
    return (
      "\n" +
      (this.clarify
        ? "Conflicting proposals. Ask the user to select assets."
        : selected
          ? "Confirmed exact Store selection. Reference every selected asset in one project apply. Files are staged by the host."
          : "Previous Store candidates. Re-read desired roles to refine.") +
      " " +
      JSON.stringify({
        entries,
        silent: this.silent,
        storeOnly: this.storeOnly,
      })
    );
  }
  observe(pack, recipe) {
    this.touched = true;
    this.revision ??= revision(this.studio.document);
    this.groups++;
    this.silent ||= recipe.silent;
    this.storeOnly ||= recipe.storeOnly;
    if (this.silent)
      for (const [path] of this.items)
        if (path.endsWith(".wav")) this.items.delete(path);
    for (const a of pack.assets) {
      if (a.role === "texture" || (this.silent && a.path.endsWith(".wav")))
        continue;
      this.items.set(a.path, catalogIDFor(a));
      if (this.items.size > 20)
        this.items.delete(this.items.keys().next().value);
    }
    this.missing = [...new Set([...(this.missing || []), ...pack.gaps])].slice(
      -20,
    );
  }
  applied(report, pack) {
    this.committed = true;
    this.touched = true;
    this.report = report;
    this.appliedPaths = pack.assets.map((a) => a.path);
  }
  finish(id) {
    if (!this.touched || scope(this.studio) !== this.scope) return;
    const s = this.studio;
    const entries = [...this.items.values()];
    const canOffer =
      !this.committed &&
      entries.length &&
      this.revision === revision(s.document);
    if (canOffer) offer(s, id, entries);
    return {
      entries,
      selected: this.committed
        ? undefined
        : this.selection?.entries.map((a) => a.path),
      scope: this.scope,
      revision: this.committed ? revision(s.document) : this.revision,
      silent: this.silent,
      storeOnly: this.storeOnly,
      committed: this.committed,
      ambiguous:
        this.groups > 1 || this.clarify || (!!this.previous && this.groups > 0),
      missing: this.missing,
      imported: this.appliedPaths,
      referenced: this.report?.referenced,
      generated: this.report?.generated?.map((a) => a.role).slice(0, 20),
    };
  }
}
