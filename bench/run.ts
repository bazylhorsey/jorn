// Rendering benchmarks: the same table of rows in Jorn and in elm/html,
// driven in headless Chromium, with the usual cases from framework
// benchmarks. Each case runs on a fresh page, and what's measured is the time
// the page's main thread spent on it, from the click to the frame after the
// table changed: script, style, layout and paint, as Chromium counts them.
//
// Usage: node bench/run.ts [runs] [case ...]
// Needs Playwright with Chromium: npm install --no-save playwright, then
// npx playwright install chromium. See bench/README.md.

import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import type { AddressInfo } from "node:net";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { patcher } from "../cli/build.ts";

const here = dirname(fileURLToPath(import.meta.url));
const elm = join(here, "..", "node_modules", ".bin", "elm");

const runs = Number.isInteger(Number(process.argv[2])) && Number(process.argv[2]) > 0 ? Number(process.argv[2]) : 10;
const only = process.argv.slice(Number.isInteger(Number(process.argv[2])) ? 3 : 2);

let playwright;
try {
  playwright = createRequire(import.meta.url)("playwright");
} catch {
  console.error("The benchmarks need Playwright: npm install --no-save playwright && npx playwright install chromium");
  process.exit(1);
}

// ---- The apps -------------------------------------------------------------

for (const [module, output] of [
  ["src/JornRows.elm", "build/jorn-rows.js"],
  ["src/HtmlRows.elm", "build/html-rows.js"],
]) {
  execFileSync(elm, ["make", module, "--optimize", `--output=${output}`], { cwd: join(here, "elm"), stdio: ["ignore", "ignore", "inherit"] });
}
await writeFile(join(here, "elm", "build", "jorn.js"), await patcher());

const page = (title: string, body: string) =>
  `<!doctype html><html><head><meta charset="utf-8"><title>${title}</title></head><body><div id="main"></div>${body}</body></html>`;

const apps = [
  {
    name: "Jorn",
    html: page(
      "Jorn",
      `<script src="/jorn-rows.js"></script><script type="module">import { start } from "/jorn.js"; start(Elm.JornRows, document.getElementById("main"), { flags: false });</script>`,
    ),
  },
  {
    name: "Jorn, rows in memo",
    html: page(
      "Jorn, memo",
      `<script src="/jorn-rows.js"></script><script type="module">import { start } from "/jorn.js"; start(Elm.JornRows, document.getElementById("main"), { flags: true });</script>`,
    ),
  },
  {
    name: "elm/html",
    html: page("elm/html", `<script src="/html-rows.js"></script><script>Elm.HtmlRows.init({ node: document.getElementById("main"), flags: false });</script>`),
  },
  {
    name: "elm/html, rows in lazy",
    html: page("elm/html, lazy", `<script src="/html-rows.js"></script><script>Elm.HtmlRows.init({ node: document.getElementById("main"), flags: true });</script>`),
  },
];

const server = createServer(async (request, response) => {
  const path = new URL(request.url ?? "/", "http://localhost").pathname;
  const app = apps.find((_, index) => path === `/${index}`);
  if (app) return response.writeHead(200, { "content-type": "text/html; charset=utf-8" }).end(app.html);
  if (["/jorn-rows.js", "/html-rows.js", "/jorn.js"].includes(path)) {
    const file = await readFile(join(here, "elm", "build", path.slice(1)));
    return response.writeHead(200, { "content-type": "text/javascript; charset=utf-8" }).end(file);
  }
  response.writeHead(404).end();
});
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;

// ---- The cases ------------------------------------------------------------

