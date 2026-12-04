// Tests for what happens when connections go wrong: pages in jsdom stream a
// program through a TCP proxy that the test can silence or cut, so sockets
// die the way they do on real networks, including halfway through a patch.
//
// Usage: node server/test/reconnect.ts
// Build first: cd client/test/elm && elm make src/RuntimeSpec.elm --output=build/runtime.js

import { JSDOM } from "jsdom";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import net, { type AddressInfo } from "node:net";
import { WebSocket, WebSocketServer } from "ws";
import { stream } from "../../client/jorn.ts";
import { attach } from "../jorn.ts";
import { wire } from "./wire.ts";

const require = createRequire(import.meta.url);
const { Elm } = require("../../client/test/elm/build/runtime.js");

let failed = 0;
function check(condition, what, detail = {}) {
  if (!condition) {
    failed++;
    console.log(`FAILED: ${what}`, JSON.stringify(detail));
  }
}

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// Where the element with this id is in a mounted view, as events give it.
function pathTo(node, id, path = []) {
  if (node.attrs?.id === id) return path;
  for (const [index, child] of (node.children ?? []).entries()) {
    const found = pathTo(child, id, [...path, index]);
    if (found) return found;
  }
  return null;
}

async function until(condition, what, detail = () => ({}), ms = 3000) {
  const end = Date.now() + ms;
  while (!condition()) {
    if (Date.now() > end) {
      check(false, `timed out: ${what}`, detail());
      return false;
    }
    await wait(5);
  }
  return true;
}

const lines = [];
const log = { info: (line) => lines.push(line), warn: (line) => lines.push(line), error: (line) => lines.push(line) };

const server = createServer((request, response) => response.writeHead(404).end());
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const port = (server.address() as AddressInfo).port;

// Fast settings, so the test doesn't wait on production timeouts.
const common = { program: Elm.RuntimeSpec, flags: ({ page }) => page, heartbeat: 100, log };
const app = attach(server, { ...common, path: "/app" });
const short = attach(server, { ...common, path: "/short", replay: 1 });
const brief = attach(server, { ...common, path: "/brief", linger: 50 });
const limited = attach(server, { ...common, path: "/limited", maxSessions: 1, maxMessagesPerSecond: 50 });
const paced = attach(server, { ...common, path: "/paced", maxMessagesPerSecond: 10 });
const patient = attach(server, { ...common, path: "/patient", heartbeat: 60_000 });
const closing = attach(server, { ...common, path: "/closing" });
const open = attach(server, { ...common, path: "/open", maxMessagesPerSecond: Infinity });

// A TCP proxy between the pages and the server. `silence` stops bytes in
// one or both directions without closing anything, `cut` kills every
// connection, `refuse` turns new ones away, and `hold` lets new ones in but
// passes nothing through them, like a connection the network dropped
// without a word.
function proxy() {
  const pairs = new Set<{ page: net.Socket; upstream: net.Socket; up: boolean; down: boolean }>();
  let refusing = false;
  let holding = false;
  const relay = net.createServer((page) => {
    if (refusing) {
      page.destroy();
      return;
    }
    const upstream = net.connect(port, "127.0.0.1");
    const pair = { page, upstream, up: !holding, down: !holding };
    pairs.add(pair);
    page.on("data", (data) => pair.up && upstream.write(data));
    upstream.on("data", (data) => pair.down && page.write(data));
    const end = () => {
      page.destroy();
      upstream.destroy();
      pairs.delete(pair);
    };
    for (const socket of [page, upstream]) {
      socket.on("close", end);
      socket.on("error", end);
    }
  });
  return {
    listen: () => new Promise<void>((resolve) => relay.listen(0, "127.0.0.1", resolve)),
    get origin() {
      return `http://127.0.0.1:${(relay.address() as AddressInfo).port}`;
    },
    silence({ up = true, down = true } = {}) {
      for (const pair of pairs) {
        if (up) pair.up = false;
        if (down) pair.down = false;
      }
    },
    cut() {
      for (const pair of [...pairs]) {
        pair.page.destroy();
        pair.upstream.destroy();
      }
    },
    set refusing(value) {
      refusing = value;
    },
    set holding(value) {
      holding = value;
    },
    close: () => new Promise((resolve) => relay.close(resolve)),
  };
}

