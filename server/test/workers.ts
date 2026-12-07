// Tests for sessions in worker threads: `attach` given the compiled
// program's file. Sessions spread over the workers, a busy one doesn't hold
// up another worker's, a worker that stops takes only its own sessions with
// it, `maxUpdateTime` replaces a worker that's busy too long, and ports,
// server effects and reconnects work across threads.
//
// Usage: node server/test/workers.ts
// Build first: cd server/test/elm && elm make src/IsolationSpec.elm --optimize --output=build/isolation.js

import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { WebSocket } from "ws";
import { attach } from "../jorn.ts";

const file = new URL("./elm/build/isolation.js", import.meta.url);

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
async function until(condition, what, ms = 5000) {
  const end = Date.now() + ms;
  while (!condition()) {
    if (Date.now() > end) {
      check(false, `timed out: ${what}`);
      return false;
    }
    await wait(5);
  }
  return true;
}
function quietLog() {
  if (process.env.SHOW) return { lines: [] as string[], info: () => {}, warn: (line) => (console.log("W", line), 0), error: (line) => (console.log("E", line), 0) } as any;
  const lines: string[] = [];
  return { lines, info: () => {}, warn: (line) => lines.push(line), error: (line) => lines.push(line) };
}

// The buttons, by their place in the view.
const ADD = [0];
const SPIN = [1];
const FOREVER = [2];
const THROW = [3];
const FOCUS = [4];
const ASK = [5];

type Page = {
  socket: WebSocket;
  messages: any[];
  closed: Promise<{ code: number; reason: string }>;
  session: () => string | undefined;
  seen: () => number;
  click: (path: number[]) => void;
  // The newest text the view showed at `path`, from the mount or a patch.
  text: (path: number[]) => string | undefined;
};

function open(port: number, path: string, join: Record<string, unknown>): Promise<Page> {
  const socket = new WebSocket(`ws://127.0.0.1:${port}${path}`);
  const messages: any[] = [];
  const closed = new Promise<{ code: number; reason: string }>((resolve) => socket.on("close", (code, reason) => resolve({ code, reason: reason.toString() })));
  socket.on("error", () => {});
  socket.on("message", (data) => messages.push(JSON.parse(data.toString())));
  const seen = () => Math.max(0, ...messages.filter((message) => Number.isInteger(message.seq)).map((message) => message.seq));
  const page: Page = {
    socket,
    messages,
    closed,
    session: () => messages.find((message) => typeof message.session === "string")?.session,
    seen,
    click: (at) => socket.send(JSON.stringify({ event: { path: at, name: "click", event: {} }, seen: seen() })),
    text(at) {
      let found: string | undefined;
      for (const message of messages) {
        if (message.mount) {
          let node = message.mount;
          for (const index of at) node = node?.children?.[index];
          found = node?.text ?? found;
        }
        for (const patch of message.patches ?? []) {
          if (patch.op === "set-text" && JSON.stringify(patch.path) === JSON.stringify(at)) found = patch.text;
        }
      }
      return found;
    },
  };
  return new Promise((resolve) => socket.on("open", () => {
    socket.send(JSON.stringify({ join: { protocol: 2, ...join } }));
    resolve(page);
  }));
}

const server = createServer((request, response) => response.writeHead(404).end());
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const { port } = server.address() as AddressInfo;

// ---- Options ------------------------------------------------------------------

{
  const { createRequire } = await import("node:module");
  const { Elm } = createRequire(import.meta.url)("./elm/build/isolation.js");
  let error: unknown = null;
  try {
    attach(server, { program: Elm.IsolationSpec, workers: 2 });
  } catch (thrown) {
    error = thrown;
  }
  check(error instanceof TypeError && /file/.test((error as Error).message), "workers need the program's file", { error: String(error) });
  error = null;
  try {
    attach(server, { program: new URL("./elm/build/nothing.js", import.meta.url) });
  } catch (thrown) {
    error = thrown;
  }
  check(error instanceof TypeError && /no compiled program/.test((error as Error).message), "a file that isn't there is refused at once", { error: String(error) });
  error = null;
  try {
    attach(server, { program: file, workers: 0 });
  } catch (thrown) {
    error = thrown;
  }
  check(error instanceof TypeError, "workers must be 1 or more", { error: String(error) });
}

// ---- Sessions, ports and effects across threads ---------------------------------

const log = quietLog();
const sessions: { flags: unknown; ports: any; pongs: number[]; ended: number }[] = [];
const app = attach(server, {
  program: file,
  module: "IsolationSpec",
  path: "/app",
  workers: 2,
  flags: ({ page }) => page,
  effects: {
    double: (payload, { flags, request }) => (typeof request?.headers.host === "string" ? payload * 2 + 0 * (flags as number) : -1),
  },
  onSession({ ports, flags }) {
    const entry = { flags, ports, pongs: [] as number[], ended: 0 };
    ports.pong.subscribe((value: number) => entry.pongs.push(value));
    sessions.push(entry);
    return () => entry.ended++;
  },
  log,
});

