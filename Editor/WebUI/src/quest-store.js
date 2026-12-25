import index from "../assets/quest/store-index.json" with { type: "json" };
import { base64, decode } from "./platform.js";
import { file, scenePath, textFile } from "./documents.js";
import { LocalizedError } from "./localization.js";

const categories = {
  forest: ["tree", "tall_tree", "foliage", "forest_floor", "footbridge"],
  ice: ["ice_crystal", "snow_bank", "tree", "ground"],
  lava: ["volcanic_rock", "crystal"],
  roofs: ["roof_1", "roof_2", "roof_3"],
  ruins: ["columns", "rubble"],
  station: ["deck", "railing", "control_console"],
};
const symbols = {
  forest: "star",
  ice: "power",
  lava: "target",
  roofs: "save",
  station: "signal",
  ruins: "warning",
};

export function storeGuide() {
  const roles = [...new Set(index.assets.map((a) => a.role))].filter(
    (role) => role !== "texture",
  );
  return (
    "Ada Asset Store first. Before building, infer what players see, hear and do from the brief. " +
    "Choose roles by purpose, theme and style. Inspect the CC0 snapshot, assemble a coherent pack, reuse or adapt matches, then generate only gaps. " +
    "Honor creator constraints, +silent and Store-only (+store). Report sources, adaptations and gaps. A failed search is inconclusive. Roles: " +
    roles.join(", ") +
    "."
  );
}

export function inspectRoles(id) {
  const [base, ...flags] = id.split("+");
  if (flags.some((f) => !["store", "silent"].includes(f)) || flags.length > 2)
    throw new LocalizedError("Unknown example ID");
  const parts = base.split("/");
  if (
    parts.length !== 3 ||
    !Object.hasOwn(categories, parts[1]) ||
    !/^[a-z0-9_]{1,40}(,[a-z0-9_]{1,40}){0,19}$/.test(parts[2])
  )
    throw new LocalizedError("Unknown example ID");
  const silent = flags.includes("silent");
  const roles = [...new Set(parts[2].split(","))].filter(
    (role) =>
      !silent ||
      !index.assets.some((e) => e.role === role && e.path.endsWith(".wav")),
  );
  return { world: parts[1], roles, silent, storeOnly: flags.includes("store") };
}

function needs(recipe) {
  const { mode, world, key, roles, silent, checkpoint } = recipe;
  if (roles) return roles;
  const list = ["player", ...categories[world], "hud_trophy", "hud_return"];
  if (mode === "collect")
    list.push(
      ...(world === "ice"
        ? ["battery", "rocket", "launch_base"]
        : ["flying_insect_base", "beacon_tower"]),
    );
  if (mode === "parkour") {
    list.push(world === "roofs" ? "helipad" : "finish_flag");
    if (world === "lava") list.push("platform");
    if (checkpoint) list.push("checkpoint_lights");
  }
  if (mode === "escape") {
    list.push(
      ...(world === "station"
        ? ["chaser", "escape_craft", "exit_lights"]
        : ["guardian_body", "animated_gate"]),
    );
    if (key) list.push("key", "hud_locked", "hud_unlocked");
  }
  if (!key)
    list.push("hud_" + (world === "station" ? "warning" : symbols[world]));
  list.push(
    world === "ice" || world === "ruins"
      ? "fx_smoke_02"
      : world === "lava"
        ? "fx_spark_01"
        : world === "station"
          ? "fx_circle_03"
          : "fx_light_01",
  );
  if (!silent) {
    list.push("score", "contact", "resolution", "jump");
    if (mode !== "collect") list.push("fall");
    if (mode === "collect" || key || checkpoint) list.push("interaction");
    if (mode === "escape" && world !== "station") list.push("gate_sound");
  }
  return list;
}

function choices(recipe, role) {
  const all = index.assets.filter(
    (a) => a.role === role && a.role !== "texture",
  );
  const preferred = all.filter((a) => a.worlds.includes(recipe.world));
  // Do not transplant a sci-fi score or frosted pines into a different biome.
  if (["score", "tree"].includes(role) && !recipe.roles) return preferred;
  return [...preferred, ...all.filter((a) => !preferred.includes(a))];
}
export function selectPack(recipe) {
  const assets = [],
    gaps = [];
  for (const role of needs(recipe)) {
    const entry = choices(recipe, role)[0];
    if (!entry) gaps.push(role);
    else
      assets.push({
        role,
        title: entry.title,
        path: entry.path,
        license: entry.license,
        clips: entry.clips,
        dependencies: entry.dependencies,
        adaptation: entry.adaptation,
        storeID: entry.storeID,
        author: entry.author,
        version: entry.version,
        member: entry.member,
      });
  }
  return { source: index.catalog, snapshot: index.captured, assets, gaps };
}

const hex = (bytes) =>
  bytes.map((n) => n.toString(16).padStart(2, "0")).join("");

