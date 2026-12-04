// Tests for the server runtime (server/jorn.ts): a session on its own, then
// pages in jsdom streaming a program from a real server over real sockets.
//
// Usage: node server/test/run.ts
// Build first: cd client/test/elm && elm make src/RuntimeSpec.elm --output=build/runtime.js

import { JSDOM } from "jsdom";
import { spawnSync } from "node:child_process";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import type { AddressInfo } from "node:net";
import { WebSocket } from "ws";
import { defineServerComponent, stream } from "../../client/jorn.ts";
import { attach, session } from "../jorn.ts";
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

// What this JavaScript engine says when JSON.stringify meets a BigInt.
const bigIntProblem = (() => {
  try {
    JSON.stringify(10n);
  } catch (error) {
    return (error as Error).message;
  }
})();
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// Waits for something that happens over a socket, without guessing how long.
async function until(condition, what, ms = 2000) {
  const end = Date.now() + ms;
  while (!condition()) {
    if (Date.now() > end) {
      check(false, `timed out: ${what}`);
      return;
    }
    await wait(5);
  }
}

function quietLog() {
  const lines = [];
  return { lines, warn: (line) => lines.push(line), error: (line) => lines.push(line) };
}

// ---- A session on its own ---------------------------------------------------

{
  const sent = [];
  const log = quietLog();
  const s = session(Elm.RuntimeSpec, { flags: 5, send: (message) => sent.push(message), log });
  await wait(1);
  check(sent.length === 1 && sent[0].mount?.children?.[0]?.children?.[0]?.text === "5", "mounts with the flags", { sent });

  const click = (path) => s.receive({ event: { path, name: "click", event: {} } });
  sent.length = 0;
  click([0]);
  click([0]);
  click([0]);
  await until(() => sent.length > 0, "patches after three clicks");
  await wait(40);
  check(sent.length === 1, "three events, one patch message", { sent });
  check(JSON.stringify(sent[0]?.patches) === '[{"op":"set-text","path":[0,0],"text":"8"}]', "the patch sets the count", { sent });
  check(sent.every((message) => !("frame" in message) && !("error" in message)), "frames and errors stay on the server", { sent });

  // Effects: instructions go to the page with their patches, and afterPaint
  // waits for the page to say it painted.
  sent.length = 0;
  click([1]);
  await until(() => sent.length > 0, "patches after Open");
  const opened = sent[0];
  check(JSON.stringify(opened?.instructions?.map((instruction) => instruction.effect)) === '["focus","event","client"]', "instructions in order", { opened });
  check(opened?.painted === true, "asks the page to say when it painted", { opened });
  await wait(40);
  const logText = () => JSON.stringify(sent.at(-1)?.patches ?? []);
  check(!logText().includes("painted"), "afterPaint waits for the page", { sent });
  s.receive({ painted: true });
  await until(() => logText().includes("painted"), "afterPaint after the page painted");
  check(logText().includes("before") && logText().includes("task"), "beforePaint and commands ran", { sent });

  // The page only gets to send events and paint confirmations.
  s.receive({ shutdown: true });
  s.receive({ frame: true });
  s.receive("nonsense");
  s.receive(null);
  sent.length = 0;
  click([0]);
  await until(() => sent.length > 0, "still running after a page sent shutdown");

  // A bad event is logged on the server and goes nowhere else.
  sent.length = 0;
  click([99]);
  await wait(40);
  check(sent.length === 0, "nothing goes to the page for a bad event", { sent });
  check(log.lines.some((line) => line.includes("No node at path [99]")), "the bad event is logged", { lines: log.lines });

  // Server code talks to the program through its own ports.
  check(JSON.stringify(Object.keys(s.ports).sort()) === '["add","total"]', "a session has the program's other ports", { ports: Object.keys(s.ports) });
  const totals = [];
  s.ports.total.subscribe((total) => totals.push(total));
  sent.length = 0;
  s.ports.add.send(100);
  await until(() => sent.length > 0 && totals.length > 0, "patches and an answer after a message into a port");
  check(JSON.stringify(sent[0]?.patches) === '[{"op":"set-text","path":[0,0],"text":"109"}]', "the message updates the view", { sent });
  check(JSON.stringify(totals) === "[109]", "the program answers on its own port", { totals });

  sent.length = 0;
  s.close();
  click([0]);
  await wait(40);
  check(sent.length === 0, "a closed session ignores the page", { sent });
  s.ports.add.send(1);
  await wait(40);
  check(sent.length === 0 && totals.length === 1, "and its ports", { sent, totals });
  s.close();
  check(true, "a second close is harmless");

  let threw = false;
  try {
    session(Elm.RuntimeSpec, { flags: "five", send: () => {} });
  } catch {
    threw = true;
  }
  check(threw, "bad flags stop the session from starting");
}