const network = proxy();
await network.listen();

function page(path, { flags = 3, heartbeat = 100, effects = {} } = {}) {
  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${network.origin}/` });
  const { document } = window;
  const container = document.getElementById("app");
  const app = stream(container, path, { flags, heartbeat, effects });
  const $ = (id) => document.getElementById(id);
  const click = (id) => $(id).dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  const status = () => container.getAttribute("data-jorn-connection");
  const answers = () => [...($("answers")?.children ?? [])].map((item) => item.textContent);
  return { window, document, container, app, $, click, status, answers };
}

// A `later` for Effect.call that answers when the test says.
function deferred() {
  const pending = [];
  return { pending, later: () => new Promise((resolve) => pending.push(resolve)) };
}

// ---- A dropped connection resumes the session and replays what it missed ----

{
  const p = page("/app");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  check(p.status() === "open", "says it's open", { status: p.status() });
  p.click("increment");
  await until(() => p.$("increment").textContent === "4", "a click");
  const button = p.$("increment");

  // The patch for this click never arrives, then the connection dies.
  network.silence({ up: false });
  p.click("increment");
  await wait(40);
  check(p.$("increment").textContent === "4", "the patch is lost in transit");
  network.cut();
  await until(() => p.status() === "reconnecting", "notices the drop");
  await until(() => p.$("increment").textContent === "5", "the missed patch is replayed after reconnecting");
  check(p.$("increment") === button, "replaying keeps the page's DOM nodes");
  check(p.status() === "open", "open again", { status: p.status() });
  check(app.sessions === 1, "still one session", { sessions: app.sessions });
  check(lines.some((line) => /session \d+ resumed, 1 messages behind/.test(line)), "the log says it resumed", { lines });

  p.click("increment");
  await until(() => p.$("increment").textContent === "6", "and it keeps working");
  p.app.close();
  await until(() => app.sessions === 0, "closing on purpose ends the session straight away");
  p.window.close();
}

// ---- Too far behind to replay: the whole view comes again ---------------------

{
  const p = page("/short");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  const button = p.$("increment");
  network.silence({ up: false });
  for (let i = 0; i < 3; i++) {
    p.click("increment");
    await wait(30); // One render each.
  }
  network.cut();
  await until(() => p.$("increment")?.textContent === "6", "a page too far behind gets the whole view");
  check(p.$("increment") === button, "by mounting it again, which adopts the page's DOM nodes");
  check(lines.some((line) => line.includes("too far behind to catch up")), "the log says why", { lines });
  p.click("increment");
  await until(() => p.$("increment").textContent === "7", "and it keeps working");
  p.app.close();
  p.window.close();
}

// ---- A session that ended starts over ---------------------------------------------

{
  const p = page("/brief");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  p.click("increment");
  await until(() => p.$("increment").textContent === "4", "a click");
  network.refusing = true;
  network.cut();
  await until(() => brief.sessions === 0, "a session whose page doesn't come back ends");
  check(lines.some((line) => line.includes("ended: the page didn't come back")), "and says so", { lines });
  network.refusing = false;
  await until(() => p.$("increment")?.textContent === "3" && p.status() === "open", "the page gets a fresh session, never a stale one");
  check(lines.some((line) => line.includes("in place of one that had ended")), "the log says it replaced one", { lines });
  p.click("increment");
  await until(() => p.$("increment").textContent === "4", "and the fresh session works");
  p.app.close();
  p.window.close();
}

// ---- An answer that's ready while the page is away waits for it -----------------

{
  const { pending, later } = deferred();
  const p = page("/app", { effects: { later } });
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  p.click("ask");
  await until(() => p.answers().length === 7 && pending.length === 1, "every call is answered but the one still running");
  network.refusing = true;
  network.cut();
  await until(() => p.status() === "reconnecting", "the page is away");
  pending[0]("ready while away");
  await wait(30);
  network.refusing = false;
  await until(() => p.answers().includes("later: ready while away"), "the answer arrives once the page is back in its session", () => ({ answers: p.answers() }));
  check(app.sessions === 1 && p.answers().length === 8, "the same session, every call answered once", { sessions: app.sessions, answers: p.answers() });
  p.app.close();
  p.window.close();
}

// ---- An answer for a session that's gone goes nowhere --------------------------

{
  const { pending, later } = deferred();
  const p = page("/brief", { effects: { later } });
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  p.click("ask");
  await until(() => pending.length === 1, "the call is running");
  network.refusing = true;
  network.cut();
  await until(() => brief.sessions === 0, "its session ends while the page is away");
  network.refusing = false;
  await until(() => p.$("increment")?.textContent === "3" && p.status() === "open", "the page gets a fresh session");
  p.click("ask");
  await until(() => pending.length === 2, "the fresh session's calls run, numbered from 1 again");
  pending[0]("from the old session");
  await wait(60);
  check(!p.answers().some((answer) => answer.startsWith("later")), "the old session's answer isn't taken for the new session's call", { answers: p.answers() });
  pending[1]("from the new session");
  await until(() => p.answers().includes("later: from the new session"), "the new session's own answer arrives", () => ({ answers: p.answers() }));
  p.app.close();
  p.window.close();
}

// ---- Heartbeats find connections that die silently -------------------------------

{
  // The server pings and notices. The page wouldn't for a minute.
  const p = page("/app", { heartbeat: 60_000 });
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  p.click("increment");
  await until(() => p.$("increment").textContent === "4", "a click");
  network.silence(); // Nothing gets through, and nothing closes.
  const before = lines.length;
  await until(() => lines.slice(before).some((line) => line.includes("(it stopped answering)")), "the server notices a page that stopped answering pings");
  // The page still says it's open until the close reaches it, so wait for
  // the server to see it come back on a new connection.
  await until(() => lines.slice(before).some((line) => / resumed/.test(line)), "the page comes back");
  check(p.status() === "open" && p.$("increment").textContent === "4", "where it was", { status: p.status(), count: p.$("increment").textContent });
  p.click("increment");
  await until(() => p.$("increment").textContent === "5", "to the same session");
  p.app.close();
  p.window.close();
}

{
  // The page pings and notices. The server wouldn't for a minute.
  const p = page("/patient");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  p.click("increment");
  await until(() => p.$("increment").textContent === "4", "a click");
  network.silence();
  await until(() => p.status() === "reconnecting", "the page notices a server that stopped answering");
  await until(() => p.status() === "open", "and reconnects");
  p.click("increment");
  await until(() => p.$("increment").textContent === "5", "to the same session");
  check(patient.sessions === 1, "one session, taken over from the dead socket", { sessions: patient.sessions });
  p.app.close();
  p.window.close();
}

// ---- What a page sends with its join waits for it ---------------------------------

{
  // A page that's back sends its join and, straight after, what the user did
  // meanwhile. Both can arrive in one packet, before the server has found the
  // session, and the event still reaches it.
  const socket = (frames = []) => {
    const ws = new WebSocket(`ws://127.0.0.1:${port}/app`, { perMessageDeflate: false });
    ws.on("message", (data) => frames.push(JSON.parse(data.toString())));
    return { ws, frames, opened: new Promise((resolve) => ws.on("open", resolve)) };
  };
  const first = socket();
  await first.opened;
  first.ws.send(JSON.stringify({ join: { protocol: 2, flags: 3 } }));
  await until(() => first.frames.some((frame) => "mount" in frame), "a page joins");
  const session = first.frames.find((frame) => "session" in frame)?.session;
  const seen = Math.max(...first.frames.filter((frame) => "seq" in frame).map((frame) => frame.seq));
  const path = pathTo(first.frames.find((frame) => "mount" in frame).mount, "increment");
  first.ws.terminate();
  await until(() => lines.some((line) => line.includes("lost its page")), "the server notices the page is gone");

  const back = await wire(port, "/app");
  back.send(JSON.stringify({ join: { protocol: 2, session, seen } }), JSON.stringify({ event: { path, name: "click", event: {} }, seen }));
  await until(
    () => back.frames.some((frame) => JSON.stringify(frame.patches ?? []).includes('"4"')),
    "a click in the same packet as the join reaches the session",
    () => ({ frames: back.frames }),
  );
  check(back.frames[0]?.session === session, "the same session", { frames: back.frames.slice(0, 2) });
  back.close();
}