// Each has the clicks that set it up, the click it measures, and what the
// table shows once that click has been rendered.
const rows = "tbody > tr";
const cases = [
  { name: "create 1,000 rows", setup: [], click: "#run", done: `document.querySelectorAll("${rows}").length === 1000` },
  {
    name: "replace 1,000 rows",
    setup: ["#run"],
    click: "#run",
    done: `document.querySelector("${rows} td")?.textContent === "1001"`,
  },
  {
    name: "update every 10th row",
    setup: ["#run"],
    click: "#update",
    done: `document.querySelector("${rows} td:nth-child(2) a")?.textContent.endsWith(" !!!")`,
  },
  {
    name: "select a row",
    setup: ["#run"],
    click: `${rows}:nth-child(2) td:nth-child(2) a`,
    done: `document.querySelector("${rows}:nth-child(2)")?.className === "danger"`,
  },
  {
    name: "swap rows",
    setup: ["#run"],
    click: "#swaprows",
    done: `document.querySelector("${rows}:nth-child(2) td")?.textContent === "999"`,
  },
  {
    name: "remove a row",
    setup: ["#run"],
    click: `${rows}:nth-child(2) td:nth-child(3) a`,
    done: `document.querySelectorAll("${rows}").length === 999`,
  },
  { name: "create 10,000 rows", setup: [], click: "#runlots", done: `document.querySelectorAll("${rows}").length === 10000` },
  {
    name: "append 1,000 rows",
    setup: ["#run"],
    click: "#add",
    done: `document.querySelectorAll("${rows}").length === 2000`,
  },
  { name: "clear 1,000 rows", setup: ["#run"], click: "#clear", done: `document.querySelectorAll("${rows}").length === 0` },
  {
    name: "reverse 1,000 rows",
    setup: ["#run"],
    click: "#reverse",
    done: `document.querySelector("${rows} td")?.textContent === "1000"`,
  },
  {
    name: "reverse 10,000 rows",
    setup: ["#runlots"],
    click: "#reverse",
    done: `document.querySelector("${rows} td")?.textContent === "10000"`,
  },
].filter((benchmark) => only.length === 0 || only.some((name) => benchmark.name.includes(name)));

// ---- Measuring --------------------------------------------------------------

const browser = await playwright.chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});

// The page's main thread time, in milliseconds, for one click and the
// rendering it causes.
async function measure(app: number, benchmark: (typeof cases)[number]): Promise<number> {
  const context = await browser.newContext();
  const tab = await context.newPage();
  try {
    await tab.goto(`${origin}/${app}`);
    await tab.waitForSelector("#run");
    // Every setup fills the empty table.
    for (const setup of benchmark.setup) {
      await tab.evaluate((selector) => (document.querySelector(selector) as HTMLElement).click(), setup);
      await tab.waitForFunction(() => document.querySelectorAll("tbody > tr").length > 0, null, { polling: "raf", timeout: 120_000 });
    }
    await settle(tab);
    const cdp = await context.newCDPSession(tab);
    await cdp.send("Performance.enable");
    const start = await taskTime(cdp);
    await tab.evaluate((selector) => (document.querySelector(selector) as HTMLElement).click(), benchmark.click);
    await tab.waitForFunction(benchmark.done, null, { polling: "raf", timeout: 120_000 });
    await settle(tab);
    return (await taskTime(cdp)) - start;
  } finally {
    await context.close();
  }
}

// Two frames, so whatever the change set off has been painted.
const settle = (tab) => tab.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));

async function taskTime(cdp): Promise<number> {
  const { metrics } = await cdp.send("Performance.getMetrics");
  return metrics.find((metric) => metric.name === "TaskDuration").value * 1000;
}

const median = (values: number[]) => {
  const sorted = [...values].sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
};

console.log(`Median main thread time over ${runs} runs, in milliseconds, in Chromium ${browser.version()}.\n`);
console.log(`| Case | ${apps.map((app) => app.name).join(" | ")} |`);
console.log(`|---|${apps.map(() => "--:").join("|")}|`);
for (const benchmark of cases) {
  // The apps take turns, so a machine that slows down for a while slows them
  // all down alike.
  const samples = apps.map(() => []);
  for (let run = 0; run < runs; run++) {
    for (let app = 0; app < apps.length; app++) samples[app].push(await measure(app, benchmark));
  }
  console.log(`| ${benchmark.name} | ${samples.map((times) => median(times).toFixed(1)).join(" | ")} |`);
}

await browser.close();
server.close();