// ---- Events reach the view the page saw ------------------------------------

{
  const sent = [];
  const log = quietLog();
  const s = session(Elm.RuntimeSpec, { flags: 0, replay: 10, send: (message) => sent.push(message), log });
  await wait(1);
  check(sent[0]?.seq === 1 && sent[0]?.mount, "the mount is the page's first message", { sent });
  s.receive({ event: { path: [1], name: "click", event: {} }, seen: 1 });
  await until(() => sent.some((message) => message.patches), "patches after Open");
  const opened = sent.find((message) => message.patches);
  check(opened.seq === 2, "numbered after the mount", { opened });

  // The page hasn't applied Open's patches yet, which put an input before the
  // div with the keydown handler. On the page, that div is still at [4].
  s.receive({ event: { path: [4], name: "keydown", event: { key: "x" } }, seen: 1 });
  await until(() => sent.some((message) => JSON.stringify(message.patches ?? []).includes("bubbled x")), "an event goes to the handler the page showed");
  check(!log.lines.some((line) => line.includes("keydown")), "not to what's at the same place in the newer view", { lines: log.lines });
  s.receive({ event: { path: [4], name: "keydown", event: { key: "y" } } });
  await until(() => log.lines.some((line) => line.includes('No "keydown" handler at path [4]')), "which is where an event with no seen goes");

  // Once an event says the page has a view, older ones are let go.
  const latest = sent.at(-1).seq;
  s.receive({ event: { path: [0], name: "click", event: {} }, seen: latest });
  s.receive({ event: { path: [0], name: "click", event: {} }, seen: 1 });
  await until(() => log.lines.some((line) => line.includes('Dropped a "click" event from a view the page showed too long ago')), "an event from a view that's gone is dropped");

  // A page that comes back gets what it missed, or the whole view.
  const caughtUp = await s.resume(2);
  check(caughtUp.remounted === false && caughtUp.messages.map((message) => message.seq).join() === sent.filter((message) => message.seq > 2).map((message) => message.seq).join(), "a page a few messages behind gets them again", { caughtUp, sent });
  const upToDate = await s.resume(sent.at(-1).seq);
  check(upToDate.remounted === false && upToDate.messages.length === 0, "a page that's up to date gets nothing", { upToDate });
  const lost = await s.resume(-1);
  check(lost.remounted === true && lost.messages.length === 1 && "mount" in lost.messages[0] && lost.messages[0].seq > sent.at(-1).seq, "a page too far behind gets the whole view, numbered next", { lost });
  s.close();
}

// ---- Calls the page never ran go again with the whole view ------------------

{
  const sent = [];
  const s = session(Elm.RuntimeSpec, { flags: 0, replay: 10, send: (message) => sent.push(message), log: quietLog() });
  await wait(1);
  s.receive({ event: { path: [6], name: "click", event: {} }, seen: 1 });
  await until(() => sent.some((message) => message.instructions?.length), "calls go out with their patches");
  const asked = sent.find((message) => message.instructions?.length);
  const calls = asked.instructions;
  check(calls.length === 8 && calls.every((call, i) => call.effect === "call" && call.id === i + 1), "numbered from 1, in order", { calls });

  // The page couldn't apply that message, so it never ran them.
  sent.length = 0;
  s.receive({ remount: true, seen: asked.seq });
  await until(() => sent.length >= 2, "the whole view, then the calls");
  check("mount" in sent[0] && sent[1].seq === sent[0].seq + 1 && JSON.stringify(sent[1].instructions) === JSON.stringify(calls), "every call goes again, after the whole view", { sent });

  // An answer reaches its call once. Answered calls don't go again.
  sent.length = 0;
  s.receive({ call: 1, value: { text: "new" } });
  s.receive({ call: 1, value: { text: "again" } });
  s.receive({ call: 99, value: "nobody asked" });
  await until(() => sent.some((message) => JSON.stringify(message.patches ?? []).includes("measure: new")), "the answer becomes a message");
  await wait(40);
  check(!JSON.stringify(sent).includes("again") && !JSON.stringify(sent).includes("nobody asked"), "a second answer, or one nobody asked for, is ignored", { sent });
  const behind = await s.resume(-1);
  const again = behind.messages[1];
  check(
    behind.remounted && "instructions" in again && JSON.stringify(again.instructions.map((call) => "id" in call && call.id)) === "[2,3,4,5,6,7,8]",
    "a page too far behind gets the unanswered calls again",
    { behind },
  );

  // Calls the page did run aren't sent again: it answers them.
  sent.length = 0;
  s.receive({ remount: true, seen: again.seq + 1 });
  s.receive({ remount: true });
  await until(() => sent.length >= 2, "two mounts");
  await wait(40);
  check(sent.length === 2 && sent.every((message) => "mount" in message), "nothing goes again after a message the page applied, or with no seen", { sent });
  s.close();
}

