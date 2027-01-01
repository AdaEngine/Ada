import test from "node:test";
import assert from "node:assert/strict";
import { Document, template, file, metadata } from "../src/documents.js";
import { encode } from "../src/platform.js";
import { groupedTools, resolveGroupedCall } from "../src/ada-ai-tools.js";
import {
  changeContractPolicy,
  contractPolicy,
  scriptDraft,
  verifyDraftWrite,
} from "../src/adascript-drafts.js";
import { authorFile } from "../src/agent-tools.js";
import { projectSchemas } from "../src/project-schemas.js";

function fixture() {
  const document = new Document(template(2));
  return {
    document,
    get snapshot() {
      return this.document.snapshot;
    },
    changed() {},
    preview: {
      message: async (_, data) => ({
        revision: data.revision,
        contracts: data.contracts,
      }),
    },
  };
}

test("project contract policy persists, restores with undo and is independent of strict", async () => {
  const s = fixture();
  assert.equal(contractPolicy(s.snapshot), "auto");
  s.document.edit((snapshot) => {
    const meta = metadata(snapshot);
    meta.build.adaScriptTypeChecking = "strict";
    file(snapshot, ".ada/project.json").data = encode(JSON.stringify(meta));
  });
  for (const mode of ["project", "off", "auto"]) {
    changeContractPolicy(s, mode);
    assert.equal(contractPolicy(new Document(s.snapshot).snapshot), mode);
    assert.equal(metadata(s.snapshot).build.adaScriptTypeChecking, "strict");
  }
  s.document.undo();
  assert.equal(contractPolicy(s.snapshot), "off");
  const config = metadata(s.snapshot);
  config.build.adaScriptContracts = "auto";
  await assert.rejects(
    authorFile(s, ".ada/project.json", JSON.stringify(config)),
  );
  assert.throws(() => changeContractPolicy(s, "wrong"));
  assert.equal(contractPolicy(s.snapshot), "off");
  s.document.readOnly = true;
  assert.throws(() => changeContractPolicy(s, "project"));
});

test("read-only drafts reject stale, overlapping and invalid requests without undo changes", async () => {
  const s = fixture();
  const before = JSON.stringify(s.snapshot);
  const { revision } = await scriptDraft(s, "context", {});
  const entry = { path: "Sources/Rules.ada", content: "func play() {}" };
  for (const files of [
    [],
    [entry, entry],
    [{ ...entry, path: "Sources/../Bad.ada" }],
    [{ ...entry, content: "x".repeat(512001) }],
  ])
    await assert.rejects(scriptDraft(s, "check", { revision, files }));
  await scriptDraft(s, "check", { revision, files: [entry] });
  assert.equal(JSON.stringify(s.snapshot), before);
  assert.equal(s.document.undoStack.length, 0);
  verifyDraftWrite(s, revision);
  const first = scriptDraft(s, "check", { revision, files: [entry] });
  const pending = scriptDraft(s, "context", {});
  await assert.rejects(scriptDraft(s, "check", { revision, files: [entry] }));
  await pending;
  await assert.rejects(first);
  changeContractPolicy(s, "off");
  assert.throws(() => verifyDraftWrite(s, revision));
  await assert.rejects(scriptDraft(s, "check", { revision, files: [entry] }));
  for (let i = 0; i < 100; i++) {
    const request = scriptDraft(s, "context", {});
    changeContractPolicy(s, i % 2 ? "off" : "auto");
    await assert.rejects(request);
  }
});

test("drafts reject source filters the browser compiler cannot reproduce", async () => {
  const s = fixture();
  const meta = metadata(s.snapshot);
  meta.build.excludedFiles = ["Sources/Hidden.ada"];
  file(s.snapshot, ".ada/project.json").data = encode(JSON.stringify(meta));
  await assert.rejects(scriptDraft(s, "context", {}), /source selection/);
});

test("only the negotiated extension offers both read-only actions in planning", () => {
  for (const drafts of [true, false]) {
    const { families } = groupedTools({
      planning: true,
      vision: false,
      drafts,
    });
    for (const action of ["context", "check"]) {
      const args =
        action === "context"
          ? {}
          : {
              revision: "rev",
              files: [{ path: "Sources/Test.ada", content: "" }],
            };
      const run = () =>
        resolveGroupedCall(families, "editor_adascript", {
          action,
          arguments: args,
        });
      if (drafts) assert.equal(run().name, "editor_adascript_" + action);
      else assert.throws(run);
    }
  }
});

