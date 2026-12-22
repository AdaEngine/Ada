import test from "node:test";
import assert from "node:assert/strict";
import { EditorState } from "@codemirror/state";
import { adaScript } from "../src/adascript.js";
import { activeSuggestions, completionExtension } from "../src/completion.js";
import contract from "../assets/agent-contract.json" with { type: "json" };

function complete(text, explicit = false, position = text.length) {
  const state = EditorState.create({ doc: text, extensions: [adaScript] });
  const [provider] = state.languageDataAt("studioSuggestions", position);
  return provider?.(text, position, explicit, contract.api) ?? null;
}
const names = (...args) =>
  complete(...args)?.items.map((item) => item.name) ?? [];

test("AdaScript editor suggests Math.clamp with the current API signature", () => {
  const menu = complete("Math.cl");
  assert.deepEqual(names("Math.cl"), ["clamp"]);
  assert.deepEqual([menu.from, menu.to], [5, 7]);
  assert.equal(menu.items[0].insert, "clamp()");
  assert.match(menu.items[0].signature, /Float.*Float.*Float.*Float/);
  assert.equal(
    complete("Math.clamp(value,0,1)", false, 7).items[0].insert,
    "clamp",
  );
  assert.ok(names("Input.").includes("isActionPressed"));
  assert.ok(!names("Input.").includes("clamp"));
  assert.deepEqual(names("unknown."), []);
  assert.deepEqual(names("other.Math."), []);
  assert.deepEqual(names("1."), []);
});

test("current source declarations, known types and annotations are available", () => {
  assert.ok(
    names("@res var input: Input;\ninput.is").includes("isActionPressed"),
  );
  assert.deepEqual(names("var transform: Transform;\ntransform.po"), [
    "position",
  ]);
  assert.ok(names("var playerSpeed = 4;\nplay").includes("playerSpeed"));
  assert.equal(
    complete("func advance(dt) {}\nadv").items[0].insert,
    "advance()",
  );
  assert.ok(names("@com").includes("@component"));
  assert.ok(names("fu").includes("func"));
  assert.ok(names("Ve").includes("Vector3"));
  assert.deepEqual(names("M"), []);
  assert.ok(names("M", true).includes("Math"));
  assert.ok(names("", true).every((name) => !name.startsWith("$")));
});

test("AdaScript completion ignores comments, strings and unrelated language helpers", () => {
  for (const text of [
    "// Math.cl",
    "/* test\nMath.",
    String.raw`"escaped \" Math.cl`,
    "'Math.cl",
    "/* var phantom; */ pha",
    "// func phantom()\npha",
    '"// var phantom;"\npha',
    "screen_si",
  ]) {
    assert.deepEqual(names(text, true), [], text);
  }
  assert.deepEqual(names("/* done */ Math.cl"), ["clamp"]);
});

test("system context offers world APIs without exposing compiler names", () => {
  const script = '@system(id: "motion") class Move { func update(ctx) { ';
  assert.deepEqual(names(script + "ctx.de"), ["deltaTime"]);
  assert.ok(names(script + "ctx.world.").includes("commands"));
  assert.ok(names(script + "ctx.world.commands.").includes("despawn"));
  assert.doesNotMatch(JSON.stringify(complete(script + "ctx.")), /\$Ada/);
  assert.deepEqual(names("func other(ctx) { ctx."), []);
  assert.deepEqual(names(script + "} func other(ctx) { ctx."), []);
});

test("only editable local typing shows suggestions and remote changes dismiss them", () => {
  const completion = completionExtension("AdaScript", (state, explicit) => {
    const pos = state.selection.main.head;
    const [provider] = state.languageDataAt("studioSuggestions", pos);
    return provider?.(state.doc.toString(), pos, explicit, contract.api);
  });
  for (const [readOnly, userEvent, visible] of [
    [false, "input.type", true],
    [true, "input.type", false],
    [false, "input.type.compose", false],
    [false, "input.paste", false],
    [false, undefined, false],
  ]) {
    let state = EditorState.create({
      extensions: [adaScript, completion, EditorState.readOnly.of(readOnly)],
    });
    state = state.update({
      changes: { from: 0, insert: "Input." },
      selection: { anchor: 6 },
      userEvent,
    }).state;
    assert.equal(Boolean(state.field(activeSuggestions)), visible);
    state = state.update({ changes: { from: 0, insert: "// " } }).state;
    assert.equal(state.field(activeSuggestions), null);
  }
});

test("block comment continuation suppresses explicit completion at column zero", () => {
  assert.deepEqual(names("/*\nabc\n*/", true, 3), []);
});

test("closed scopes do not leak names or shadow the receiver at the caret", () => {
  const block = "func a() { var t: Input; var tempSpeed = 1; }\n";
  assert.deepEqual(names(block + "func b() { t."), []);
  assert.deepEqual(names(block + "temp"), []);
  assert.deepEqual(names("var t: Transform;\n" + block + "func b() { t.po"), [
    "position",
  ]);
  assert.ok(
    names("var t: Transform;\nfunc a() { var t: Input; t.").includes(
      "isActionPressed",
    ),
  );
  assert.deepEqual(names("class A { func inside() {} }\nins"), []);
  assert.ok(
    names(
      "class A { func run() { ins } func inside() {} }",
      false,
      26,
    ).includes("inside"),
  );
});