// ---- Replay is bounded by size as well as by count ----------------------------

{
  const sent = [];
  const s = session(Elm.RuntimeSpec, { flags: 0, replay: 100, maxReplayBytes: 10_000, send: (message) => sent.push(message), log: quietLog() });
  await wait(1);
  s.receive({ event: { path: [1], name: "click", event: {} } });
  await until(() => sent.length >= 2, "opens");
  // Each name makes a message of about 3 KB, so only the last three fit.
  for (const letter of "abcdef") {
    s.receive({ event: { path: [2], name: "input", event: { target: { value: letter.repeat(3000) } } } });
    await until(() => JSON.stringify(sent.at(-1)?.patches ?? []).includes(letter.repeat(3000)), `the name made of ${letter}`);
  }
  const last = sent.at(-1).seq;
  const recent = await s.resume(last - 2);
  check(!recent.remounted && recent.messages.length === 2, "a page that missed what fits gets it again", { remounted: recent.remounted, count: recent.messages.length });
  const older = await s.resume(last - 4);
  check(older.remounted, "one that missed more than fits gets the whole view", { remounted: older.remounted });
  s.close();
}

// ---- A page that never answers can't pile up calls ---------------------------

{
  const sent = [];
  const log = quietLog();
  const s = session(Elm.RuntimeSpec, { flags: 0, send: (message) => sent.push(message), log });
  await wait(1);
  // Ask makes 8 calls. After 129, the first 8 have waited through 1,024 more.
  for (let i = 0; i < 129; i++) s.receive({ event: { path: [6], name: "click", event: {} } });
  const given = () => (JSON.stringify(sent).match(/failed: no answer came before 1024 more calls/g) ?? []).length;
  await until(() => given() > 0, "the oldest calls are given up on");
  check(JSON.stringify(sent).includes("measure: failed: no answer came before 1024 more calls"), "and update hears so, as a failure", { given: given() });
  // A long line from the page is cut short in the log.
  s.receive({ event: { path: [0], name: "x".repeat(100_000), event: {} } });
  await until(() => log.lines.some((line) => line.includes("xxxx")), "a bad event is logged");
  const line = log.lines.find((each) => each.includes("xxxx"));
  check(line.length < 1200 && line.includes("more characters"), "with what the page sent cut short", { length: line.length });
  s.close();
}

// ---- Server effects ----------------------------------------------------------------

