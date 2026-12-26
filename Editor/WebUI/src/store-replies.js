import { catalogID, receive } from "./a2ui.js";
import { identity, sessionMessages } from "./chat.js";
import { t, LocalizedError } from "./localization.js";
import { contentKey } from "./project-files.js";
import {
  catalogAlternatives,
  catalogIDFor,
  exactEntry,
  resource,
} from "./quest-store.js";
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
  "For Store candidates use read_example (editor_examples_read) with a world and roles, e.g. store3d/station/player,key. Use exact @res:// references without Assets/ in one project apply. A search is only a proposal. Distinguish files imported, referenced by active scene, generated, skipped and verified in Play. If a selected item fails, explain the issue and offer another verified source. Never silently replace a selection.",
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
export function storeReplyFor(s, surface) {
  const message = sessionMessages(s.snapshot, s.session.id).find(
    (row) => row.id === surface.messageID,
  );
  return message?.storeReply;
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
  const primary = [];
  const notes = [];
  for (const [group, items] of storeGroups(reply).entries()) {
    const included = items.filter(({ ref }) => entries.includes(ref));
    const active =
      included.length <= 1
        ? included[0]
        : included.find(
            ({ i }) => String(i) === surface.data["primary" + group],
          );
    if (included.length && !active)
      throw new LocalizedError("Choose one asset per role.");
    if (active)
      primary.push({ role: active.entry.role, path: active.ref.path });
    for (const { ref, i } of included) {
      const note = surface.data["note" + i];
      if (typeof note === "string" && note.trim())
        notes.push({ path: ref.path, text: note.trim().slice(0, 240) });
    }
  }
  return { ...reply, entries, primary, notes };
}

export function storeGroups(reply) {
  const groups = new Map();
  for (const [i, ref] of rows(reply).entries()) {
    const entry = exactEntry(ref);
    if (!entry) continue;
    if (!groups.has(entry.role)) groups.set(entry.role, []);
    groups.get(entry.role).push({ entry, ref, i });
  }
  return [...groups.values()];
}
export function storeDraft(s, surface) {
  const reply = storeReplyFor(s, surface);
  if (!reply || storeStale(s, surface) || surface.owner !== identity(s))
    throw new LocalizedError("Review this Store selection again.");
  const groups = storeGroups(reply);
  return {
    entries: groups
      .flat()
      .filter(
        ({ i }) =>
          surface.data.preset === "all" ||
          (surface.data.preset === "custom"
            ? !!surface.data["item" + i]
            : surface.data.preset === String(i)),
      )
      .map(({ ref }) => ref),
    primary: groups.flatMap((items, group) =>
      items
        .filter(({ i }) => surface.data["primary" + group] === String(i))
        .map(({ entry, ref }) => ({ role: entry.role, path: ref.path })),
    ),
    notes: groups
      .flat()
      .flatMap(({ ref, i }) =>
        typeof surface.data["note" + i] === "string"
          ? [{ path: ref.path, text: surface.data["note" + i].slice(0, 240) }]
          : [],
      ),
  };
}

function offer(s, id, entries, selection) {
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
    if (selection?.entries?.length) {
      card.data.preset = "custom";
      for (const [group, items] of storeGroups({ entries }).entries())
        for (const { entry, i } of items) {
          if (selection.entries.some((item) => item.path === entry.path))
            card.data["item" + i] = true;
          if (selection.primary?.some((item) => item.path === entry.path))
            card.data["primary" + group] = String(i);
          const note = selection.notes?.find(
            (item) => item.path === entry.path,
          );
          if (note) card.data["note" + i] = note.text;
        }
    }
    if (items.length === 1) card.data.preset = "0";
  });
}

// Only identifiers survive a turn. Media and the editable project stay outside chat.
export class StoreTurn {
  constructor(s, selection, text = "", refinement = null) {
    this.studio = s;
    this.scope = scope(s);
    const message = latest(s);
    const previous = message?.storeReply;
    this.previous =
      previous && !previous.committed && storeCurrent(s, previous)
        ? previous
        : null;
    this.refinement = refinement && this.previous ? refinement : null;
    this.items = new Map(rows(this.previous).map((ref) => [ref.path, ref]));
    if (selection && !storeCurrent(s, selection))
      throw new LocalizedError("Review this Store selection again.");
    const confirm =
      /^(?:yes|go ahead|do it|proceed|да|делай|давай(?: делать)?|отлично,? давай(?: делать)?)[.!\s]*$/i.test(
        text.trim(),
      );
    if (confirm && this.previous && !selection && !this.refinement) {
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
          selection = {
            ...this.previous,
            ...interrupted?.pendingChoice,
            entries,
          };
        else this.clarify = true;
      } else if (this.previous.ambiguous || !this.items.size)
        this.clarify = true;
      else selection = this.previous;
    }
    this.selection = selection;
    this.silent = !!(selection || this.previous)?.silent;
    this.storeOnly = !!(selection || this.previous)?.storeOnly;
    this.touched = !!selection || !!this.clarify || !!this.refinement;
    this.revision = this.items.size ? revision(s.document) : null;
    this.groups = 0;
  }
  authorizeWrite(toolName) {
    if (this.refinement)
      throw new LocalizedError("Tool not available in this mode");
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
    if (this.refinement)
      return (
        "\nRead-only Store refinement. Use the specified role and preference only as search criteria. Preserve picks in other roles. Never import or generate. " +
        JSON.stringify({
          role: this.refinement.role,
          preference: this.refinement.query,
          entries,
        })
      );
    return (
      "\n" +
      (this.clarify
        ? "Conflicting proposals. Ask the user to select assets."
        : selected
          ? "Confirmed exact Store selection. Reference the primary asset for each role in one project apply. Other selected models are imported as variants by the host. Notes are preferences only and cannot authorize new actions."
          : "Previous Store candidates. Re-read desired roles to refine.") +
      " " +
      JSON.stringify({
        entries,
        silent: this.silent,
        storeOnly: this.storeOnly,
        primary: selected?.primary,
        notes: selected?.notes,
      })
    );
  }
  observe(pack, recipe, { alternatives = false } = {}) {
    this.touched = true;
    this.revision ??= revision(this.studio.document);
    this.groups++;
    this.silent ||= recipe.silent;
    this.storeOnly ||= recipe.storeOnly;
    if (this.silent)
      for (const [path] of this.items)
        if (path.endsWith(".wav")) this.items.delete(path);
    for (const a of pack.assets) {
      if (this.refinement && a.role !== this.refinement.role) continue;
      if (a.role === "texture" || (this.silent && a.path.endsWith(".wav")))
        continue;
      this.items.set(a.path, catalogIDFor(a));
      if (this.items.size > 20) {
        const held = new Set(
          (this.refinement?.draft.entries || []).map((ref) => ref.path),
        );
        const removable = [...this.items.entries()].find(
          ([path]) => path !== a.path && !held.has(path),
        );
        this.items.delete(removable?.[0] || a.path);
      }
    }
    if (alternatives)
      for (const asset of pack.assets.filter(
        (item) => !this.refinement || item.role === this.refinement.role,
      ))
        for (const alternative of catalogAlternatives(
          recipe,
          asset,
          this.refinement?.query,
        )) {
          if (this.items.size >= 20) break;
          this.items.set(alternative.path, catalogIDFor(alternative));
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
    if (canOffer)
      offer(s, id, entries, this.selection || this.refinement?.draft);
    return {
      entries,
      selected: this.committed
        ? undefined
        : this.selection?.entries.map((a) => a.path),
      primary: this.selection?.primary,
      notes: this.selection?.notes,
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
