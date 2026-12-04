// Tests for `jorn dev` (cli/dev.ts), on a copy of examples/site in a
// temporary folder: it serves the build the way a static host would, adds the
// reload script to pages, stays inside the site, sends what's under a proxy's
// path to another server, websockets included, and builds again and tells
// pages to reload when a source changes, keeping the last good build when a
// change doesn't compile. Then the settings in package.json, read by
// cli/config.ts and used by the jorn command.
//
// Usage: node cli/test/dev.ts
// Needs `npm install` at the repository's root, or elm on the PATH.

import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { cp, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer, request, type IncomingHttpHeaders } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { WebSocket, WebSocketServer } from "ws";
import { readConfig } from "../config.ts";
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

// A server for the proxy to send to, like an app's API: it says what it got,
// keeps /api/events open, like server-sent events, and echoes what comes over
// a websocket at /api/socket.
let eventsClosed = false;
const backend = createServer((request, response) => {
  if (request.url === "/api/events") {
    response.writeHead(200, { "content-type": "text/event-stream" });
    response.write(": open\n\n");
    response.on("close", () => (eventsClosed = true));
    return;
  }
  let body = "";
  request.setEncoding("utf8");
  request.on("data", (chunk) => (body += chunk));
  request.on("end", () => {
    response.setHeader("set-cookie", ["a=1", "b=2"]);
    response.writeHead(201, { "content-type": "application/json" });
    const { host, origin } = request.headers;
    response.end(JSON.stringify({ method: request.method, url: request.url, host, forwarded: request.headers["x-forwarded-host"], origin, body }));
  });
});
const sockets = new WebSocketServer({ noServer: true });
backend.on("upgrade", (request, socket, head) => {
  if (request.url !== "/api/socket") {
    socket.end("HTTP/1.1 403 Forbidden\r\n\r\n");
    return;
  }
  sockets.handleUpgrade(request, socket, head, (ws) =>
    ws.on("message", (data) => ws.send(`echo ${data} from ${request.headers.origin} to ${request.headers.host} for ${request.headers["x-forwarded-host"]}`)),
  );
});
await new Promise<void>((resolve) => backend.listen(0, "127.0.0.1", resolve));
const backendUrl = `http://127.0.0.1:${(backend.address() as AddressInfo).port}`;

const warnings = [];
const server = await dev({
  cwd: project,
  elm,
  port: 0,
  host: "127.0.0.1",
  proxy: { "/api": `${backendUrl}/api`, "/down/": "http://127.0.0.1:1/gone" },
  log: { info() {}, warn: (line) => warnings.push(line) },
});
const base = new URL(server.url);