test("browser draft and schema requests follow the named Web build without sending run settings", async () => {
  const s = fixture();
  const requests = [];
  s.preview.message = async (_, request) => {
    requests.push(request);
    return { schemas: [], revision: request.revision };
  };
  const select = (configuration, adaScriptDefines) => {
    const meta = metadata(s.snapshot);
    meta.build.configuration = "debug";
    meta.activeBuildTargetID = "web";
    meta.buildTargets = [
      {
        id: "web",
        build: { system: "adascript", configuration, adaScriptDefines },
        run: { environment: { LOCAL_ONLY: "private-setting" } },
      },
    ];
    file(s.snapshot, ".ada/project.json").data = encode(JSON.stringify(meta));
  };
  select("release", ["DEMO"]);
  const { revision } = await scriptDraft(s, "context", {});
  const edit = {
    path: "Sources/Overlay.ada",
    content: "#if DEMO\nfunc score() {}\n#endif",
  };
  await scriptDraft(s, "check", { revision, files: [edit] });
  const first = await projectSchemas(s);
  assert.equal(first, await projectSchemas(s));
  assert.equal(requests.length, 3);
  for (const request of requests) {
    assert.deepEqual(request.scriptBuild, {
      configuration: "release",
      adaScriptDefines: ["DEMO"],
    });
    assert.ok(!JSON.stringify(request).includes("private-setting"));
  }
  select("debug", []);
  assert.throws(() => verifyDraftWrite(s, revision));
  assert.notEqual(await projectSchemas(s), first);
  assert.equal(requests.length, 4);
  assert.deepEqual(requests.at(-1).scriptBuild, {
    configuration: "debug",
    adaScriptDefines: [],
  });
});

test("draft policies and entry use the same target as its flags", async () => {
  const s = fixture();
  const meta = metadata(s.snapshot);
  meta.build.adaScriptContracts = "off";
  meta.activeBuildTargetID = "web";
  const runtime = {
    entry: { scene: "Assets/Scenes/Target.ascn" },
    plugins: { enabled: ["Demo"] },
  };
  meta.buildTargets = [
    {
      id: "web",
      runtime,
      build: {
        configuration: "release",
        adaScriptDefines: ["DEMO"],
        adaScriptTypeChecking: "strict",
        adaScriptContracts: "project",
      },
    },
  ];
  file(s.snapshot, ".ada/project.json").data = encode(JSON.stringify(meta));
  s.preview.message = async (_, data) => data;
  const draft = await scriptDraft(s, "context", {});
  assert.equal(draft.typeMode, "strict");
  assert.equal(draft.contracts, "project");
  assert.deepEqual(draft.entry, runtime.entry);
  assert.deepEqual(draft.plugins, runtime.plugins);
  assert.equal(contractPolicy(s.snapshot), "project");
  const proposed = metadata(s.snapshot);
  proposed.buildTargets[0].build.adaScriptContracts = "off";
  await assert.rejects(
    authorFile(s, ".ada/project.json", JSON.stringify(proposed)),
    /Change AdaScript contracts/,
  );
  changeContractPolicy(s, "auto");
  assert.equal(contractPolicy(s.snapshot), "auto");
  assert.equal(
    metadata(s.snapshot).buildTargets[0].build.adaScriptContracts,
    undefined,
  );
});

test("reject invalid named targets before consulting the draft or schema service", async () => {
  const s = fixture();
  let requests = 0;
  s.preview.message = async (_, data) => {
    requests++;
    return { schemas: [], revision: data.revision };
  };
  for (const other of [
    { id: "web", build: {} },
    { id: "", build: {} },
    { id: "unused", build: { adaScriptDefines: ["DEBUG"] } },
    { id: "unused", build: { adaScriptDefines: ["bad-name"] } },
    { id: "unused", build: { adaScriptDefines: "DEMO" } },
  ]) {
    const meta = metadata(s.snapshot);
    meta.activeBuildTargetID = "web";
    meta.buildTargets = [{ id: "web", build: {} }, other];
    file(s.snapshot, ".ada/project.json").data = encode(JSON.stringify(meta));
    await assert.rejects(scriptDraft(s, "context", {}), /Invalid project/);
    await assert.rejects(projectSchemas(s), /Invalid project/);
  }
  assert.equal(requests, 0);
});
