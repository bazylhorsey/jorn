// Where the rendering benchmarks' time goes: the same cases as run.ts, with
// Chromium's CPU profiler running from the click to the frame after the table
// changed. Each sample is put in a bucket by the innermost function on its
// stack that belongs to one: the view, Jorn's diff, building nodes, encoding,
// the patcher in jorn.js, or elm/virtual-dom's diff, render and patch.
// What the profiler doesn't see as script, style, layout and paint, is the
// rest of the main thread's time.
//
// Usage: node bench/profile.ts [runs] [case ...]
// The profiler adds its own cost, so totals run higher than run.ts's: compare
// the buckets with each other, and run.ts's tables for the totals.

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

const runs = Number.isInteger(Number(process.argv[2])) && Number(process.argv[2]) > 0 ? Number(process.argv[2]) : 5;
const only = process.argv.slice(Number.isInteger(Number(process.argv[2])) ? 3 : 2);

let playwright;
try {
  playwright = createRequire(import.meta.url)("playwright");
} catch {
  console.error("The benchmarks need Playwright: npm install --no-save playwright && npx playwright install chromium");
  process.exit(1);
}

// ---- The apps -------------------------------------------------------------

const scripts = { "jorn-rows.js": "src/JornRows.elm", "html-rows.js": "src/HtmlRows.elm" };
for (const [output, module] of Object.entries(scripts)) {
  execFileSync(elm, ["make", module, "--optimize", `--output=build/${output}`], { cwd: join(here, "elm"), stdio: ["ignore", "ignore", "inherit"] });
}
await writeFile(join(here, "elm", "build", "jorn.js"), await patcher());

const page = (body: string) => `<!doctype html><html><head><meta charset="utf-8"></head><body><div id="main"></div>${body}</body></html>`;
const apps = [
  {
    name: "Jorn",
    html: page(
      `<script src="/jorn-rows.js"></script><script type="module">import { start } from "/jorn.js"; start(Elm.JornRows, document.getElementById("main"), { flags: false });</script>`,
    ),
  },
  {
    name: "elm/html",
    html: page(`<script src="/html-rows.js"></script><script>Elm.HtmlRows.init({ node: document.getElementById("main"), flags: false });</script>`),
  },
];

const server = createServer(async (request, response) => {
  const path = new URL(request.url ?? "/", "http://localhost").pathname;
  const app = apps.find((_, index) => path === `/${index}`);
  if (app) return response.writeHead(200, { "content-type": "text/html; charset=utf-8" }).end(app.html);
  if (path === "/jorn.js" || path.slice(1) in scripts) {
    const file = await readFile(join(here, "elm", "build", path.slice(1)));
    return response.writeHead(200, { "content-type": "text/javascript; charset=utf-8" }).end(file);
  }
  response.writeHead(404).end();
});
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;

// ---- Naming the code ------------------------------------------------------

// Elm compiles a function of several arguments to an anonymous function
// wrapped in F2, F3 and so on, so the profiler has no name for it. Its name is
// that of the declaration it sits in: the last `var` or `function` at the
// start of a line before it.
const declarations = new Map<string, [number, string][]>();
for (const output of Object.keys(scripts)) {
  const lines = (await readFile(join(here, "elm", "build", output), "utf8")).split("\n");
  const found: [number, string][] = [];
  lines.forEach((line, index) => {
    const name = /^(?:var|function)\s+([$\w]+)/.exec(line)?.[1];
    if (name) found.push([index, name]);
  });
  declarations.set(output, found);
}

function nameOf(frame: { functionName: string; url: string; lineNumber: number }): string {
  const found = declarations.get(frame.url.split("/").pop() ?? "");
  if (!found) return frame.functionName;
  let low = 0;
  let high = found.length - 1;
  let name = frame.functionName;
  while (low <= high) {
    const middle = (low + high) >> 1;
    if (found[middle][0] <= frame.lineNumber) {
      name = found[middle][1];
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  return name;
}

const isElm = (url: string) => url.split("/").pop() in scripts;

// The bucket a function's own time goes in, or null for one that counts
// toward whoever called it, like A2 or List.map.
function bucket(name: string, url: string): string | null {
  if (url.endsWith("/jorn.js")) return "patcher (jorn.js)";
  if (/^\$author\$project\$(JornRows|HtmlRows|Rows)\$/.test(name)) return "view and update";
  if (/Jorn\$Internal\$(Patch|Vdom)\$encode/.test(name)) return "encoding patches";
  if (/Jorn\$Internal\$Patch\$/.test(name)) return "diff (Jorn)";
  if (/Jorn\$Internal\$Vdom\$/.test(name)) return "building nodes (Jorn)";
  if (/Jorn\$Internal\$Runtime\$/.test(name)) return "runtime (Jorn)";
  if (/^\$author\$project\$Jorn/.test(name)) return "elements and attributes (Jorn)";
  if (/^_VirtualDom_(diff|pairwise|insertNode|removeNode|pushPatch|equalEvents)/.test(name)) return "diff (virtual-dom)";
  if (/^_VirtualDom_(render|organizeFacts|addClass)/.test(name)) return "building nodes (virtual-dom)";
  if (/^_VirtualDom_/.test(name)) return "patching the DOM (virtual-dom)";
  return null;
}

// ---- The cases ------------------------------------------------------------

const rows = "tbody > tr";
const cases = [
  { name: "create 1,000 rows", setup: [], click: "#run", done: `document.querySelectorAll("${rows}").length === 1000` },
  { name: "replace 1,000 rows", setup: ["#run"], click: "#run", done: `document.querySelector("${rows} td")?.textContent === "1001"` },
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
  { name: "swap rows", setup: ["#run"], click: "#swaprows", done: `document.querySelector("${rows}:nth-child(2) td")?.textContent === "999"` },
  { name: "create 10,000 rows", setup: [], click: "#runlots", done: `document.querySelectorAll("${rows}").length === 10000` },
  { name: "reverse 1,000 rows", setup: ["#run"], click: "#reverse", done: `document.querySelector("${rows} td")?.textContent === "1000"` },
].filter((benchmark) => only.length === 0 || only.some((name) => benchmark.name.includes(name)));

// ---- Profiling ------------------------------------------------------------

const browser = await playwright.chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});