// ---- A connection that never opens is given up -----------------------------------

{
  network.holding = true;
  const p = page("/app");
  await wait(450);
  check(p.$("increment") === null && p.status() !== "open", "a connection that passes nothing doesn't open", { status: p.status() });
  network.holding = false;
  await until(() => p.$("increment")?.textContent === "3", "the page gives it up after two heartbeats and connects again");
  check(app.sessions === 1, "in one session", { sessions: app.sessions });
  p.app.close();
  await until(() => app.sessions === 0, "which ends when the page closes");
  p.window.close();
  network.cut();
}

// ---- A page that misses a message comes back for it --------------------------------

{
  // A server that skips a number, as when a message goes missing on the way.
  const fake = createServer();
  const sockets = new WebSocketServer({ server: fake });
  const joins = [];
  sockets.on("connection", (socket) => {
    socket.on("message", (data) => {
      const message = JSON.parse(data.toString());
      if (!message.join) return;
      joins.push(message.join);
      socket.send(JSON.stringify({ session: "kept" }));
      if (joins.length === 1) {
        socket.send(JSON.stringify({ seq: 1, mount: { tag: "p", attrs: { id: "said" }, children: [{ text: "one" }] } }));
        socket.send(JSON.stringify({ seq: 3, patches: [{ op: "set-text", path: [0], text: "three" }], instructions: [] }));
      } else {
        socket.send(JSON.stringify({ seq: 2, patches: [{ op: "set-text", path: [0], text: "two" }], instructions: [] }));
      }
    });
  });
  await new Promise<void>((resolve) => fake.listen(0, "127.0.0.1", resolve));
  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", {
    url: `http://127.0.0.1:${(fake.address() as AddressInfo).port}/`,
  });
  const warn = console.warn;
  console.warn = () => {};
  const gapped = stream(window.document.getElementById("app"), "/", { heartbeat: 100 });
  await until(() => joins.length === 2, "a page that gets a message past the next one comes back");
  console.warn = warn;
  check(joins[1]?.session === "kept" && joins[1]?.seen === 1, "for what came after the last one it applied", { join: joins[1] });
  await until(() => window.document.getElementById("said")?.textContent === "two", "and applies it");
  gapped.close();
  window.close();
  sockets.close();
  fake.closeAllConnections();
  await new Promise((resolve) => fake.close(resolve));
}