{
  const page = await open(port, "/app", { flags: 5 });
  await until(() => page.text([0, 0]) === "5", "a session on a worker mounts with its flags");
  page.click(ADD);
  await until(() => page.text([0, 0]) === "6", "and answers an event");
  page.click(ASK);
  await until(() => page.text([6, 0]) === "12", "a server effect runs on the main thread with the request, and answers");

  check(sessions.length === 1 && JSON.stringify(Object.keys(sessions[0].ports).sort()) === '["ping","pong"]', "onSession gets the program's ports", { ports: Object.keys(sessions[0]?.ports ?? {}) });
  sessions[0].ports.ping.send(100);
  await until(() => sessions[0].pongs.length === 1, "server code sends to a port, and hears back on another");
  check(sessions[0].pongs[0] === 106, "with what the program sent", { pongs: sessions[0].pongs });

  // A page that drops its connection comes back to the same session.
  const id = page.session();
  const seen = page.seen();
  page.socket.terminate();
  await wait(50);
  const back = await open(port, "/app", { flags: 5, session: id, seen: seen - 1 });
  await until(() => back.session() === id, "a page that reconnects gets its session back");
  await until(() => back.messages.some((message) => message.seq === seen), "and the messages it missed");
  back.click(ADD);
  await until(() => back.text([0, 0]) === "7", "and the session carries on where it was");
  back.socket.close(1000);
  await until(() => sessions[0].ended === 1, "onSession's cleanup runs when the session ends");
  await until(() => app.sessions === 0, "and the session is gone");
}

// ---- A busy session holds up only its own worker --------------------------------

{
  const busy = await open(port, "/app", { flags: 0 });
  const other = await open(port, "/app", { flags: 0 });
  await until(() => busy.text([0, 0]) === "0" && other.text([0, 0]) === "0", "two pages mount");
  busy.click(SPIN);
  await wait(20);
  const started = performance.now();
  other.click(ADD);
  await until(() => other.text([0, 0]) === "1", "the other page answers while one spins");
  const took = performance.now() - started;
  const spinning = busy.messages.length;
  await until(() => busy.messages.length > spinning, "the busy one finishes", 20_000);
  const spun = performance.now() - started;
  check(took < spun / 4, "a page on another worker isn't held up by a busy one", { took, spun });
  busy.socket.close(1000);
  other.socket.close(1000);
  await until(() => app.sessions === 0, "both end");
}

// ---- A worker that stops takes only its own sessions --------------------------------

for (const [path, what] of [
  [THROW, "a throw while Elm runs a command"],
  [FOCUS, "Browser.Dom"],
] as const) {
  log.lines.length = 0;
  const victim = await open(port, "/app", { flags: 1 });
  const bystander = await open(port, "/app", { flags: 2 });
  await until(() => victim.text([0, 0]) === "1" && bystander.text([0, 0]) === "2", "two pages mount");
  victim.click(path);
  const { code } = await victim.closed;
  check(code === 1011, `${what} closes its page with 1011`, { code });
  await until(() => log.lines.some((line) => line.includes("worker thread stopped with an error")), `${what}: the stopped worker is logged`, 6000);
  bystander.click(ADD);
  await until(() => bystander.text([0, 0]) === "3", `${what}: a session on another worker carries on`);
  const fresh = await open(port, "/app", { flags: 4 });
  await until(() => fresh.text([0, 0]) === "4", `${what}: a new page gets a session on a new worker`);
  fresh.click(ADD);
  await until(() => fresh.text([0, 0]) === "5", `${what}: and it runs`);
  bystander.socket.close(1000);
  fresh.socket.close(1000);
  await until(() => app.sessions === 0, "they end");
}

// A program name the file doesn't have.
{
  const quiet = quietLog();
  const wrong = attach(server, { program: file, module: "Nope", path: "/wrong", workers: 1, log: quiet });
  const page = await open(port, "/wrong", {});
  check((await page.closed).code === 1011, "a module the file doesn't have turns the page away");
  check(quiet.lines.some((line) => line.includes("Nope")), "and says why", { lines: quiet.lines });
  await wrong.close();
}

await app.close();

// ---- maxUpdateTime ----------------------------------------------------------------

{
  const quiet = quietLog();
  const guarded = attach(server, { program: file, module: "IsolationSpec", path: "/guarded", workers: 1, maxUpdateTime: 300, flags: ({ page }) => page, log: quiet });
  const stuck = await open(port, "/guarded", { flags: 1 });
  await until(() => stuck.text([0, 0]) === "1", "a page mounts");
  const started = performance.now();
  stuck.click(FOREVER);
  const { code } = await stuck.closed;
  const took = performance.now() - started;
  check(code === 1011 && took < 2000, "a worker busy past maxUpdateTime is replaced, and its page told", { code, took });
  check(quiet.lines.some((line) => line.includes("busy for more than 300 ms")), "and says why", { lines: quiet.lines });
  const next = await open(port, "/guarded", { flags: 7 });
  await until(() => next.text([0, 0]) === "7", "the next page gets a new worker");
  next.socket.close(1000);
  await guarded.close();
}

await new Promise((resolve) => server.close(resolve));

if (failed) {
  console.log(`${failed} failed`);
  process.exit(1);
}
console.log("PASSED: sessions in worker threads spread over them, a busy one holds up only its own worker, a worker that stops takes only its own sessions, maxUpdateTime replaces one that's busy too long, and ports, server effects and reconnects cross threads.");
process.exit(0);