{
  const sent = [];
  const recorded = [];
  const running = [];
  const s = session(Elm.RuntimeSpec, {
    flags: 0,
    replay: 10,
    send: (message) => sent.push(message),
    log: quietLog(),
    effects: {
      record: (payload, { flags }) => recorded.push({ payload, flags }),
      later: (n) => new Promise((resolve) => running.push(() => resolve(`server waited ${n}`))),
      fails: () => Promise.reject(new Error("no database")),
      notJson: () => 10n,
    },
  });
  await wait(1);
  const instructions = (messages) => messages.flatMap((message) => message.instructions ?? []);
  s.receive({ event: { path: [1], name: "click", event: {} }, seen: sent.at(-1).seq });
  await until(() => recorded.length === 1, "a client effect the server has runs there");
  check(JSON.stringify(recorded) === '[{"payload":"opened","flags":0}]', "with its payload and the session's flags", { recorded });
  check(!instructions(sent).some((instruction) => instruction.effect === "client"), "and doesn't go to the page", { sent });

  // With the field open, the ask button is the eighth child.
  s.receive({ event: { path: [7], name: "click", event: {} }, seen: sent.at(-1).seq });
  await until(() => instructions(sent).some((instruction) => instruction.effect === "call"), "calls go out");
  const asked = sent.find((message) => message.instructions?.some((instruction) => instruction.effect === "call"));
  const ids = (message) => JSON.stringify(message?.instructions?.map((instruction) => instruction.id));
  check(ids(asked) === "[1,2,5,6,7]", "the page gets only the calls the server doesn't have", { asked });
  await until(() => JSON.stringify(sent).includes("fails: failed: no database"), "a server effect that rejects is a Failed");
  check(JSON.stringify(sent).includes("notJson: failed: what notJson gave back can't be sent as JSON"), "and so is one whose value isn't JSON", { sent });
  check(running.length === 1, "one is still running", { running: running.length });

  // The page answers for calls it wasn't sent: the one still running, the one
  // that failed, and one that was never made.
  for (const call of [3, 4, 99]) s.receive({ call, value: "the page's answer" });
  await wait(40);

  // The page couldn't apply that message, so the calls go again, but the
  // server's don't run again.
  sent.length = 0;
  s.receive({ remount: true, seen: asked.seq });
  await until(() => sent.length >= 2, "the whole view, then the calls");
  check(ids(sent[1]) === "[1,2,5,6,7]", "the page's calls go again with the whole view, and the server's don't", { again: sent[1] });
  check(running.length === 1, "the one still running isn't started twice", { running: running.length });
  running[0]();
  await until(() => JSON.stringify(sent).includes("later: server waited 2"), "its answer reaches update once it's ready");
  check(!JSON.stringify(sent).includes("later: the page's answer"), "and a page can't answer for it", { sent });
  s.receive({ call: 1, value: { text: "the page's answer" } });
  s.receive({ call: 2, value: 5 });
  await until(() => JSON.stringify(sent).includes("wrong: 5"), "the page answers the calls it was sent");
  check(JSON.stringify(sent).includes("measure: the page's answer"), "and those answers count", { sent });

  const caughtUp = await s.resume(0);
  check(
    !instructions(caughtUp.messages).some((instruction) => ["record", "later", "fails", "notJson"].includes(instruction.name)),
    "a page that catches up isn't sent the server's effects",
    { caughtUp },
  );
  await wait(20);
  check(running.length === 1 && recorded.length === 1, "and they don't run again", { running: running.length, recorded });
  s.close();
}

// ---- A program that throws ---------------------------------------------------

{
  // An exception stops its own session, and only that one: the Elm runtime
  // the sessions share keeps going.
  const log = quietLog();
  const crashes = [];
  const start = (flags) => {
    const sent = [];
    const s = session(Elm.RuntimeSpec, { flags, send: (message) => sent.push(message), log, onCrash: (error) => crashes.push(String(error)) });
    return { s, sent, click: (path) => s.receive({ event: { path, name: "click", event: {} }, seen: sent.at(-1)?.seq }) };
  };
  const type = ({ s, sent }, value) => s.receive({ event: { path: [2], name: "input", event: { target: { value } } }, seen: sent.at(-1)?.seq });
  const bystander = start(20);
  const counts = async (what) => {
    bystander.sent.length = 0;
    bystander.click([0]);
    await until(() => bystander.sent.length > 0, what);
  };
  await wait(1);

  const inUpdate = start(1);
  await wait(1);
  inUpdate.click([1]);
  await until(() => JSON.stringify(inUpdate.sent).includes('"field"'), "the field opens");
  let escaped = null;
  try {
    type(inUpdate, "throw");
  } catch (error) {
    escaped = error;
  }
  check(escaped === null, "a throw in update doesn't reach whoever passed the message on", { escaped: String(escaped) });
  check(crashes.length === 1 && crashes[0].includes("mod"), "it stops the session, and onCrash gets the error", { crashes });
  check(log.lines.some((line) => line.includes("the program threw")), "and it's logged", { lines: log.lines });
  inUpdate.sent.length = 0;
  inUpdate.click([0]);
  await wait(40);
  check(inUpdate.sent.length === 0, "a stopped session ignores the page", { sent: inUpdate.sent });
  await counts("another session carries on after a throw in update");

  const inView = start(2);
  await wait(1);
  inView.click([1]);
  await until(() => JSON.stringify(inView.sent).includes('"field"'), "the field opens");
  type(inView, "throw in view");
  await until(() => crashes.length === 2, "a throw in view, on a frame, stops the session too");
  await counts("and another session carries on");

  const inPort = start(3);
  await wait(1);
  inPort.s.ports.add.send(-1);
  check(crashes.length === 3, "so does a throw from a message server code sends into a port", { crashes });
  await counts("and another session carries on after that too");

  // A subscriber that throws is server code's mistake: it's logged, and the
  // session carries on.
  const subscribed = start(4);
  await wait(1);
  subscribed.s.ports.total.subscribe(() => {
    throw new Error("subscriber broke");
  });
  subscribed.s.ports.add.send(1);
  await until(() => log.lines.some((line) => line.includes("a subscriber to the port total threw: subscriber broke")), "a subscriber that throws is logged");
  check(crashes.length === 3, "and doesn't stop the session", { crashes });
  subscribed.sent.length = 0;
  subscribed.click([0]);
  await until(() => subscribed.sent.length > 0, "which carries on");
  await counts("as do the others");

  for (const { s } of [bystander, inUpdate, inView, inPort, subscribed]) s.close();
}