export function catalogEntry(path) {
  return index.assets.find(
    (entry) => entry.path === path && entry.role !== "texture",
  );
}
export function readCatalogMedia(entry, signal) {
  if (catalogEntry(entry.path) !== entry)
    throw new LocalizedError("Unknown example ID");
  return verifiedBytes(
    entry,
    AbortSignal.any([signal, AbortSignal.timeout(12000)]),
    fetch,
  );
}

async function verifiedBytes(entry, signal, fetchFile) {
  const ext = entry.path.split(".").pop();
  const response = await fetchFile("./store/" + hex(entry.sha256) + "." + ext, {
    signal,
    cache: "force-cache",
    redirect: "error",
    credentials: "omit",
  });
  if (!response.ok || !response.body) throw Error("unavailable");
  const reader = response.body.getReader(),
    data = new Uint8Array(entry.size);
  let offset = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (offset + value.length > data.length) throw Error("oversize");
      data.set(value, offset);
      offset += value.length;
    }
  } finally {
    await reader.cancel();
  }
  const hash = await crypto.subtle.digest("SHA-256", data);
  const digest = new Uint8Array(hash);
  if (
    offset !== entry.size ||
    !digest.every((byte, i) => byte === entry.sha256[i])
  )
    throw Error("invalid");
  return base64(data);
}

export async function loadPack(recipe, signal, fetchFile = fetch) {
  signal.throwIfAborted();
  const failures = [],
    gaps = [],
    pending = new Map();
  const budget = AbortSignal.any([signal, AbortSignal.timeout(12000)]);
  const read = (entry) => {
    if (!pending.has(entry.path))
      pending.set(entry.path, verifiedBytes(entry, budget, fetchFile));
    return pending.get(entry.path);
  };
  const rows = await Promise.all(
    needs(recipe).map(async (role) => {
      for (const e of choices(recipe, role)) {
        try {
          const entries = [
            e,
            ...(e.dependencies || []).map((path) =>
              index.assets.find((d) => d.path === path),
            ),
          ];
          return await Promise.all(
            entries.map(async (a) => ({ ...a, data: await read(a) })),
          );
        } catch (error) {
          signal.throwIfAborted();
          failures.push({
            role,
            storeID: e.storeID,
            reason:
              error.message === "invalid"
                ? "invalid bytes"
                : "unavailable file or dependency",
          });
        }
      }
      gaps.push(role);
      return [];
    }),
  );
  signal.throwIfAborted();
  if (recipe.storeOnly && gaps.length)
    throw new LocalizedError("Agent resources unavailable");
  const assets = [...new Map(rows.flat().map((a) => [a.path, a])).values()];
  gaps.sort();
  return {
    assets,
    failures,
    gaps,
    silent: recipe.silent,
    byRole: Object.fromEntries(assets.map((a) => [a.role, a])),
  };
}

export function catalogIDFor(entry) {
  return { path: entry.path, hash: hex(entry.sha256) };
}

export function exactEntry(ref) {
  const entry = catalogEntry(ref?.path);
  if (entry && hex(entry.sha256) === ref.hash) return entry;
}

// A confirmed choice is exact. Do not retry with a different rig or substitute.
export async function selectedPack(choice, signal, fetchFile = fetch) {
  if (
    !Array.isArray(choice.entries) ||
    !choice.entries.length ||
    choice.entries.length > 20
  )
    throw new LocalizedError("Unknown example ID");
  const files = new Map(),
    roles = new Set();
  for (const ref of choice.entries) {
    const entry = exactEntry(ref);
    if (
      !entry ||
      roles.has(entry.role) ||
      (choice.silent && entry.path.endsWith(".wav"))
    )
      throw new LocalizedError("Review this Store selection again.");
    roles.add(entry.role);
    files.set(entry.path, entry);
    for (const path of entry.dependencies || []) {
      const dep = index.assets.find((e) => e.path === path);
      if (!dep) throw new LocalizedError("Review this Store selection again.");
      files.set(path, dep);
    }
  }
  const budget = AbortSignal.any([signal, AbortSignal.timeout(12000)]);
  const assets = await Promise.all(
    [...files.values()].map(async (entry) => {
      try {
        return {
          ...entry,
          data: await verifiedBytes(entry, budget, fetchFile),
        };
      } catch {
        signal.throwIfAborted();
        throw new LocalizedError(
          "Could not verify {0}. Retry or choose another asset.",
          entry.title,
        );
      }
    }),
  );
  return {
    assets,
    byRole: Object.fromEntries(assets.map((a) => [a.role, a])),
    gaps: [],
    failures: [],
    silent: !!choice.silent,
  };
}

export const resource = (entry) => "@res://" + entry.path.slice(7);