// ---- A page that loses track asks for the whole view -------------------------------

{
  const p = page("/app");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  const warnings = [];
  const warn = console.warn;
  console.warn = (line) => warnings.push(line);
  p.$("increment").firstChild.remove(); // Something else changed the page.
  p.click("increment");
  await until(() => p.$("increment")?.textContent === "4", "a patch that doesn't fit gets the whole view instead");
  console.warn = warn;
  check(warnings.some((line) => line.includes("Asking the server for the whole view")), "and says so", { warnings });
  p.click("increment");
  await until(() => p.$("increment").textContent === "5", "and it keeps working");
  p.app.close();
  p.window.close();
}

// ---- A whole view that doesn't fit isn't asked for again ---------------------------

{
  const p = page("/app");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  const warnings = [];
  const errors = [];
  const { warn, error } = console;
  console.warn = (line) => warnings.push(String(line));
  console.error = (line) => errors.push(String(line));
  try {
    p.document.createTextNode = () => {
      throw new p.window.DOMException("refused", "NotSupportedError");
    };
    p.$("increment").firstChild.remove();
    p.click("increment");
    await until(() => errors.some((line) => line.includes("the page can't show this view")), "the whole view doesn't fit either", () => ({ warnings, errors }));
    await wait(300);
    check(warnings.filter((line) => line.includes("Asking the server for the whole view")).length === 1, "the page asks once, not over and over", { warnings });
    check(errors.length === 1, "and waits", { errors });
    delete p.document.createTextNode;
    // A new connection is a new chance.
    network.cut();
    await until(() => p.$("increment")?.textContent === "4", "after reconnecting, the page asks again and is whole", () => ({ html: p.container.innerHTML }));
    p.click("increment");
    await until(() => p.$("increment").textContent === "5", "and it keeps working");
  } finally {
    console.warn = warn;
    console.error = error;
  }
  p.app.close();
  p.window.close();
}