{
  // A throw while Elm runs a command leaves the runtime the sessions share
  // stuck. Rather than keep a server whose sessions can't run, the process
  // stops, and says why.
  const child = spawnSync(process.execPath, ["stuck.ts"], { cwd: import.meta.dirname, encoding: "utf8", timeout: 30_000 });
  check(child.status !== 0 && !child.stdout.includes("still running"), "a throw inside a command stops the process", { status: child.status, stdout: child.stdout });
  check(child.stdout.includes("the program threw") && child.stdout.includes("is stuck after that throw"), "and says why", { stdout: child.stdout });
  check(child.stderr.includes("mod 0"), "with the program's error", { stderr: child.stderr.slice(0, 400) });
}

// ---- Pages streaming from a server ----------------------------------------------

const log = quietLog();
const server = createServer((request, response) => response.writeHead(404).end());
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
const port = (server.address() as AddressInfo).port;
const origin = `http://127.0.0.1:${port}`;

const app = attach(server, { path: "/app", program: Elm.RuntimeSpec, flags: ({ page }) => page, log });
const guarded = attach(server, {
  path: "/guarded",
  program: Elm.RuntimeSpec,
  flags: () => 1,
  authorize: ({ csrfToken }) => csrfToken === "secret",
  log,
});
// Server code that keeps every session's ports, as a chat server would.
const hooked = [];
const hooks = attach(server, {
  path: "/hooked",
  program: Elm.RuntimeSpec,
  flags: ({ page }) => page,
  onSession(started) {
    const entry = { ...started, totals: [], ended: 0 };
    started.ports.total.subscribe((total) => entry.totals.push(total));
    hooked.push(entry);
    if (started.flags === 13) throw new Error("unlucky");
    if (started.flags === 7) {
      return () => {
        entry.ended++;
        throw new Error("cleanup failed");
      };
    }
    return () => entry.ended++;
  },
  log,
});
// Server code that the program calls by name.
const served = attach(server, {
  path: "/served",
  program: Elm.RuntimeSpec,
  flags: ({ page }) => page,
  effects: { later: (n, { flags, request }) => `server ${flags} ${new URL(request.url, origin).pathname} ${n}` },
  log,
});
const broken = attach(server, {
  path: "/broken",
  program: Elm.RuntimeSpec,
  flags: () => {
    throw new Error("no database");
  },
  log,
});

