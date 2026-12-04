// What a session on the server costs: the CPU time each event from a page
// takes, with the renders it causes, and the memory each session holds. The
// server runs the todos example with 20 todos, compiled with --optimize, in
// a process of its own, so the pages' side isn't counted, and the pages talk
// to it over real websockets. See bench/README.md.
//
// Usage: node bench/server.ts [sessions]   (1,000 idle ones by default, and a fifth as many busy)

import { execFileSync, fork } from "node:child_process";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import type { AddressInfo } from "node:net";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { WebSocket } from "ws";
import { attach } from "../server/jorn.ts";

const here = dirname(fileURLToPath(import.meta.url));
const built = join(here, "elm", "build", "todos.js");

if (process.argv[2] === "serve") serve();
else await measure();

// ---- The server -------------------------------------------------------------

function serve() {
  const { Elm } = createRequire(import.meta.url)(built);
  const server = createServer((request, response) => response.writeHead(404).end());
  const quiet = { info: () => {}, warn: () => {}, error: (line: string) => console.error(line) };
  // Limits high enough that they don't decide what's measured.
  const app = attach(server, {
    program: Elm.Main,
    path: "/app",
    flags: ({ page }) => page,
    log: quiet,
    maxSessions: 1e9,
    maxMessagesPerSecond: 1e9,
  });
  server.listen(0, "127.0.0.1", () => process.send!({ port: (server.address() as AddressInfo).port }));
  process.on("message", (ask) => {
    if (ask === "cpu") {
      const { user, system } = process.cpuUsage();
      process.send!({ cpu: user + system });
    } else if (ask === "memory") {
      for (let i = 0; i < 4; i++) (globalThis as { gc?: () => void }).gc?.();
      const { heapUsed, external } = process.memoryUsage();
      process.send!({ heap: heapUsed, memory: heapUsed + external, sessions: app.sessions });
    }
  });
}

// ---- The pages ----------------------------------------------------------------

