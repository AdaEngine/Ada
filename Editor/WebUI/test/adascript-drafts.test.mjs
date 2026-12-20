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
