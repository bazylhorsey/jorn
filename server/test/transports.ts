// Tests for server components over server-sent events and long polling, for
// hosts and proxies that don't allow websockets. Pages in jsdom stream a
// program through a TCP proxy that the test can silence or cut, as in
// reconnect.ts, and plain requests check what the server answers.
//
// Usage: node server/test/transports.ts
// Build first: cd client/test/elm && elm make src/RuntimeSpec.elm --output=build/runtime.js

import { JSDOM } from "jsdom";
import { createServer, get, type IncomingMessage } from "node:http";
import { createRequire } from "node:module";
import net, { type AddressInfo } from "node:net";
import { WebSocket } from "ws";
import { defineServerComponent, stream } from "../../client/jorn.ts";
import { attach } from "../jorn.ts";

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
  if (node?.attrs?.id === id) return path;
  for (const [index, child] of (node?.children ?? []).entries()) {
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

// The app's own handler, which still gets every request that isn't Jorn's.
const server = createServer((request, response) => response.writeHead(200, { "content-type": "text/plain" }).end(`app: ${request.method} ${request.url}`));
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const port = (server.address() as AddressInfo).port;
const origin = `http://127.0.0.1:${port}`;

// Fast settings, so the test doesn't wait on production timeouts.
const common = { program: Elm.RuntimeSpec, flags: ({ page }) => page, heartbeat: 100, poll: 200, log };
const app = attach(server, { ...common, path: "/app" });
const brief = attach(server, { ...common, path: "/brief", linger: 50 });
const limited = attach(server, { ...common, path: "/limited", maxSessions: 1, maxMessagesPerSecond: 50, maxPayload: 1 << 20 });
const paced = attach(server, { ...common, path: "/paced", maxMessagesPerSecond: 10 });
const guarded = attach(server, {
  ...common,
  path: "/guarded",
  origins: ["https://friend.example"],
  authorize: ({ csrfToken }) => csrfToken === "secret",
});
// It only notices a page that stops asking after a minute, so the one that
// notices a page that stops reading is maxBuffered.
const tight = attach(server, { ...common, path: "/tight", heartbeat: 60_000, maxBuffered: 512 * 1024 });
// No limits, and a page that doesn't poll while it sends isn't taken for gone.
const open = attach(server, { ...common, path: "/open", heartbeat: 60_000, maxMessagesPerSecond: Infinity });
const websocketsOnly = attach(server, { ...common, path: "/websockets-only", transports: ["websocket"] });
const httpOnly = attach(server, { ...common, path: "/http-only", transports: ["sse", "polling"] });
const closers = {
  sse: attach(server, { ...common, path: "/closing-sse" }),
  polling: attach(server, { ...common, path: "/closing-polling" }),
};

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

function page(path: string, { transport = "sse", flags = 3, heartbeat = 100, csrfToken = undefined } = {}) {
  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${network.origin}/` });
  const { document } = window;
  const container = document.getElementById("app");
  const app = stream(container, path, { flags, heartbeat, csrfToken, transport: transport as "sse" | "polling" });
  const $ = (id) => document.getElementById(id);
  const click = (id) => $(id).dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  const status = () => container.getAttribute("data-jorn-connection");
  return { window, document, container, app, $, click, status };
}

// Plain requests, as a page would make them.
const at = (path, query) => `${origin}${path}?${new URLSearchParams(query)}`;
const join = (path, transport, body: unknown = { join: { protocol: 2, flags: 1 } }, headers = {}) =>
  fetch(at(path, { jorn: "join", transport }), { method: "POST", body: JSON.stringify(body), headers });
const send = (path, link, messages, n?: number) =>
  fetch(at(path, { jorn: "send", link, ...(n === undefined ? {} : { n: String(n) }) }), { method: "POST", body: JSON.stringify(messages) });
const poll = async (path, link, got?: number) => {
  const response = await fetch(at(path, { jorn: "poll", link, ...(got === undefined ? {} : { got: String(got) }) }));
  return { status: response.status, body: await response.json() };
};

for (const transport of ["sse", "polling"]) {
  // ---- The session works, and resumes after a drop with what it missed ----------

  {
    const p = page("/app", { transport });
    await until(() => p.$("increment")?.textContent === "3", `${transport}: mounts`);
    check(p.status() === "open", `${transport}: says it's open`, { status: p.status() });
    p.click("increment");
    await until(() => p.$("increment").textContent === "4", `${transport}: an event goes up and its patch comes down`);
    const button = p.$("increment");

    // The patch for this click never arrives, then every connection dies.
    network.silence({ up: false });
    p.click("increment");
    await wait(40);
    check(p.$("increment").textContent === "4", `${transport}: the patch is lost in transit`);
    network.cut();
    await until(() => p.$("increment").textContent === "5", `${transport}: the missed patch is replayed after reconnecting`);
    check(p.$("increment") === button, `${transport}: replaying keeps the page's DOM nodes`);
    check(p.status() === "open", `${transport}: open again`, { status: p.status() });
    check(app.sessions === 1, `${transport}: still one session`, { sessions: app.sessions });

    // Quiet for a while: the page's pings and the server's polls keep it going.
    await wait(450);
    p.click("increment");
    await until(() => p.$("increment").textContent === "6", `${transport}: it keeps working after a quiet spell`);
    check(app.sessions === 1, `${transport}: in the same session`, { sessions: app.sessions });

    p.app.close();
    await until(() => app.sessions === 0, `${transport}: closing on purpose ends the session straight away`);
    p.window.close();
  }

  // ---- A burst of messages arrives whole and in order ---------------------------

  {
    const p = page("/app", { transport });
    await until(() => p.$("increment")?.textContent === "3", `${transport}: mounts`);
    p.click("open");
    await until(() => p.$("field"), `${transport}: the field appears`);
    // About 80 KiB, so it goes up in several POSTs.
    for (let i = 1; i <= 40; i++) {
      p.$("field").value = `${i} ${"x".repeat(2000)}`;
      p.$("field").dispatchEvent(new p.window.Event("input", { bubbles: true }));
    }
    await until(() => p.$("name").textContent.startsWith("40 "), `${transport}: a burst of input arrives, in order`, () => ({
      name: p.$("name").textContent.slice(0, 10),
    }));
    p.click("increment");
    await until(() => p.$("increment").textContent === "4", `${transport}: and the page keeps going`);
    check(app.sessions === 1, `${transport}: in one session`, { sessions: app.sessions });
    p.app.close();
    await until(() => app.sessions === 0, `${transport}: which ends with the page`);
    p.window.close();
  }

  // ---- A session that ended starts over -----------------------------------------

  {
    const p = page("/brief", { transport });
    await until(() => p.$("increment")?.textContent === "3", `${transport}: mounts`);
    p.click("increment");
    await until(() => p.$("increment").textContent === "4", `${transport}: a click`);
    network.refusing = true;
    network.cut();
    await until(() => brief.sessions === 0, `${transport}: a session whose page doesn't come back ends`);
    check(lines.some((line) => line.includes("ended: the page didn't come back")), `${transport}: and says so`, { lines });
    network.refusing = false;
    await until(() => p.$("increment")?.textContent === "3" && p.status() === "open", `${transport}: the page gets a fresh session`);
    p.click("increment");
    await until(() => p.$("increment").textContent === "4", `${transport}: and the fresh session works`);
    p.app.close();
    p.window.close();
  }

  // ---- Connections that die silently ---------------------------------------------

  if (transport === "polling") {
    // The server notices a page that stops asking. The page wouldn't for a minute.
    const p = page("/app", { transport, heartbeat: 60_000 });
    await until(() => p.$("increment")?.textContent === "3", `${transport}: mounts`);
    const before = lines.length;
    network.silence();
    await until(() => lines.slice(before).some((line) => line.includes("(it stopped asking)")), `${transport}: the server notices a page that stopped polling`);
    network.cut();
    await until(() => lines.slice(before).some((line) => / resumed/.test(line)), `${transport}: the page comes back`);
    // The server may say so before its answer to the join reaches the page.
    await until(() => p.status() === "open", `${transport}: and says it's open`, () => ({ status: p.status() }));
    check(p.$("increment").textContent === "3", `${transport}: where it was`);
    p.app.close();
    p.window.close();
  }

  {
    // The page notices a server that stops answering.
    const p = page("/app", { transport });
    await until(() => p.$("increment")?.textContent === "3", `${transport}: mounts`);
    p.click("increment");
    await until(() => p.$("increment").textContent === "4", `${transport}: a click`);
    network.silence();
    await until(() => p.status() === "reconnecting", `${transport}: the page notices a server that stopped answering`);
    await until(() => p.status() === "open", `${transport}: and reconnects`);
    p.click("increment");
    await until(() => p.$("increment").textContent === "5", `${transport}: to the same session`);
    p.app.close();
    await until(() => app.sessions === 0, `${transport}: which ends when the page closes`);
    p.window.close();
    // Connections that were silenced may still be open, waiting to be reused.
    network.cut();
  }

  {
    // A connection that never opens is given up after two heartbeats, and
    // the page tries again.
    network.holding = true;
    const p = page("/app", { transport });
    await wait(450);
    check(p.$("increment") === null && p.status() !== "open", `${transport}: a connection that passes nothing doesn't open`, { status: p.status() });
    network.holding = false;
    await until(() => p.$("increment")?.textContent === "3", `${transport}: the page gives it up and connects again`);
    check(app.sessions === 1, `${transport}: in one session`, { sessions: app.sessions });
    p.app.close();
    await until(() => app.sessions === 0, `${transport}: which ends when the page closes`);
    p.window.close();
    network.cut();
  }

  // ---- Refusals say why ----------------------------------------------------------

  {
    const warnings = [];
    const warn = console.warn;
    console.warn = (line) => warnings.push(line);
    const p = page("/guarded", { transport, csrfToken: "wrong" });
    await until(() => p.status() === "closed", `${transport}: a page that's turned away stops`, () => ({ status: p.status() }));
    console.warn = warn;
    check(
      warnings.some((line) => line.includes("turned this page away (1008: Not allowed)")),
      `${transport}: and says why, with the websocket close code`,
      { warnings },
    );
    p.window.close();

    const allowed = page("/guarded", { transport, csrfToken: "secret" });
    await until(() => allowed.$("increment")?.textContent === "3", `${transport}: a page with the right token gets in`);
    allowed.app.close();
    allowed.window.close();
  }
}