{
  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${origin}/` });
  const $ = (id) => window.document.getElementById(id);
  const pageLater = [];
  const page = stream($("app"), "/served", { flags: 4, effects: { later: (n) => pageLater.push(n) } });
  await until(() => $("increment")?.textContent === "4", "mounts");
  $("ask").dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  const answers = () => [...$("answers").children].map((item) => item.textContent);
  await until(() => answers().length === 8, "every call is answered, by the server or the page");
  check(answers().includes("later: server 4 /served 2"), "a server effect gets the session's flags and the request that opened the connection", { answers: answers() });
  check(pageLater.length === 0, "and the page's function by that name isn't called", { pageLater });
  page.close();
  window.close();
}

{
  const { window } = new JSDOM("<!doctype html><html><body></body></html>", { url: `${origin}/` });
  const { document } = window;
  const container = document.createElement("div");
  document.body.appendChild(container);
  const $ = (id) => document.getElementById(id);
  const recorded = [];
  const opened = [];
  document.body.addEventListener("opened", (event) => opened.push(event.detail));

  const effects = {
    record: (payload) => recorded.push(payload),
    measure: (id, { container }) => ({ text: container.querySelector(`#${id}`)?.textContent ?? null }),
    later: (n) => new Promise((resolve) => setTimeout(() => resolve(`waited ${n}`), 5)),
    fails: () => Promise.reject(new Error("denied")),
    throws: () => {
      throw new Error("broken");
    },
    nothing: () => undefined,
    notJson: () => 10n,
  };
  const page = stream(container, "/app", { flags: 3, effects });
  await until(() => $("increment")?.textContent === "3", "mounts with the page's flags");
  check(app.sessions === 1, "one session per page", { sessions: app.sessions });

  const click = (id) => $(id).dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  click("increment");
  click("increment");
  click("increment");
  await until(() => $("increment").textContent === "6", "events go to the server and patches come back");

  click("open");
  await until(() => $("log").textContent.includes("painted"), "afterPaint over the socket");
  check(document.activeElement === $("field"), "focus runs after the patch that created the element");
  check(JSON.stringify(opened) === "[6]", "custom event from the container", { opened });
  check(JSON.stringify(recorded) === '["opened"]', "named client effect runs in the page", { recorded });
  check(["before", "painted", "task"].every((entry) => $("log").textContent.includes(entry)), "every kind of effect", { log: $("log").textContent });

  // In server mode the event carries only the fields the handler asked for.
  $("field").value = "Jorn";
  $("field").dispatchEvent(new window.Event("input", { bubbles: true }));
  await until(() => $("name").textContent === "Jorn", "input reaches its handler with target.value");

  // The page runs calls and sends their answers back, the same as in client mode.
  const answers = () => [...$("answers").children].map((item) => item.textContent);
  click("ask");
  await until(() => answers().length === 8, "every call is answered over the socket");
  check(
    JSON.stringify(answers()) ===
      JSON.stringify([
        "fails: failed: denied",
        "later: waited 2",
        "measure: new",
        "nobody: not registered",
        `notJson: failed: what notJson gave back can't be sent as JSON: ${bigIntProblem}`,
        "nothing: null",
        "throws: failed: broken",
        "wrong: bad value",
      ]),
    "with the same answers as in client mode",
    { answers: answers() },
  );

  // A second page gets a session of its own.
  const other = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${origin}/` });
  const otherPage = stream(other.window.document.getElementById("app"), "/app", { flags: 10 });
  await until(() => other.window.document.getElementById("increment")?.textContent === "10", "a second page");
  check($("increment").textContent === "7", "sessions don't share state");
  check(app.sessions === 2, "two sessions", { sessions: app.sessions });

  page.close();
  check(container.childNodes.length === 0, "close empties the container");
  await until(() => app.sessions === 1, "closing a page ends its session");
  otherPage.close();
  await until(() => app.sessions === 0, "every session ends");
  window.close();
  other.window.close();
}

// ---- Server code reaching sessions --------------------------------------------

function connectRaw(path, options = {}) {
  return new WebSocket(`ws://127.0.0.1:${port}${path}`, options);
}

function closed(socket: WebSocket): Promise<{ code?: number; reason?: string; status?: number }> {
  return new Promise((resolve) => {
    socket.on("close", (code, reason) => resolve({ code, reason: reason.toString() }));
    socket.on("error", () => {});
    socket.on("unexpected-response", (request, response) => resolve({ status: response.statusCode }));
  });
}

{
  const pages = [3, 7].map((flags) => {
    const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${origin}/` });
    const page = stream(window.document.getElementById("app"), "/hooked", { flags });
    return { window, page, count: () => window.document.getElementById("increment")?.textContent };
  });
  await until(() => pages.every((page) => page.count() !== undefined), "two pages mount");
  check(hooked.length === 2 && hooks.sessions === 2, "onSession is called once for each session", { hooked: hooked.length });
  const [first, second] = hooked.sort((a, b) => a.flags - b.flags);
  check(first.flags === 3 && second.flags === 7, "with the flags its init got", { flags: hooked.map((entry) => entry.flags) });
  check(typeof first.request?.headers?.host === "string", "and the request that opened the socket");
  check(JSON.stringify(Object.keys(first.ports).sort()) === '["add","total"]', "and the program's other ports", { ports: Object.keys(first.ports) });

  first.ports.add.send(10);
  await until(() => pages[0].count() === "13", "a message from server code reaches one page");
  check(pages[1].count() === "7", "and only that page");
  await until(() => first.totals.length === 1, "the program answers on its own port");
  check(JSON.stringify(first.totals) === "[13]", "with the new count", { totals: first.totals });

  pages[0].page.close();
  await until(() => first.ended === 1, "the function onSession returned is called when the session ends");
  check(second.ended === 0, "only for the session that ended");
  pages[1].page.close();
  await until(() => second.ended === 1, "a cleanup that throws");
  await until(() => hooks.sessions === 0, "still ends its session");
  check(log.lines.some((line) => line.includes("cleanup failed")), "and the error is logged", { lines: log.lines });
  for (const { window } of pages) window.close();

  // A session whose onSession throws doesn't start.
  const unlucky = connectRaw("/hooked");
  unlucky.on("open", () => unlucky.send(JSON.stringify({ join: { protocol: 2, flags: 13 } })));
  check((await closed(unlucky)).code === 1011, "a session onSession throws for closes the socket");
  check(hooks.sessions === 0, "and doesn't keep running", { sessions: hooks.sessions });
  check(log.lines.some((line) => line.includes("unlucky")), "and says why in the log", { lines: log.lines });
}

// ---- A field whose change update turns down -------------------------------------

for (const transport of ["websocket", "polling"] as const) {
  const before = app.sessions;
  const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${origin}/` });
  const $ = (id) => window.document.getElementById(id);
  const page = stream($("app"), "/app", { flags: 1, transport, heartbeat: 200 });
  const type = (value) => {
    $("digits").value = value;
    $("digits").dispatchEvent(new window.Event("input", { bubbles: true }));
  };
  await until(() => $("digits")?.value === "1", `${transport}: a field shows its value`);
  type("12");
  type("12a");
  await until(() => $("digits").value === "12", `${transport}: what update took stays, and what it turned down goes`);
  $("refused").click();
  await until(() => !$("refused").checked, `${transport}: a box update won't tick is unticked again`);
  page.close();
  window.close();
  await until(() => app.sessions === before, `${transport}: the page's session ends`);
}

