import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

test("the repo root and WebUI launch the same dev command without starting services for help", () => {
  for (const dir of ["../../../", "../"]) {
    const cwd = new URL(dir, import.meta.url);
    const file = new URL("package.json", cwd);
    const command =
      existsSync(file) && JSON.parse(readFileSync(file)).scripts.dev;
    assert.ok(command, "Missing Playground dev entry");
    const [node, script] = command.split(" ");
    assert.equal(node, "node");
    const result = spawnSync(process.execPath, [script, "--help"], {
      cwd: fileURLToPath(cwd),
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /--check/);
    assert.match(result.stdout, /--no-watch/);
  }
});

test("the dev server preserves arguments and working paths across WSL and POSIX", async () => {
  const { serverCommand } = await import("../scripts/dev.mjs");
  const args = ["--website", "/home/user/My Projects/dist", "--no-codex"];
  const local = [".local/venv/bin/python", "scripts/dev-cloud.py", ...args];
  assert.deepEqual(serverCommand("darwin", "/web", {}, args), local);
  const cwd = "D:\\My Projects\\WebUI";
  assert.deepEqual(
    serverCommand("win32", cwd, { distribution: "Ubuntu" }, args),
    ["wsl.exe", "-d", "Ubuntu", "--cd", cwd, "--exec", ...local],
  );
  assert.deepEqual(serverCommand("linux", "/web", { profile: true }, args), [
    "bash",
    ".local/dev-cloud.sh",
    ...args,
  ]);
});