async function measure() {
  const sessions = Number(process.argv[2]) > 0 ? Number(process.argv[2]) : 1000;
  execFileSync(join(here, "..", "node_modules", ".bin", "elm"), ["make", "src/Main.elm", "--optimize", `--output=${built}`], {
    cwd: join(here, "..", "examples", "todos"),
    stdio: ["ignore", "ignore", "inherit"],
  });
  const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
  async function until(condition: () => boolean, what: string, ms = 60_000) {
    const end = Date.now() + ms;
    while (!condition()) {
      if (Date.now() > end) throw new Error(`Timed out: ${what}`);
      await wait(5);
    }
  }

  // A fresh server process.
  async function start() {
    const child = fork(fileURLToPath(import.meta.url), ["serve"], { execArgv: [...process.execArgv, "--expose-gc"] });
    const answers: ((value: any) => void)[] = [];
    child.on("message", (message) => answers.shift()?.(message));
    const ask = (what?: string): Promise<any> =>
      new Promise((resolve) => {
        answers.push(resolve);
        if (what) child.send(what);
      });
    const { port } = await ask();
    return {
      port,
      cpu: async () => (await ask("cpu")).cpu as number,
      memory: async () => (await ask("memory")) as { heap: number; memory: number; sessions: number },
      stop: () => child.kill(),
    };
  }

  // Twenty todos, so each view has a list to diff.
  const flags = Array.from({ length: 20 }, (_, i) => ({ id: i + 1, title: `Todo number ${i + 1}`, done: i % 3 === 0 }));

  type Page = { socket: WebSocket; seq: number; mounted: boolean; frames: number; pongs: number; field: number; path: number[] };
  function open(port: number): Page {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/app`, { perMessageDeflate: false });
    const page: Page = { socket, seq: 0, mounted: false, frames: 0, pongs: 0, field: 0, path: [] };
    socket.on("open", () => socket.send(JSON.stringify({ join: { protocol: 2, flags } })));
    socket.on("message", (data) => {
      const message = JSON.parse(data.toString());
      if (typeof message.seq === "number") page.seq = message.seq;
      if ("mount" in message) {
        page.mounted = true;
        page.path = find(message.mount, "New todo") ?? [];
      }
      if ("patches" in message) page.frames++;
      if (message.pong) page.pongs++;
    });
    return page;
  }
  function find(node, label: string, path: number[] = []): number[] | null {
    if (node?.attrs?.["aria-label"] === label) return path;
    for (const [index, child] of (node?.children ?? []).entries()) {
      const found = find(child, label, [...path, index]);
      if (found) return found;
    }
    return null;
  }
  // What a page sends as someone types in the new todo's field.
  function type(page: Page) {
    page.field++;
    const event = { path: page.path, name: "input", event: { target: { value: `Draft ${page.field}` } } };
    page.socket.send(JSON.stringify({ event, seen: page.seq, field: page.field }));
  }
  // Once the server answers a ping, it has handled what came before it, and
  // a frame later it has rendered.
  async function settled(page: Page) {
    const pongs = page.pongs;
    page.socket.send(JSON.stringify({ ping: true }));
    await until(() => page.pongs > pongs, "a pong");
    await wait(50);
  }

  const rows: string[] = [];

  // CPU: one page typing, as fast as its socket takes it, after the same
  // again to warm up, and then at steady rates for 5 seconds each.
  {
    const server = await start();
    const page = open(server.port);
    await until(() => page.mounted, "a page mounts");
    for (const measured of [false, true]) {
      const count = 20_000;
      const before = await server.cpu();
      for (let i = 0; i < count; i++) type(page);
      await settled(page);
      const used = (await server.cpu()) - before;
      // Frames wait while events keep coming, so this is nearly all events.
      if (measured) rows.push(`| ${count.toLocaleString("en")} input events, as fast as they come | ${(used / count).toFixed(0)} µs each |`);
    }
    for (const rate of [60, 250, 1000]) {
      const before = await server.cpu();
      const frames = page.frames;
      const start = performance.now();
      let sent = 0;
      while (performance.now() - start < 5000) {
        const due = Math.floor(((performance.now() - start) * rate) / 1000);
        for (; sent < due; sent++) type(page);
        await wait(4);
      }
      await settled(page);
      const used = (await server.cpu()) - before;
      const elapsed = performance.now() - start;
      rows.push(`| ${rate.toLocaleString("en")} input events a second | ${((used / (elapsed * 1000)) * 100).toFixed(1)}% of a core, with ${Math.round(((page.frames - frames) * 1000) / elapsed)} frames a second |`);
    }
    server.stop();
  }

  // Memory: idle sessions, and busy ones that have each been sent 300
  // frames, so they keep as many messages to replay and views to route
  // events with as they ever do. Each in a fresh server.
  const kib = (bytes: number) => `${Math.round(bytes / 1024).toLocaleString("en")} KiB`;
  for (const [label, count, frames] of [
    ["idle", sessions, 0],
    ["busy, after 300 frames each", Math.max(1, Math.round(sessions / 5)), 300],
  ] as const) {
    const server = await start();
    const base = await server.memory();
    const pages: Page[] = [];
    for (let i = 0; i < count; i++) {
      pages.push(open(server.port));
      if (i % 100 === 99) await until(() => pages.every((page) => page.mounted), "pages mount");
    }
    await until(() => pages.every((page) => page.mounted), "pages mount");
    for (let round = 0; round < frames; round++) {
      const before = pages.map((page) => page.frames);
      for (const page of pages) type(page);
      await until(() => pages.every((page, i) => page.frames > before[i]), "every page gets a frame");
    }
    const after = await server.memory();
    if (after.sessions !== count) throw new Error(`Expected ${count} sessions, found ${after.sessions}`);
    rows.push(`| ${count.toLocaleString("en")} sessions, ${label} | ${kib((after.memory - base.memory) / count)} each, ${kib((after.heap - base.heap) / count)} of it in the JavaScript heap |`);
    for (const page of pages) page.socket.terminate();
    server.stop();
  }

  console.log(`The todos example with 20 todos, on ${process.release.name} ${process.version}, ${process.arch}:\n`);
  console.log("| What the pages do | What it costs the server |\n|---|---|");
  for (const row of rows) console.log(row);
  process.exit(0);
}
