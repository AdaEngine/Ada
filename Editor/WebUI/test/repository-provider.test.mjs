import assert from "node:assert/strict";
import { test } from "node:test";

import { template, textFile } from "../src/documents.js";
import {
  GitHubRepository,
  projectFolder,
  repositoryAddress,
} from "../src/github-repository.js";
import {
  repositoryChanges,
  RepositoryWorkspace,
} from "../src/repository-workspace.js";

const sha = (value) => value.repeat(40);
const repo = {
  id: 7,
  name: "orbit",
  owner: "demo",
  url: "https://github.com/demo/orbit",
  defaultBranch: "main",
  writable: true,
};
const scene = template(3);
const edited = {
  ...scene,
  files: [...scene.files, textFile("Docs/Changes.md", "local draft")],
};
const bases = { main: sha("a"), "feature/lights": sha("b") };

function github(handler) {
  const calls = [];
  const provider = new GitHubRepository({
    access: () => ({ identity: "42", token: "fixture" }),
    fetcher: async (target, options) => {
      const url = new URL(target);
      assert.equal(url.origin, "https://api.github.com");
      assert.equal(options.credentials, "omit");
      assert.equal(options.redirect, "error");
      assert.equal(options.headers.Authorization, "Bearer fixture");
      const body = options.body ? JSON.parse(options.body) : null;
      calls.push({ path: url.pathname, method: options.method, body });
      return Response.json(await handler(url, options.method, body));
    },
  });
  return { calls, provider };
}

test("GitHub fetches the selected nested project at one revision and ignores unrelated files", async () => {
  const folders = ["Sources", "Assets", ".ada"];
  const fileShas = new Map(
    scene.files.map((file, index) => [
      (index + 16).toString(16).padStart(40, "0"),
      file,
    ]),
  );
  const trees = new Map([
    [
      sha("c"),
      [
        { path: "games", type: "tree", sha: sha("d") },
        { path: "vendor", type: "tree", sha: sha("f") },
      ],
    ],
    [sha("d"), [{ path: "orbit", type: "tree", sha: sha("e") }]],
    [
      sha("e"),
      folders.map((path, index) => ({
        path,
        type: "tree",
        sha: sha(String(index + 1)),
      })),
    ],
  ]);
  const ids = new Map(folders.map((name, i) => [name, sha(String(i + 1))]));
  for (const [hash, file] of fileShas) {
    const parts = file.path.split("/");
    let folder = parts.shift();
    if (!ids.has(folder)) continue;
    while (parts.length > 1) {
      const leaf = parts.shift();
      const parent = ids.get(folder);
      folder += "/" + leaf;
      if (!ids.has(folder)) {
        const child = String(ids.size + 1).padStart(40, "0");
        ids.set(folder, child);
        trees.set(parent, [
          ...(trees.get(parent) ?? []),
          { path: leaf, type: "tree", sha: child },
        ]);
      }
    }
    const parent = ids.get(folder);
    const size = Buffer.from(file.data, "base64").length;
    trees.set(parent, [
      ...(trees.get(parent) ?? []),
      { path: parts[0], type: "blob", mode: "100644", sha: hash, size },
    ]);
  }
  const { calls, provider } = github((url) => {
    const tail = url.pathname.split("/").at(-1);
    if (url.pathname.endsWith("/git/ref/heads/feature/lights"))
      return { object: { sha: bases["feature/lights"] } };
    if (url.pathname.endsWith("/git/commits/" + bases["feature/lights"]))
      return { tree: { sha: sha("c") } };
    if (url.pathname.includes("/git/trees/") && trees.has(tail))
      return { tree: trees.get(tail) };
    if (url.pathname.includes("/git/blobs/") && fileShas.has(tail)) {
      const file = fileShas.get(tail);
      return {
        encoding: "base64",
        size: Buffer.from(file.data, "base64").length,
        content: file.data,
      };
    }
    assert.fail("Unexpected GitHub request " + url.pathname);
  });
  const head = await provider.head(repo, "feature/lights");
  const project = await provider.snapshot(repo, head, "games/orbit");
  assert.equal(head, bases["feature/lights"]);
  assert.ok(project.files.some(({ path }) => path.endsWith(".ascn")));
  assert.ok(
    project.files.includes(
      project.files.find(({ path }) => path === ".ada/project.json"),
    ),
  );
  assert.ok(calls.every(({ path }) => !path.endsWith(sha("f"))));
});

test("paths are confined to GitHub and portable project folders", () => {
  assert.deepEqual(repositoryAddress("https://github.com/demo/orbit.git"), {
    name: "orbit",
    owner: "demo",
    url: "https://github.com/demo/orbit",
  });
  assert.throws(() =>
    repositoryAddress("https://github.com.example/demo/orbit"),
  );
  assert.throws(() =>
    repositoryAddress("https://secret@github.com/demo/orbit"),
  );
  assert.throws(() => projectFolder("games/../.github"));
});