// TOP=20 also lists the 20 functions that took the most time of their own,
// averaged over the runs, for finding what to make faster.
const top = Number(process.env.TOP ?? 0);
const functions = new Map<string, number>();

async function profile(app: number, benchmark: (typeof cases)[number]): Promise<Map<string, number>> {
  const context = await browser.newContext();
  const tab = await context.newPage();
  try {
    await tab.goto(`${origin}/${app}`);
    await tab.waitForSelector("#run");
    for (const setup of benchmark.setup) {
      await tab.evaluate((selector) => (document.querySelector(selector) as HTMLElement).click(), setup);
      await tab.waitForFunction(() => document.querySelectorAll("tbody > tr").length > 0, null, { polling: "raf", timeout: 120_000 });
    }
    await settle(tab);
    const cdp = await context.newCDPSession(tab);
    await cdp.send("Performance.enable");
    await cdp.send("Profiler.enable");
    await cdp.send("Profiler.setSamplingInterval", { interval: 50 });
    const start = await taskTime(cdp);
    await cdp.send("Profiler.start");
    await tab.evaluate((selector) => (document.querySelector(selector) as HTMLElement).click(), benchmark.click);
    await tab.waitForFunction(benchmark.done, null, { polling: "raf", timeout: 120_000 });
    await settle(tab);
    const { profile } = await cdp.send("Profiler.stop");
    const total = (await taskTime(cdp)) - start;

    const nodes = new Map<number, { callFrame: { functionName: string; url: string; lineNumber: number } }>(
      profile.nodes.map((node) => [node.id, node]),
    );
    const parents = new Map<number, number>();
    for (const node of profile.nodes) for (const child of node.children ?? []) parents.set(child, node.id);
    const buckets = new Map<number, string>();
    const bucketOf = (id: number): string => {
      const known = buckets.get(id);
      if (known) return known;
      const frame = nodes.get(id).callFrame;
      const parent = parents.has(id) ? bucketOf(parents.get(id)) : "other script";
      let found: string;
      if (frame.functionName === "(garbage collector)") found = "garbage collection";
      else if (["(idle)", "(program)", "(root)"].includes(frame.functionName)) found = "not script";
      else {
        const own = bucket(nameOf(frame), frame.url);
        // Elm's own code called straight from the page, like the scheduler.
        const elmCore = isElm(frame.url) && ["patcher (jorn.js)", "other script", "not script", "garbage collection"].includes(parent);
        found = own ?? (elmCore ? "Elm's core and scheduler" : parent === "not script" ? "other script" : parent);
      }
      buckets.set(id, found);
      return found;
    };

    const times = new Map<string, number>();
    profile.samples.forEach((sample, index) => {
      const name = bucketOf(sample);
      times.set(name, (times.get(name) ?? 0) + profile.timeDeltas[index] / 1000);
      if (top > 0) {
        const own = `${apps[app].name}: ${nameOf(nodes.get(sample).callFrame)}`;
        functions.set(own, (functions.get(own) ?? 0) + profile.timeDeltas[index] / 1000 / runs);
      }
    });
    times.delete("not script");
    const script = [...times.values()].reduce((sum, time) => sum + time, 0);
    times.set("style, layout and paint", Math.max(0, total - script));
    times.set("total", total);
    return times;
  } finally {
    await context.close();
  }
}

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

console.log(`Median main thread time over ${runs} runs with the profiler on, in milliseconds, in Chromium ${browser.version()}.`);
for (const benchmark of cases) {
  const samples = apps.map(() => [] as Map<string, number>[]);
  for (let run = 0; run < runs; run++) {
    for (let app = 0; app < apps.length; app++) samples[app].push(await profile(app, benchmark));
  }
  const names = [...new Set(samples.flat().flatMap((times) => [...times.keys()]))];
  const medians = names.map((name) => [name, ...samples.map((times) => median(times.map((time) => time.get(name) ?? 0)))] as [string, ...number[]]);
  medians.sort((a, b) => (a[0] === "total" ? 1 : b[0] === "total" ? -1 : Math.max(...(b.slice(1) as number[])) - Math.max(...(a.slice(1) as number[]))));
  console.log(`\n### ${benchmark.name}\n`);
  if (top > 0) {
    for (const [name, time] of [...functions].sort((a, b) => b[1] - a[1]).slice(0, top)) console.log(`${time.toFixed(2).padStart(7)} ms  ${name}`);
    functions.clear();
    console.log();
  }
  console.log(`| Where | ${apps.map((app) => app.name).join(" | ")} |`);
  console.log(`|---|${apps.map(() => "--:").join("|")}|`);
  for (const [name, ...times] of medians) {
    if (times.every((time) => time < 0.5)) continue;
    console.log(`| ${name} | ${times.map((time) => time.toFixed(1)).join(" | ")} |`);
  }
}
await browser.close();
server.close();