// ---- What the server answers ---------------------------------------------------------

{
  const response = await join("/app", "carrier-pigeon");
  check(response.status === 400, "a join over an unknown transport is refused", { status: response.status });
  check((await response.json()).closed?.code === 1002, "as a protocol error");

  const old = await join("/app", "polling", { join: { protocol: 1 } });
  check(old.status === 400 && (await old.json()).closed?.code === 1002, "a join for another protocol is refused", { status: old.status });

  const foreign = await join("/app", "sse", undefined, { origin: "https://elsewhere.example" });
  check(foreign.status === 403, "a page from another site is turned away", { status: foreign.status });
  check(lines.some((line) => line.includes("refused a connection from https://elsewhere.example")), "and the log says so", { lines });

  const friend = await join("/guarded", "polling", { join: { protocol: 2, csrfToken: "wrong" } }, { origin: "https://friend.example" });
  check(friend.status === 403, "authorize turns a page away", { status: friend.status });
  check((await friend.json()).closed?.code === 1008, "as a policy violation");
  check(
    friend.headers.get("access-control-allow-origin") === "https://friend.example" && friend.headers.get("access-control-allow-credentials") === "true",
    "a site that origins lets in can read the answers, and send cookies",
    { headers: Object.fromEntries(friend.headers) },
  );

  const gone = await poll("/app", "no-such-link");
  check(gone.status === 410, "an unknown link is gone", gone);

  const app = await fetch(`${origin}/app`);
  check((await app.text()) === "app: GET /app", "the app's own handler gets requests without the jorn parameter");
  const elsewhere = await fetch(`${origin}/other?jorn=join`, { method: "POST" });
  check((await elsewhere.text()) === "app: POST /other?jorn=join", "and ones for other paths");
}