test("commit includes only selected project file operations with an expected head", async () => {
  const { provider } = github((url, method, body) => {
    assert.equal(url.pathname, "/graphql");
    assert.equal(method, "POST");
    assert.deepEqual(body.variables.input, {
      branch: {
        repositoryNameWithOwner: "demo/orbit",
        branchName: "feature/lights",
      },
      expectedHeadOid: bases["feature/lights"],
      message: { headline: "Edit scene" },
      fileChanges: {
        additions: [
          {
            path: "games/orbit/Docs/Changes.md",
            contents: edited.files.at(-1).data,
          },
        ],
        deletions: [],
      },
    });
    return { data: { createCommitOnBranch: { commit: { oid: sha("c") } } } };
  });
  assert.equal(
    await provider.commit(
      repo,
      "feature/lights",
      bases["feature/lights"],
      "Edit scene",
      repositoryChanges(scene, edited),
      "games/orbit",
    ),
    sha("c"),
  );
});

test("a lost PR response is recovered via the exact head/base without a second create", async () => {
  let created = 0;
  let request;
  const { provider } = github((url, method, body) => {
    assert.ok(url.pathname.endsWith("/pulls"));
    if (method === "POST") {
      assert.deepEqual(body, {
        head: "feature/lights",
        base: "main",
        title: "Test",
        body: "",
        draft: true,
      });
      created++;
      request = {
        number: 12,
        head: { repo: { id: repo.id }, ref: "feature/lights" },
        base: { ref: "main" },
      };
      throw new Error("response dropped");
    }
    assert.equal(url.searchParams.get("head"), "demo:feature/lights");
    return request ? [request] : [];
  });
  const expected = { number: 12, url: repo.url + "/pull/12" };
  assert.deepEqual(
    await provider.pullRequest(repo, "feature/lights", "main", "Test", ""),
    expected,
  );
  assert.deepEqual(
    await provider.pullRequest(repo, "feature/lights", "main", "Test", ""),
    expected,
  );
  assert.equal(created, 1);
});

function workspace() {
  const remote = { ...bases };
  const draftRecords = new Map();
  const provider = {
    identity: () => "42",
    head: async (_, name) => remote[name],
    snapshot: async () => structuredClone(scene),
    commitInfo: async () => ({
      message: "Other edit",
      parents: [{ sha: sha("1") }],
    }),
    commit: () => assert.fail("A stale draft must not be sent"),
  };
  const studio = {
    emit() {},
    install(record, snapshot, current) {
      this.repository.current = current;
      this.workspace = record;
      this.savedGeneration = 0;
      this.document = { generation: 0, snapshot };
    },
    get snapshot() {
      return this.document?.snapshot;
    },
    save() {
      return this.repository.save();
    },
  };
  studio.repository = new RepositoryWorkspace(studio, {
    provider,
    drafts: {
      list: async (key) =>
        draftRecords.has(key) ? [draftRecords.get(key)] : [],
      save: async (key, _, draft) => {
        if (!draft) return draftRecords.delete(key) && null;
        const value = { ...draft, id: key, stamp: "fixture" };
        draftRecords.set(key, value);
        return value;
      },
    },
  });
  return { studio, remote, draftRecords, repository: studio.repository };
}

test("switching branches keeps each draft and refuses to publish a stale one", async () => {
  const { repository, studio, remote } = workspace();
  const first = await repository.load(
    { repo, branches: Object.keys(bases) },
    "main",
    "",
  );
  repository.install(first);
  studio.document.snapshot = edited;
  studio.document.generation++;
  await repository.switchBranch("feature/lights");
  assert.equal(studio.repository.changes.length, 0);
  remote.main = sha("d");
  const download = repository.provider.snapshot;
  repository.provider.snapshot = (repo, revision) => {
    if (revision === remote.main)
      assert.fail("A stale draft does not require the new branch's files");
    return download(repo, revision);
  };
  await repository.switchBranch("main");
  assert.deepEqual(
    studio.repository.changes.map(({ path }) => path),
    ["Docs/Changes.md"],
  );
  await assert.rejects(
    repository.commit("Edit scene", repository.changes),
    /branch changed on GitHub/,
  );
  assert.deepEqual(studio.snapshot, edited);
});

test("branch switching drains edits made during the final browser draft write", async () => {
  const { repository, studio, draftRecords } = workspace();
  const first = await repository.load(
    { repo, branches: Object.keys(bases) },
    "main",
    "",
  );
  repository.install(first);
  let releaseLoad, markLoad, releaseWrite, markWrite;
  const loading = new Promise((resolve) => {
    markLoad = resolve;
  });
  const writing = new Promise((resolve) => {
    markWrite = resolve;
  });
  const originalSnapshot = repository.provider.snapshot;
  repository.provider.snapshot = async (...args) => {
    markLoad();
    await new Promise((resolve) => {
      releaseLoad = resolve;
    });
    return originalSnapshot(...args);
  };
  const originalSave = repository.drafts.save;
  repository.drafts.save = async (...args) => {
    repository.drafts.save = originalSave;
    markWrite();
    await new Promise((resolve) => {
      releaseWrite = resolve;
    });
    return originalSave(...args);
  };
  const switching = repository.switchBranch("feature/lights");
  await loading;
  const document = studio.document;
  document.snapshot = edited;
  document.generation++;
  releaseLoad();
  await writing;
  document.snapshot = {
    ...edited,
    files: [...edited.files, textFile("Docs/Second.md", "last edit")],
  };
  document.generation++;
  const queued = repository.save(document);
  releaseWrite();
  await switching;
  await queued;
  assert.ok(
    draftRecords
      .get(first.key)
      .snapshot.files.some((file) => file.path === "Docs/Second.md"),
  );
});