// A raw request, so paths like /..%2f reach the server as they are.
function get(path: string, method = "GET", body?: string, headers: Record<string, string> = {}): Promise<{ status: number; headers: IncomingHttpHeaders; body: string }> {
  return new Promise((resolve, reject) => {
    const req = request({ host: base.hostname, port: base.port, path, method, headers }, (response) => {
      let body = "";
      response.setEncoding("utf8");
      response.on("data", (chunk) => (body += chunk));
      response.on("end", () => resolve({ status: response.statusCode, headers: response.headers, body }));
    });
    req.on("error", reject);
    req.end(body);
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

// ---- Proxying ---------------------------------------------------------------

const api = await get("/api/posts?page=2");
const seen = JSON.parse(api.body || "{}");
check(api.status === 201 && seen.url === "/api/posts?page=2", "a request under a proxy's path goes to its server, with the query", { status: api.status, seen });
const backendHost = new URL(backendUrl).host;
check(seen.host === backendHost && seen.forwarded === base.host, "with its own Host, and this server's as X-Forwarded-Host", { seen, host: base.host });
const fromPage = JSON.parse((await get("/api/posts", "POST", "", { origin: `http://${base.host}` })).body || "{}");
check(fromPage.origin === backendUrl, "a page of this server's comes from the other's origin, so its origin checks pass", { fromPage });
const fromElsewhere = JSON.parse((await get("/api/posts", "POST", "", { origin: "https://elsewhere.example" })).body || "{}");
check(fromElsewhere.origin === "https://elsewhere.example", "and a page from elsewhere still comes from there", { fromElsewhere });
check(JSON.stringify(api.headers["set-cookie"]) === '["a=1","b=2"]', "and its answer comes back with every header", { headers: api.headers });
check(!api.body.includes("EventSource"), "without the reload script");
const posted = JSON.parse((await get("/api/posts", "POST", "hello")).body || "{}");
check(posted.method === "POST" && posted.body === "hello", "any method goes, with its body", { posted });
check(JSON.parse((await get("/api")).body || "{}").url === "/api", "the proxy's path itself goes too");
check((await get("/apiary")).status === 404, "a path that only starts with the same letters doesn't");
const down = await get("/down/x");
check(down.status === 502 && down.body.includes("couldn't reach http://127.0.0.1:1"), "a server that isn't there is a 502 that says so", { down });

const events = await new Promise<{ first: string; leave: () => void }>((resolve) => {
  const open = request({ host: base.hostname, port: base.port, path: "/api/events" }, (response) => {
    response.setEncoding("utf8");
    response.once("data", (first) => resolve({ first, leave: () => open.destroy() }));
  });
  open.end();
});
check(events.first === ": open\n\n", "an answer that stays open comes through as it's written, like server-sent events", { first: events.first });
events.leave();
for (let tries = 0; tries < 200 && !eventsClosed; tries++) await new Promise((resolve) => setTimeout(resolve, 10));
check(eventsClosed, "and when the page lets go of it, the other server hears so");

function socketTo(path: string, options = {}): Promise<string> {
  return new Promise((resolve) => {
    const ws = new WebSocket(`ws://${base.host}${path}`, { origin: `http://${base.host}`, ...options });
    ws.on("open", () => ws.send("hi"));
    ws.on("message", (data) => {
      resolve(String(data));
      ws.close();
    });
    ws.on("unexpected-response", (_request, response) => resolve(`refused ${response.statusCode}`));
    ws.on("error", (error) => resolve(`error ${error.message}`));
  });
}
check((await socketTo("/api/socket")) === `echo hi from ${backendUrl} to ${backendHost} for ${base.host}`, "a websocket under the path goes through, both ways, as the other server's own", {
  got: await socketTo("/api/socket"),
});
check((await socketTo("/api/refused")) === "refused 403", "one the other server refuses is refused");
check((await socketTo("/elsewhere")).startsWith("error"), "and one under no proxy's path is dropped");

// ---- Names it answers to ------------------------------------------------------

for (const name of ["localhost", "app.localhost", "127.0.0.1", "[::1]"]) {
  const answer = await get("/", "GET", undefined, { host: `${name}:${base.port}` });
  check(answer.status === 200, `it answers to ${name}`, { status: answer.status });
}
const rebound = await get("/", "GET", undefined, { host: `rebound.example:${base.port}` });
check(rebound.status === 403 && rebound.body.includes("--host rebound.example"), "but not to a name a site elsewhere could point here, and says how to allow one", { rebound });
check((await get("/api/posts", "GET", undefined, { host: "rebound.example" })).status === 403, "even through the proxy");
check((await socketTo("/api/socket", { headers: { host: "rebound.example" } })) === "refused 403", "or for a websocket");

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

// ---- Settings in package.json ---------------------------------------------

const settings = async (section: unknown) => {
  await writeFile(join(project, "package.json"), JSON.stringify({ name: "site", jorn: section }));
  return readConfig(project).then(
    (config) => config,
    (error) => error.message,
  );
};
check(
  JSON.stringify(await settings({ site: "src/Site.elm", out: "public", minify: true, port: 8000, proxy: { "/api": "http://localhost:3000/api" } })) ===
    '{"site":"src/Site.elm","out":"public","minify":true,"port":8000,"proxy":{"/api":"http://localhost:3000/api"}}',
  "package.json's jorn section has the settings",
);
check(/doesn't know.*It takes site/.test(await settings({ ports: 80 })), "a setting jorn doesn't know is a mistake", { message: await settings({ ports: 80 }) });
check(/port has to be a number/.test(await settings({ port: "80" })), "so is one of the wrong type");
check(/proxy has to be an object/.test(await settings({ proxy: ["/api"] })), "a proxy is an object from paths to addresses");
check(/has to be an object/.test(await settings([])), "the section is an object");
await writeFile(join(project, "package.json"), JSON.stringify({ name: "site" }));
check(JSON.stringify(await readConfig(project)) === "{}", "a package.json without one has no settings");
await rm(join(project, "package.json"));
check(JSON.stringify(await readConfig(project)) === "{}", "and so does a project without a package.json");

// The command takes them, and its flags win.
await writeFile(join(project, "package.json"), JSON.stringify({ jorn: { host: "127.0.0.1", port: 0, elm, proxy: { "/api": "http://localhost:9/api", "/v1": "http://localhost:9/v1" } } }));
const command = spawn(process.execPath, [join(jorn, "cli/jorn.ts"), "dev", "--proxy", `/api=${backendUrl}/api`], { cwd: project });
let output = "";
command.stdout.on("data", (chunk) => (output += chunk));
command.stderr.on("data", (chunk) => (output += chunk));
await until(() => /Serving .* at (http\S+)/.test(output) && output.includes("Sending /v1"), "jorn dev starts with the settings", 60_000);
const served = /Serving .* at (http\S+)/.exec(output)?.[1];
check(served?.startsWith("http://127.0.0.1:"), "on the host it sets", { output });
check(output.includes(`Sending /api to ${backendUrl}/api`) && output.includes("Sending /v1 to http://localhost:9/v1"), "with its proxies, and the flag's in place of the setting's", { output });
if (served) {
  const answer = await fetch(new URL("/api/x", served)).then((response) => response.json(), () => null);
  check(answer?.url === "/api/x", "which work", { answer });
}
command.kill();
await new Promise((resolve) => command.once("exit", resolve));

sockets.close();
await new Promise((resolve) => backend.close(resolve));
await rm(project, { recursive: true, force: true });

if (failed > 0) {
  console.log(`${failed} check(s) failed`);
  process.exit(1);
}
console.log(
  "jorn dev serves the site like a static host, stays inside it, sends a proxy's paths to their server, event streams and websockets too, and rebuilds and reloads on every change, keeping the last good build. Its settings can go in package.json.",
);