{
  // An event stream, as it goes over the wire.
  const joined = await join("/app", "sse");
  const { link } = await joined.json();
  check(typeof link === "string", "a join gets a link", { link });
  const controller = new AbortController();
  const events = await fetch(at("/app", { jorn: "events", link }), { signal: controller.signal });
  check(events.headers.get("content-type") === "text/event-stream", "the event stream is one", { type: events.headers.get("content-type") });
  const reader = events.body.getReader();
  let text = "";
  const decoder = new TextDecoder();
  const end = Date.now() + 2000;
  while (!text.includes(": ping") && Date.now() < end) {
    const { value, done } = await reader.read();
    if (done) break;
    text += decoder.decode(value, { stream: true });
  }
  check(text.startsWith(": open\n\n"), "it opens with a comment, so proxies pass it on at once", { text: text.slice(0, 40) });
  check(/data: \{"session":"[^"]+"\}\n\n/.test(text), "messages are data lines", { text: text.slice(0, 200) });
  check(text.includes(": ping\n\n"), "and a comment now and then keeps it open");
  const second = await fetch(at("/app", { jorn: "events", link }));
  check(second.status === 409, "a link has one event stream", { status: second.status });
  const answer = await send("/app", link, [{ bye: true }]);
  check(answer.status === 204, "a goodbye is taken", { status: answer.status });
  const after = await send("/app", link, [{ ping: true }]);
  check(after.status === 410, "and then the link is gone", { status: after.status });
  controller.abort();
  await until(() => app.sessions === 0, "and so is its session");
}

{
  // Polls, as they go over the wire.
  const joined = await join("/app", "polling");
  const { link } = await joined.json();
  const brought = [];
  for (let polls = 0; polls < 5 && !brought.some((message) => "mount" in message); polls++) {
    const next = await poll("/app", link);
    if (next.status !== 200) break;
    brought.push(...next.body);
  }
  check("session" in (brought[0] ?? {}) && brought.some((message) => "mount" in message), "polls bring the session and then its view", { brought });
  const started = Date.now();
  const empty = await poll("/app", link);
  check(empty.status === 200 && empty.body.length === 0, "a poll with nothing to bring is answered empty", empty);
  check(Date.now() - started >= 150, "after waiting for news", { waited: Date.now() - started });
  const waiting = poll("/app", link);
  await wait(20);
  const sent = await send("/app", link, [{ ping: true }]);
  check(sent.status === 204, "the page's messages are taken", { status: sent.status });
  const news = await waiting;
  check(news.body.some((message) => message.pong === true), "and news goes to the poll that's waiting", news);
  const last = poll("/app", link);
  await wait(20);
  const bye = await send("/app", link, [{ bye: true }]);
  check(bye.status === 204, "a goodbye is taken", { status: bye.status });
  const ended = await last;
  check(ended.status === 200 && ended.body[0]?.closed?.code === 1006, "the poll that was waiting hears the link is gone", ended);
  check((await poll("/app", link)).status === 410, "and so does the next one");
  await until(() => app.sessions === 0, "and the session ends, straight away");
}

{
  // An HTTP client can send a request again when its connection dies before
  // the answer comes. A send the server took already is dropped, and a poll
  // that missed an answer closes the link, so the page comes back for it.
  const { link } = await (await join("/app", "polling")).json();
  const brought = [];
  let got = 0;
  for (let polls = 0; polls < 5 && !brought.some((message) => "mount" in message); polls++) {
    const next = await poll("/app", link, got);
    if (next.body.length > 0) got++;
    brought.push(...next.body);
  }
  const session = brought.find((message) => "session" in message)?.session;
  const mount = brought.find((message) => "mount" in message);
  const click = [{ event: { path: pathTo(mount?.mount, "increment"), name: "click", event: {} }, seen: mount?.seq }];
  const once = await send("/app", link, click, 1);
  const twice = await send("/app", link, click, 1);
  check(once.status === 204 && twice.status === 204, "a send that comes twice is answered both times", { once: once.status, twice: twice.status });
  await wait(50);
  const patched = await poll("/app", link, got);
  got++;
  const text = JSON.stringify(patched.body);
  check(text.includes('"2"') && !text.includes('"3"'), "but its events run once", { patched: patched.body });

  await send("/app", link, [{ ping: true }], 2);
  const pong = await poll("/app", link, got);
  check(pong.body.some((message) => message.pong === true), "a poll brings news", pong);
  // That answer never reached the page, whose client asks again.
  const again = await poll("/app", link, got);
  check(again.status === 200 && again.body[0]?.closed?.code === 1006, "a poll that says it missed an answer closes the link", again);
  check((await poll("/app", link, got + 1)).status === 410, "which is gone from then on");
  check(app.sessions === 1, "and its session waits for the page", { sessions: app.sessions });
  const back = await join("/app", "polling", { join: { protocol: 2, session, seen: mount?.seq } });
  const { link: relink } = await back.json();
  // The session can answer a poll before it has everything the page missed,
  // and the page asks again.
  const resumed = [];
  for (let polls = 0; polls < 5 && !JSON.stringify(resumed).includes('"2"'); polls++) {
    const next = await poll("/app", relink, polls);
    if (next.body.length === 0) break;
    resumed.push(...next.body);
  }
  check(resumed[0]?.session === session, "the page comes back to the same session", resumed);
  check(JSON.stringify(resumed).includes('"2"'), "and gets what it missed", resumed);
  await send("/app", relink, [{ bye: true }], 1);
  await until(() => app.sessions === 0, "and it ends when the page leaves");
}

{
  // By default, a page that floods the server loses its link, at 1,000
  // messages a second with bursts of twice that.
  const { link } = await (await join("/app", "polling")).json();
  await until(() => app.sessions === 1, "a page joins a server with the default limit");
  const answer = await send("/app", link, Array.from({ length: 5000 }, () => ({ painted: true })));
  check(answer.status === 410, "by default, a page sending more than 1,000 messages a second loses its link", { status: answer.status });
  const told = await poll("/app", link);
  check(told.body.at(-1)?.closed?.code === 1008, "and its next poll says why", told);
  check(lines.some((line) => line.includes("more than 1000 messages a second")), "and the log says why", { lines });
  await until(() => app.sessions === 0, "and its session is gone");
}

{
  // With `maxMessagesPerSecond: Infinity`, and no other limit set, nothing a
  // page sends is turned away for its pace or its size.
  const { link } = await (await join("/open", "polling")).json();
  await until(() => open.sessions === 1, "a page joins a server with no limits");
  const many = await send("/open", link, Array.from({ length: 3000 }, () => ({ painted: true })));
  const big = await send("/open", link, [{ painted: true, padding: "x".repeat(3 << 20) }]);
  check(many.status === 204 && big.status === 204 && open.sessions === 1, "with no limits, a page may send fast and send big", {
    many: many.status,
    big: big.status,
    sessions: open.sessions,
  });
  await send("/open", link, [{ bye: true }]);
  await until(() => open.sessions === 0, "and it leaves as usual");
}

{
  // Past maxSessions, and too many messages.
  const first = await join("/limited", "polling");
  const { link } = await first.json();
  await until(() => limited.sessions === 1, "the first session starts");
  const second = await join("/limited", "sse");
  check(second.status === 503, "past maxSessions, a page is told to try later", { status: second.status });
  check((await second.json()).closed?.code === 1013, "with the websocket code for it");

  const answer = await send("/limited", link, Array.from({ length: 500 }, () => ({ painted: true })));
  check(answer.status === 410, "a page sending too fast loses its link", { status: answer.status });
  const told = await poll("/limited", link);
  check(told.body.at(-1)?.closed?.code === 1008, "and its next poll says why", told);
  check(lines.some((line) => line.includes("more than 50 messages a second")), "and the log says why", { lines });
  await until(() => limited.sessions === 0, "and its session is gone");

  const again = await join("/limited", "polling");
  const fresh = (await again.json()).link;
  const broken = await fetch(at("/limited", { jorn: "send", link: fresh }), { method: "POST", body: "not json" });
  check(broken.status === 410, "a message that isn't JSON ends the link", { status: broken.status });
  check((await poll("/limited", fresh)).body.at(-1)?.closed?.code === 1007, "with the code for it");
  await until(() => limited.sessions === 0, "and its session");

  const third = (await (await join("/limited", "polling")).json()).link;
  const huge = await send("/limited", third, [{ text: "x".repeat(1 << 20) }]).catch((error) => error);
  check(huge.status === 413, "a message bigger than maxPayload is turned away", { status: huge.status ?? String(huge) });
  check((await poll("/limited", third)).body.at(-1)?.closed?.code === 1009, "and the link closes with the code for it");
  await until(() => limited.sessions === 0, "with its session");
  const hugeJoin = await join("/limited", "polling", { join: { protocol: 2, flags: "x".repeat(1 << 20) } });
  check(hugeJoin.status === 413, "and so is a join that big", { status: hugeJoin.status });
}

{
  // As over a websocket, the `painted` messages the server asks for don't
  // count toward a page's limit, and others do.
  const { link } = await (await join("/paced", "polling")).json();
  const brought = [];
  let got = 0;
  let sends = 0;
  const take = async () => {
    const next = await poll("/paced", link, got);
    if (next.body.length > 0) got++;
    brought.push(...next.body);
  };
  for (let polls = 0; polls < 5 && !brought.some((message) => "mount" in message); polls++) await take();
  const path = pathTo(brought.find((message) => "mount" in message)?.mount, "open");
  const newest = () => Math.max(...brought.filter((message) => "seq" in message).map((message) => message.seq));
  let painted = 0;
  for (let round = 0; round < 15; round++) {
    const from = brought.length;
    const sent = await send("/paced", link, [{ event: { path, name: "click", event: {} }, seen: newest() }], ++sends);
    if (sent.status !== 204) break;
    for (let polls = 0; polls < 5 && !brought.slice(from).some((message) => message.painted === true); polls++) await take();
    if ((await send("/paced", link, [{ painted: true }], ++sends)).status !== 204) break;
    painted++;
  }
  check(painted === 15 && paced.sessions === 1, "painted messages the server asked for don't count toward a page's limit, over HTTP", {
    painted,
    lines: lines.slice(-2),
  });
  const flood = await send("/paced", link, Array.from({ length: 40 }, () => ({ painted: true })), ++sends);
  check(flood.status === 410, "and ones it didn't ask for do", { status: flood.status });
  await until(() => paced.sessions === 0, "and the session ends with the page");
}

{
  // Only the transports the server offers.
  const sse = await join("/websockets-only", "sse");
  const refused = await sse.json();
  check(sse.status === 400 && refused.closed?.code === 1002, "a server that only takes websockets turns an event stream away", { status: sse.status, refused });
  check(refused.closed?.reason === "This server doesn't take sse", "and says so", { refused });

  const upgrade = await new Promise<number | string>((resolve) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/http-only`);
    socket.on("unexpected-response", (request, response) => {
      resolve(response.statusCode ?? 0);
      socket.terminate();
    });
    socket.on("open", () => {
      resolve("open");
      socket.terminate();
    });
    socket.on("error", () => {});
  });
  check(upgrade === 404, "one that doesn't take websockets turns a websocket away", { upgrade });
  const polled = await join("/http-only", "polling");
  const { link } = await polled.json();
  check(polled.status === 200 && typeof link === "string", "and takes the ones it offers", { status: polled.status });
  await send("/http-only", link, [{ bye: true }]);
  await until(() => httpOnly.sessions === 0, "and its session ends with a goodbye");
}

// ---- A page that doesn't read what it's sent ------------------------------------------

{
  // Each name the page sends comes back to it as a 200 KB patch.
  const name = (i) => ({ event: { path: [2], name: "input", event: { target: { value: String(i % 10).repeat(200_000) } } } });
  const open = { event: { path: [1], name: "click", event: {} } };

  // Over server-sent events, its stream stops being read.
  const { link } = await (await join("/tight", "sse")).json();
  const stalled = await new Promise<IncomingMessage>((resolve, reject) => get(at("/tight", { jorn: "events", link }), resolve).on("error", reject));
  stalled.pause();
  stalled.on("error", () => {});
  await wait(50);
  const before = lines.length;
  const stoppedReading = () => lines.slice(before).some((line) => line.includes("lost its page (it stopped reading)"));
  await send("/tight", link, [open]);
  for (let i = 0; i < 200 && !stoppedReading(); i++) {
    await send("/tight", link, [name(i)]);
    await wait(20);
  }
  check(stoppedReading(), "the server lets go of an event stream nobody reads", { lines: lines.slice(before) });
  check((await send("/tight", link, [{ ping: true }])).status === 410, "and of its link");
  stalled.destroy();

  // Polling, it stops asking, and what it hasn't asked for can't pile up.
  const polling = (await (await join("/tight", "polling")).json()).link;
  const mark = lines.length;
  await send("/tight", polling, [open]);
  const stoppedPolling = () => lines.slice(mark).some((line) => line.includes("lost its page (it stopped reading)"));
  for (let i = 0; i < 200 && !stoppedPolling(); i++) {
    await send("/tight", polling, [name(i)]);
    await wait(20);
  }
  check(stoppedPolling(), "the server lets go of a page that stops polling, before what it holds for it gets big", { lines: lines.slice(mark) });
  check((await poll("/tight", polling)).status === 410, "and of its link");
}

// ---- The element ---------------------------------------------------------------------

{
  const { window } = new JSDOM(
    `<!doctype html><html><body>
      <jorn-server-component id="polled" route="/app" transport="polling" flags="7"></jorn-server-component>
      <jorn-server-component id="odd" route="/app" transport="carrier-pigeon" flags="8"></jorn-server-component>
    </body></html>`,
    { url: `${network.origin}/` },
  );
  const warnings = [];
  const warn = console.warn;
  console.warn = (line) => warnings.push(line);
  defineServerComponent({ window: window as unknown as Window & typeof globalThis });
  const polled = window.document.getElementById("polled");
  const count = (element) => element.querySelector("#increment")?.textContent;
  await until(() => count(polled) === "7", "a <jorn-server-component> connects over its transport");
  polled.querySelector("#increment").dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  await until(() => count(polled) === "8", "and works");
  check(
    warnings.some((line) => line.includes("transport is websocket, sse or polling, not carrier-pigeon")),
    "one with a transport that doesn't exist says so",
    { warnings },
  );
  const odd = window.document.getElementById("odd");
  await until(() => count(odd) === "8", "and uses a websocket");
  console.warn = warn;
  polled.setAttribute("transport", "sse");
  await until(() => count(polled) === "7", "changing its transport reconnects, to a new session");
  polled.remove();
  odd.remove();
  await until(() => app.sessions === 0, "removing them ends their sessions");
  window.close();

  let threw = null;
  try {
    stream(new JSDOM("<div></div>").window.document.querySelector("div"), "/app", { transport: "pigeon" as "sse" });
  } catch (error) {
    threw = error;
  }
  check(threw instanceof TypeError && threw.message.includes("not pigeon"), "stream refuses a transport that doesn't exist", { threw: String(threw) });
}

// ---- Closing the server ----------------------------------------------------------------

for (const transport of ["sse", "polling"]) {
  const closing = closers[transport];
  const p = page(`/closing-${transport}`, { transport });
  await until(() => p.$("increment")?.textContent === "3", `${transport}: mounts`);
  const mark = lines.length;
  await closing.close();
  await until(() => p.status() === "reconnecting", `${transport}: the page notices the server closed`);
  check(closing.sessions === 0, `${transport}: closing ends every session`, { sessions: closing.sessions });
  check(!lines.slice(mark).some((line) => line.includes("lost its page")), `${transport}: without waiting for their pages to come back`, {
    lines: lines.slice(mark),
  });
  p.app.close();
  p.window.close();
}

await Promise.all([app.close(), brief.close(), limited.close(), paced.close(), guarded.close(), tight.close(), open.close(), websocketsOnly.close(), httpOnly.close()]);
await network.close();
server.closeAllConnections();
await new Promise((resolve) => server.close(resolve));

if (failed) {
  console.log(`FAILED: ${failed} problems`);
  process.exit(1);
}
console.log(
  "PASSED: over server-sent events and polling, pages get their sessions, resume them after drops, start over when they're gone, are turned away with reasons, and say goodbye.",
);
