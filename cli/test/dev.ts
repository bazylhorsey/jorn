// Tests for `jorn dev` (cli/dev.ts), on a copy of examples/site in a
// temporary folder: it serves the build the way a static host would, adds the
// reload script to pages, stays inside the site, and builds again and tells
// pages to reload when a source changes, keeping the last good build when a
// change doesn't compile.
//
// Usage: node cli/test/dev.ts
// Needs `npm install` at the repository's root, or elm on the PATH.

import { existsSync } from "node:fs";
import { cp, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { request, type IncomingHttpHeaders } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { dev } from "../dev.ts";

const jorn = fileURLToPath(new URL("../../", import.meta.url));
const installed = join(jorn, "node_modules", ".bin", "elm");
const elm = existsSync(installed) ? installed : "elm";

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail).slice(0, 500));
  }
}

const project = await mkdtemp(join(tmpdir(), "jorn-dev-test-"));
await cp(join(jorn, "examples/site"), project, {
  recursive: true,
  filter: (path) => !/[/\\](build|elm-stuff|\.build\.partial)$/.test(path),
});
const elmJson = JSON.parse(await readFile(join(project, "elm.json"), "utf8"));
elmJson["source-directories"] = ["src", join(jorn, "src")];
await writeFile(join(project, "elm.json"), JSON.stringify(elmJson, null, 4));

const warnings = [];
const server = await dev({ cwd: project, elm, port: 0, host: "127.0.0.1", log: { info() {}, warn: (line) => warnings.push(line) } });
const base = new URL(server.url);

// A raw request, so paths like /..%2f reach the server as they are.
function get(path: string, method = "GET"): Promise<{ status: number; headers: IncomingHttpHeaders; body: string }> {
  return new Promise((resolve, reject) => {
    const req = request({ host: base.hostname, port: base.port, path, method }, (response) => {
      let body = "";
      response.setEncoding("utf8");
      response.on("data", (chunk) => (body += chunk));
      response.on("end", () => resolve({ status: response.statusCode, headers: response.headers, body }));
    });
    req.on("error", reject);
    req.end();
  });
}

const home = await get("/");
check(home.status === 200 && home.headers["content-type"].startsWith("text/html"), "serves the home page", { status: home.status });
check(home.body.includes("<h1>Posts</h1>"), "with the app's view in it");
check(home.body.includes('new EventSource("/.jorn/reload")') && home.body.indexOf("EventSource") < home.body.lastIndexOf("</body>"), "and the reload script, inside the body");
check(home.headers["cache-control"] === "no-store", "and tells the browser not to cache it");

const about = await get("/about");
check(about.status === 301 && about.headers.location === "/about/", "a folder without its slash redirects, like a static host", { status: about.status, location: about.headers.location });
check((await get("/about/")).body.includes("<h1>About</h1>"), "a folder serves its index.html");

const script = await get("/jorn.js");
check(script.status === 200 && script.headers["content-type"].startsWith("text/javascript"), "scripts are served as JavaScript", { type: script.headers["content-type"] });
check(!script.body.includes("EventSource"), "only pages get the reload script");

const missing = await get("/no/such/page");
check(missing.status === 404 && missing.body.includes("Not found"), "a missing page gets 404.html with a 404", { status: missing.status });

for (const path of ["/..%2felm.json", "/%2e%2e/elm.json", "/..%5celm.json"]) {
  const escaped = await get(path);
  check(escaped.status === 404 && !escaped.body.includes('"source-directories"'), `${path} stays inside the site`, { status: escaped.status });
}
check((await get("/", "POST")).status === 405, "only GET and HEAD");
check((await get("/", "HEAD")).body === "", "HEAD sends no body");

// Listen for reloads the way a page does.
const reloads = [];
const stream = request({ host: base.hostname, port: base.port, path: "/.jorn/reload" }, (response) => {
  response.setEncoding("utf8");
  response.on("data", (chunk) => {
    if (chunk.includes("event: reload")) reloads.push(Date.now());
  });
});
stream.end();
await new Promise((resolve) => setTimeout(resolve, 200));

async function until(condition, what, ms = 60_000) {
  const end = Date.now() + ms;
  while (!(await condition())) {
    if (Date.now() > end) {
      check(false, `timed out: ${what}`);
      return;
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
}

const posts = join(project, "src/Posts.elm");
const source = await readFile(posts, "utf8");
await writeFile(posts, source.replace('title = "Pages from a list"', 'title = "Pages from a longer list"'));
await until(() => reloads.length === 1, "a change rebuilds and tells pages to reload");
check((await get("/")).body.includes("Pages from a longer list"), "the page shows the change");

console.log("(An Elm error about Posts.elm is expected here.)");
await writeFile(posts, source.replace('title = "Pages from a list"', "title = 1"));
await until(() => warnings.length > 0, "a change that doesn't compile is reported");
check(warnings.at(-1)?.includes("Still serving the last build"), "and says the last build is still served", { warnings });
check(reloads.length === 1, "and doesn't reload pages");
check((await get("/")).body.includes("Pages from a longer list"), "the last good build is still served");

await writeFile(posts, source);
await until(() => reloads.length === 2, "fixing it rebuilds and reloads");
check((await get("/")).body.includes("Pages from a list<"), "and the page shows the fix");

stream.destroy();
await server.close();
await rm(project, { recursive: true, force: true });

if (failed > 0) {
  console.log(`${failed} check(s) failed`);
  process.exit(1);
}
console.log("jorn dev serves the site like a static host, stays inside it, and rebuilds and reloads on every change, keeping the last good build.");