// ---- A page whose program throws ---------------------------------------------

for (const transport of ["websocket", "polling"] as const) {
  const before = app.sessions;
  const pages = [5, 50].map((flags) => {
    const { window } = new JSDOM("<!doctype html><html><body><div id=app></div></body></html>", { url: `${origin}/` });
    const $ = (id) => window.document.getElementById(id);
    const page = stream($("app"), "/app", { flags, transport, heartbeat: 200 });
    const click = (id) => $(id).dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
    const type = (value) => {
      $("field").value = value;
      $("field").dispatchEvent(new window.Event("input", { bubbles: true }));
    };
    return { window, $, page, click, type };
  });
  const [failing, other] = pages;
  await until(() => pages.every(({ $ }) => $("increment")?.textContent !== undefined), `${transport}: two pages mount`);
  failing.click("increment");
  await until(() => failing.$("increment").textContent === "6", `${transport}: the first page counts`);
  failing.click("open");
  await until(() => failing.$("field") !== null, `${transport}: its field opens`);
  failing.type("throw");
  await until(() => log.lines.some((line) => line.includes("the program threw")), `${transport}: a throw in update is logged`);
  // The page gets a new session, which starts again from its flags.
  await until(() => failing.$("increment")?.textContent === "5" && failing.$("field") === null, `${transport}: the page starts over in a new session`);
  check(app.sessions === before + 2, `${transport}: and the old session is gone`, { sessions: app.sessions, before });
  other.click("increment");
  await until(() => other.$("increment").textContent === "51", `${transport}: the other page carries on`);

  // A throw in view, on a frame, which used to stop the server.
  failing.click("open");
  await until(() => failing.$("field") !== null, `${transport}: the field opens again`);
  const lines = log.lines.length;
  failing.type("throw in view");
  await until(() => log.lines.slice(lines).some((line) => line.includes("the program threw")), `${transport}: a throw in view is logged`);
  await until(() => failing.$("field") === null, `${transport}: and the page starts over`);
  other.click("increment");
  await until(() => other.$("increment").textContent === "52", `${transport}: and the other page carries on`);

  for (const { page, window } of pages) {
    page.close();
    window.close();
  }
  await until(() => app.sessions === before, `${transport}: the pages' sessions end`);
}

// ---- <jorn-server-component> ----------------------------------------------------

