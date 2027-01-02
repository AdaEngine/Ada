import { copyFile, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";

const root = process.argv[2];
if (!root) throw new Error("Pass the directory exported by export-web --product WASMShowcase");
const manifest = JSON.parse(await readFile(join(root, "ada-web-manifest.json"), "utf8"));
if (manifest.product !== "WASMShowcase") throw new Error("Expected a WASMShowcase export");
for (const name of ["showcase.mjs", "metrics.mjs", "showcase.css"]) {
    await copyFile(new URL(name, import.meta.url), join(root, name));
}
const path = join(root, "index.html");
const html = await readFile(path, "utf8");
const entry = '<script type="module" src="./main.js"></script>';
if (!html.includes(entry)) throw new Error("Cannot locate the AdaEngine loader");
if (!html.includes("./showcase.mjs")) {
    await writeFile(path, html.replace(entry,
        '<link rel="stylesheet" href="./showcase.css">\n  <script type="module" src="./showcase.mjs"></script>\n  ' + entry));
}
