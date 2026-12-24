import { spawn, spawnSync } from "node:child_process";
import { existsSync, readFileSync, watch } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ui = fileURLToPath(new URL("../", import.meta.url));

export function serverCommand(platform, cwd, config, args) {
  const command = config.profile
    ? ["bash", ".local/dev-cloud.sh", ...args]
    : [".local/venv/bin/python", "scripts/dev-cloud.py", ...args];
  if (platform !== "win32") return command;
  const distro = config.distribution ? ["-d", config.distribution] : [];
  return ["wsl.exe", ...distro, "--cd", cwd, "--exec", ...command];
}

function main(args) {
  if (args.includes("--help") || args.includes("-h")) {
    console.log(`npm run dev -- [--check] [--no-watch] [dev-cloud.py options]
  Build WebUI and start Playground, local Cloud and the exported Player.
  --check     Check the prepared stack without starting it or rebuilding.
  --no-watch  Build once and serve without watching WebUI files.
  Cloud options include --cloud, --website, --player, --port and --no-codex.
  See the Studio Web Development guide for setup and .local/dev.json.`);
    return;
  }
  const settings = resolve(ui, ".local/dev.json");
  const config = existsSync(settings)
    ? JSON.parse(readFileSync(settings, "utf8"))
    : {};
  const check = args.includes("--check");
  const [command, ...parameters] = serverCommand(
    process.platform,
    ui,
    config,
    args.filter((arg) => arg !== "--no-watch"),
  );
  const env = { ...process.env };
  if (config.panels && !env.ADA_CLOUD_PANELS_DIST)
    env.ADA_CLOUD_PANELS_DIST = resolve(ui, config.panels);
  const buildArgs = ["scripts/build.mjs"];
  if (config.agentRoot) {
    const root = resolve(ui, config.agentRoot);
    console.log("Using native agent resources from", root);
    buildArgs.push("--dev-agent-root", root);
  }
  // Use the host Node and installed esbuild binary even when Cloud runs in WSL.
  function build() {
    const result = spawnSync(process.execPath, buildArgs, {
      cwd: ui,
      env,
      stdio: "inherit",
    });
    if (result.error) throw result.error;
    return result.status === 0;
  }
  if (!check && !build()) {
    process.exitCode = 1;
    return;
  }

  const watchers = [];
  let timer;
  if (!check && !args.includes("--no-watch")) {
    const changed = () => {
      clearTimeout(timer);
      timer = setTimeout(() => {
        if (build()) console.log("WebUI rebuilt. Refresh the browser.");
        else console.error("WebUI build failed. Waiting for the next edit.");
      }, 250);
    };
    for (const dir of [
      "src",
      "assets",
      "../Sources/AdaEditor/Assets/Localization",
    ])
      watchers.push(watch(resolve(ui, dir), { recursive: true }, changed));
    watchers.push(
      watch(ui, (_, name) => {
        if (name === "index.html") changed();
      }),
    );
    console.log("Watching WebUI. Refresh the browser after each rebuild.");
  }
  const server = spawn(command, parameters, { cwd: ui, stdio: "inherit" });
  // Ctrl+C reaches the foreground group. Forward supervisor shutdown on POSIX.
  if (process.platform !== "win32")
    process.once("SIGTERM", () => server.kill("SIGTERM"));
  server.on("error", (error) => {
    console.error(
      `Cannot launch ${command}: ${error.message}. Check the Studio Web Development setup.`,
    );
  });
  server.on("close", (code, signal) => {
    clearTimeout(timer);
    for (const watcher of watchers) watcher.close();
    process.exitCode = code ?? (signal === "SIGINT" ? 130 : 1);
  });
}

if (process.argv[1] === fileURLToPath(import.meta.url))
  main(process.argv.slice(2));