export function attachPack(snapshot, pack) {
  const refs = new Set();
  const activeRefs = new Set(),
    active = scenePath(snapshot);
  const scan = (value, current) => {
    if (typeof value === "string" && value.startsWith("@res://")) {
      refs.add(value);
      if (current) activeRefs.add(value);
    } else if (value && typeof value === "object")
      for (const field of Object.values(value)) scan(field, current);
  };
  for (const f of snapshot.files) {
    if (/\.(ascn|ui)$/.test(f.path))
      scan(JSON.parse(decode(f.data)), f.path === active);
    if (f.path.endsWith(".ada"))
      for (const match of decode(f.data).matchAll(/"(@res:\/\/[^"\n]+)"/g))
        refs.add(match[1]);
  }
  const direct = pack.assets.filter(
    (a) => a.role !== "texture" && refs.has(resource(a)),
  );
  const used = pack.assets.filter(
    (a) =>
      direct.includes(a) ||
      direct.some((d) => d.dependencies?.includes(a.path)),
  );
  if (used.length !== pack.assets.length)
    throw new LocalizedError(
      "Missing Store references for {0}. Add them or narrow the selection.",
      pack.assets
        .filter((a) => !used.includes(a))
        .map((a) => a.role)
        .join(", "),
    );
  const assets = [];
  for (const { data, worlds, bounds, ...entry } of used) {
    const adaptation =
      entry.adaptation ||
      (!pack.fallbacks
        ? "Referenced by project"
        : entry.role === "player"
          ? "Mapped rig clips and fitted scale to the player"
          : bounds
            ? "Placed and scaled in scene"
            : "Used as supplied");
    const existing = snapshot.files.find(
      (f) => f.path.toLowerCase() === entry.path.toLowerCase(),
    );
    if (existing && (existing.data !== data || existing.path !== entry.path))
      throw new LocalizedError("Destination exists");
    if (!existing) snapshot.files.push({ path: entry.path, data });
    assets.push({
      ...entry,
      sha256: hex(entry.sha256),
      adaptation,
      listing: "https://store.adaengine.org/store/assets/" + entry.storeID,
    });
  }
  const generated = pack.generated || [];
  for (const item of generated) {
    if (!refs.has(resource(item)) || file(snapshot, item.path))
      throw new LocalizedError("Invalid project transaction");
    snapshot.files.push({ path: item.path, data: item.data });
  }
  const report = {
    source: index.catalog,
    snapshot: index.captured,
    assets,
    gaps: pack.gaps,
    failures: pack.failures,
    generated: [
      ...(pack.fallbacks || []),
      ...generated.map(({ path, role }) => ({ path, role })),
    ],
    retained: pack.retained || [],
    omitted: pack.gaps.filter(
      (role) =>
        !pack.retained?.includes(role) &&
        !pack.fallbacks?.some((item) => item.role === role) &&
        !generated.some((item) => item.role === role),
    ),
    reasons: Object.fromEntries(
      pack.gaps.map((role) => [
        role,
        pack.failures.some((f) => f.role === role)
          ? "download or validation failed"
          : index.assets.some((a) => a.role === role)
            ? "no compatible match"
            : "outside snapshot",
      ]),
    ),
  };
  const path = "Docs/Store.json.txt";
  const existing = file(snapshot, path);
  if (existing) {
    const previous = JSON.parse(decode(existing.data));
    if (previous.source !== index.catalog || !Array.isArray(previous.assets))
      throw new LocalizedError("Destination exists");
    const merge = (old, added) => [...new Set([...(old || []), ...added])];
    const combined = {
      ...previous,
      ...report,
      assets: [
        ...new Map(
          [...previous.assets, ...assets].map((a) => [a.path, a]),
        ).values(),
      ],
      generated: [...(previous.generated || []), ...report.generated],
      retained: merge(previous.retained, report.retained),
      failures: [...(previous.failures || []), ...report.failures],
      reasons: { ...previous.reasons, ...report.reasons },
    };
    for (const key of ["gaps", "omitted"])
      combined[key] = merge(previous[key], report[key]).filter(
        (role) => !combined.assets.some((a) => a.role === role),
      );
    existing.data = textFile(path, JSON.stringify(combined, null, 2)).data;
  } else snapshot.files.push(textFile(path, JSON.stringify(report, null, 2)));
  return {
    credits: path,
    referenced: direct
      .filter((a) => activeRefs.has(resource(a)))
      .map((a) => a.role),
    used: assets.map((a) => a.role),
    generated: report.generated,
    retained: report.retained,
    omitted: report.omitted,
    reasons: report.reasons,
    gaps: pack.gaps,
    failures: pack.failures,
  };
}

export async function prepareSelection(turn, studio, signal) {
  const example = turn.example;
  if (!example?.recipe.roles) throw new LocalizedError("Unknown example ID");
  const pack = (example.pack ??= await loadPack(example.recipe, signal));
  signal.throwIfAborted();
  if (
    studio.document !== turn.document ||
    turn.document.contentGeneration !== turn.generation
  )
    throw new LocalizedError("Project changed");
  return pack;
}