// ---- Closing the server ----------------------------------------------------------

{
  const p = page("/closing");
  await until(() => p.$("increment")?.textContent === "3", "mounts");
  const mark = lines.length;
  await closing.close();
  await until(() => p.status() === "reconnecting", "the page notices the server closed");
  check(closing.sessions === 0, "closing ends every session", { sessions: closing.sessions });
  check(!lines.slice(mark).some((line) => line.includes("lost its page")), "without waiting for their pages to come back", { lines: lines.slice(mark) });
  p.app.close();
  p.window.close();
}

// ---- Limits ----------------------------------------------------------------------

function closed(socket) {
  return new Promise((resolve) => {
    socket.on("close", (code) => resolve(code));
    socket.on("error", () => {});
  });
}

{
  const first = new WebSocket(`ws://127.0.0.1:${port}/limited`);
  await new Promise((resolve) => first.on("open", resolve));
  first.send(JSON.stringify({ join: { protocol: 2, flags: 1 } }));
  await until(() => limited.sessions === 1, "the first session starts");

  const second = new WebSocket(`ws://127.0.0.1:${port}/limited`);
  second.on("open", () => second.send(JSON.stringify({ join: { protocol: 2, flags: 1 } })));
  check((await closed(second)) === 1013, "past maxSessions, a page is told to try later");

  const flooded = closed(first);
  for (let i = 0; i < 500; i++) first.send(JSON.stringify({ painted: true }));
  check((await flooded) === 1008, "a page sending too fast is closed");
  check(lines.some((line) => line.includes("more than 50 messages a second")), "and the log says why", { lines });
  await until(() => limited.sessions === 0, "and its session is gone after the page");
}