{
  const { window } = new JSDOM(
    `<!doctype html><html><body>
      <div id=outer><jorn-server-component id=one route="/app" flags="4"></jorn-server-component></div>
      <div id=elsewhere></div>
    </body></html>`,
    { url: `${origin}/` },
  );
  const { document } = window;
  const recorded = [];
  const opened = [];
  document.addEventListener("opened", (event) => opened.push(event.detail));
  defineServerComponent({ window, effects: { record: (payload) => recorded.push(payload) } });
  defineServerComponent({ window });
  check(true, "defining twice is harmless");

  const host = document.getElementById("one");
  const $ = (id) => host.querySelector(`#${id}`);
  await until(() => $("increment")?.textContent === "4", "the element streams its route with its flags");
  $("increment").dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  await until(() => $("increment").textContent === "5", "events from inside the element");

  $("open").dispatchEvent(new window.MouseEvent("click", { bubbles: true }));
  await until(() => opened.length === 1, "Effect.event bubbles out of the element");
  check(JSON.stringify(opened) === "[5]" && JSON.stringify(recorded) === '["opened"]', "and the defined effects run", { opened, recorded });

  // Moved by removing and adding back, as a keyed list without moveBefore
  // does: still the same session.
  const sessions = app.sessions;
  document.getElementById("elsewhere").appendChild(host);
  await wait(50);
  check(app.sessions === sessions && $("increment")?.textContent === "5", "moving the element keeps its session", { sessions: app.sessions });

  host.remove();
  await until(() => app.sessions === sessions - 1, "removing the element ends its session");

  // An element made later, the way a Jorn app makes it.
  const later = document.createElement("jorn-server-component");
  later.setAttribute("route", "/guarded");
  later.setAttribute("csrf-token", "secret");
  document.body.appendChild(later);
  await until(() => later.querySelector("#increment")?.textContent === "1", "the csrf token reaches authorize");
  later.remove();
  window.close();
}

// ---- A page that doesn't read what it's sent ---------------------------------

{
  const lines = [];
  const tight = attach(server, {
    path: "/tight",
    program: Elm.RuntimeSpec,
    flags: () => 0,
    maxBuffered: 256 * 1024,
    log: { info: (line) => lines.push(line), warn: (line) => lines.push(line), error: (line) => lines.push(line) },
  });
  const reader = await wire(port, "/tight", { Origin: origin });
  const { frames } = reader;
  reader.send(JSON.stringify({ join: { protocol: 2 } }));
  await until(() => frames.some((frame) => "mount" in frame), "it joins");
  reader.send(JSON.stringify({ event: { path: [1], name: "click", event: {} } }));
  await until(() => frames.some((frame) => "patches" in frame), "it opens the field");
  // From here on it reads nothing, and each name is a 200 KB patch.
  reader.socket.pause();
  for (let i = 0; i < 100 && !lines.some((line) => line.includes("it stopped reading")); i++) {
    reader.send(JSON.stringify({ event: { path: [2], name: "input", event: { target: { value: String(i % 10).repeat(200_000) } } } }));
    await wait(20);
  }
  check(lines.some((line) => line.includes("lost its page (it stopped reading)")), "the server lets go of a page that doesn't read, and waits for it to come back", { lines });
  reader.socket.destroy();
  await tight.close();
}

// ---- Refusals ----------------------------------------------------------------------

{
  const evil = connectRaw("/app", { origin: "https://evil.example" });
  check((await closed(evil)).status === 403, "a page from another site is refused");

  const old = connectRaw("/app", { origin });
  old.on("open", () => old.send(JSON.stringify({ join: { protocol: 99 } })));
  check((await closed(old)).code === 1002, "a page speaking another protocol is turned away");

  const garbled = connectRaw("/app");
  garbled.on("open", () => garbled.send("not json"));
  check((await closed(garbled)).code === 1007, "a message that isn't JSON closes the socket");

  const forged = connectRaw("/guarded");
  forged.on("open", () => forged.send(JSON.stringify({ join: { protocol: 2, csrfToken: "guess" } })));
  check((await closed(forged)).code === 1008, "a page authorize turns down is closed");

  const failing = connectRaw("/broken");
  failing.on("open", () => failing.send(JSON.stringify({ join: { protocol: 2 } })));
  check((await closed(failing)).code === 1011, "a session that can't start closes the socket");
  check(log.lines.some((line) => line.includes("no database")), "and says why in the log", { lines: log.lines });

  // Not every socket on the server is Jorn's.
  const others = [];
  server.on("upgrade", (request, socket) => request.url === "/elsewhere" && others.push(socket));
  const elsewhere = connectRaw("/elsewhere");
  const timeout = wait(200).then(() => "still waiting");
  const outcome = await Promise.race([closed(elsewhere), timeout]);
  check(outcome === "still waiting", "upgrades on other paths are left alone", { outcome });
  elsewhere.terminate();
  for (const socket of others) socket.destroy();
}

await app.close();
await served.close();
await hooks.close();
await broken.close();
await guarded.close();
await new Promise((resolve) => server.close(resolve));

if (failed) {
  console.log(`FAILED: ${failed} problems`);
  process.exit(1);
}
console.log("PASSED: the server runs one program per page, batches renders, runs every kind of effect over the socket and server effects on the server, hands server code each session's ports, puts back a field whose change update turned down, and refuses what it should.");
