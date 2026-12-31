// Photographs a local page with Chrome: node art/shot.mjs <page> <width> <height> <out.png>
import { spawnSync } from "node:child_process";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [page, width, height, out] = process.argv.slice(2);
const [file, query] = page.split("?");
const url = page.startsWith("http") ? page : pathToFileURL(resolve(file)).href + (query ? `?${query}` : "");
const chrome = process.env.CHROME || (process.platform === "win32" ? "C:/Program Files/Google/Chrome/Application/chrome.exe" : "google-chrome");
const run = spawnSync(chrome, ["--headless=new", "--allow-file-access-from-files", "--hide-scrollbars", "--force-device-scale-factor=1", `--window-size=${width},${height}`, "--virtual-time-budget=4000", `--screenshot=${resolve(out)}`, url], { encoding: "utf8" });
if (run.status) { console.error(run.stderr); process.exit(1); }