{
  // A page's events count toward its limit, but the `painted` messages the
  // server asks for don't: an app that waits for its paints, like one that
  // measures what it drew, doesn't use up its page's limit twice as fast.
  const frames = [];
  const page = new WebSocket(`ws://127.0.0.1:${port}/paced`);
  page.on("message", (data) => frames.push(JSON.parse(data.toString())));
  const ended = closed(page);
  await new Promise((resolve) => page.on("open", resolve));
  page.send(JSON.stringify({ join: { protocol: 2, flags: 1 } }));
  await until(() => frames.some((frame) => "mount" in frame), "a page joins");
  const path = pathTo(frames.find((frame) => "mount" in frame).mount, "open");
  const newest = () => Math.max(...frames.filter((frame) => "seq" in frame).map((frame) => frame.seq));
  // 15 events and the join are within the burst of 20, and with their 15
  // paints they wouldn't be.
  let painted = 0;
  for (let round = 0; round < 15 && page.readyState === page.OPEN; round++) {
    const from = frames.length;
    page.send(JSON.stringify({ event: { path, name: "click", event: {} }, seen: newest() }));
    if (!(await until(() => frames.slice(from).some((frame) => frame.painted === true), "the program asks to hear when its patch is painted"))) break;
    page.send(JSON.stringify({ painted: true }));
    painted++;
  }
  await wait(50);
  check(painted === 15 && page.readyState === page.OPEN && paced.sessions === 1, "painted messages the server asked for don't count toward a page's limit", {
    painted,
    state: page.readyState,
    lines: lines.slice(-2),
  });
  for (let i = 0; i < 40; i++) page.send(JSON.stringify({ painted: true }));
  check((await ended) === 1008, "and ones it didn't ask for do");
  await until(() => paced.sessions === 0, "and the session ends with the page");
}

{
  // By default, a page that floods the server is closed, at 1,000 messages a
  // second with bursts of twice that.
  const frames = [];
  const page = new WebSocket(`ws://127.0.0.1:${port}/app`);
  page.on("message", (data) => frames.push(JSON.parse(data.toString())));
  await new Promise((resolve) => page.on("open", resolve));
  page.send(JSON.stringify({ join: { protocol: 2, flags: 1 } }));
  await until(() => frames.some((frame) => "mount" in frame), "a page joins a server with the default limit");
  const flooded = Promise.race([closed(page), new Promise((resolve) => setTimeout(resolve, 5000, "still open").unref?.())]);
  for (let i = 0; i < 5000; i++) page.send(JSON.stringify({ painted: true }));
  const code = await flooded;
  check(code === 1008, "by default, a page sending more than 1,000 messages a second is closed", { code });
  check(lines.some((line) => line.includes("more than 1000 messages a second")), "and the log says why", { lines });
  await until(() => app.sessions === 0, "and its session is gone after the page");
}

{
  // With `maxMessagesPerSecond: Infinity`, and no other limit set, nothing a
  // page sends is turned away for its pace or its size, and its events still
  // work after it.
  const frames = [];
  const page = new WebSocket(`ws://127.0.0.1:${port}/open`);
  page.on("message", (data) => frames.push(JSON.parse(data.toString())));
  let code = 0;
  page.on("close", (closedWith) => (code = closedWith));
  await new Promise((resolve) => page.on("open", resolve));
  page.send(JSON.stringify({ join: { protocol: 2, flags: 1 } }));
  await until(() => frames.some((frame) => "mount" in frame), "a page joins a server with no limits");
  const path = pathTo(frames.find((frame) => "mount" in frame).mount, "open");
  const newest = () => Math.max(...frames.filter((frame) => "seq" in frame).map((frame) => frame.seq));
  for (let i = 0; i < 3000; i++) page.send(JSON.stringify({ painted: true }));
  page.send(JSON.stringify({ painted: true, padding: "x".repeat(3 << 20) }));
  const from = frames.length;
  page.send(JSON.stringify({ event: { path, name: "click", event: {} }, seen: newest() }));
  await until(() => frames.slice(from).some((frame) => "seq" in frame), "the page's event still gets its patch", () => ({ code }), 10_000);
  check(page.readyState === page.OPEN && code === 0, "with no limits, a page may send fast and send big", { code, state: page.readyState });
  page.close(1000);
  await until(() => open.sessions === 0, "and it leaves as usual");
}

await Promise.all([app.close(), short.close(), brief.close(), limited.close(), paced.close(), patient.close(), open.close()]);
await network.close();
await new Promise((resolve) => server.close(resolve));

if (failed) {
  console.log(`FAILED: ${failed} problems`);
  process.exit(1);
}
console.log("PASSED: pages resume their sessions after drops, catch up or remount, start over when a session is gone, and limits hold.");
